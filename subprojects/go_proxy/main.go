package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/cookiejar"
	"net/netip"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"
)

const (
	proxySessionCookieName = "njust_schedule_proxy_session"
	idleSessionTimeout     = 2 * time.Hour
	cleanupInterval        = 10 * time.Minute
	maxRedirects           = 10
)

var (
	passthroughHeaders = map[string]struct{}{
		"content-type":  {},
		"location":      {},
		"cache-control": {},
	}

	errTargetNotAllowed = errors.New("proxy target not allowed")

	// 公网之外但 netip 没有现成判断的网段：CGNAT 与 0.0.0.0/8。
	blockedPrefixes = []netip.Prefix{
		netip.MustParsePrefix("100.64.0.0/10"),
		netip.MustParsePrefix("0.0.0.0/8"),
	}
)

// proxyPolicy 决定代理可以访问哪些目标、接受哪些网页来源。
type proxyPolicy struct {
	allowedTargets map[string]struct{}
	targetURLs     []*url.URL
	allowedOrigins map[string]struct{}
	// 仅测试使用：允许连接回环地址，以便用 httptest 起上游。
	allowLoopback bool
}

type proxyServer struct {
	policy    *proxyPolicy
	transport http.RoundTripper

	mu       sync.RWMutex
	sessions map[string]*proxySession
}

type proxySession struct {
	client       *http.Client
	policy       *proxyPolicy
	lastAccessAt time.Time

	mu      sync.Mutex
	visited map[string]*url.URL
}

type proxyEnvelope struct {
	Method          string            `json:"method"`
	URL             string            `json:"url"`
	Headers         map[string]string `json:"headers"`
	BodyBase64      *string           `json:"bodyBase64"`
	FollowRedirects bool              `json:"followRedirects"`
}

type proxyResponse struct {
	StatusCode     int               `json:"statusCode"`
	ReasonPhrase   string            `json:"reasonPhrase,omitempty"`
	Headers        map[string]string `json:"headers"`
	BodyBase64     string            `json:"bodyBase64"`
	HasActiveLogin bool              `json:"hasActiveLogin"`
}

type sessionRequest struct {
	Reset bool `json:"reset"`
}

func main() {
	host := flag.String("host", "0.0.0.0", "listen host")
	port := flag.Int("port", 8081, "listen port")
	allowedTargets := flag.String("allowed-targets", os.Getenv("PROXY_ALLOWED_TARGETS"), "comma-separated target origins, e.g. https://bkjw.njust.edu.cn")
	allowedOrigins := flag.String("allowed-origins", os.Getenv("PROXY_ALLOWED_ORIGINS"), "comma-separated browser origins allowed by CORS")
	flag.Parse()

	policy, err := newProxyPolicy(*allowedTargets, *allowedOrigins)
	if err != nil {
		log.Fatal(err)
	}
	if len(policy.allowedTargets) == 0 {
		log.Printf("warning: no allowed targets configured, all proxy requests will be rejected")
	}

	server := newProxyServer(policy)
	go server.cleanupLoop()

	mux := http.NewServeMux()
	mux.HandleFunc("/__proxy__/health", server.handleHealth)
	mux.HandleFunc("/__proxy__/session", server.handleSession)
	mux.HandleFunc("/__proxy__/request", server.handleRequest)

	address := fmt.Sprintf("%s:%d", *host, *port)
	log.Printf("Go proxy listening on http://%s (targets=%d origins=%d)", address, len(policy.allowedTargets), len(policy.allowedOrigins))
	if err := http.ListenAndServe(address, mux); err != nil {
		log.Fatal(err)
	}
}

func newProxyServer(policy *proxyPolicy) *proxyServer {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	// 不走环境变量代理：否则连接检查只能看到代理地址，看不到真实目标。
	transport.Proxy = nil
	transport.DialContext = policy.dialContext
	return &proxyServer{
		policy:    policy,
		transport: transport,
		sessions:  make(map[string]*proxySession),
	}
}

func (s *proxyServer) handleHealth(w http.ResponseWriter, r *http.Request) {
	if !s.applyCORSHeaders(w, r) {
		return
	}
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *proxyServer) handleSession(w http.ResponseWriter, r *http.Request) {
	if !s.applyCORSHeaders(w, r) {
		return
	}
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}

	var req sessionRequest
	if r.Method == http.MethodPost {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理请求格式无效"})
			return
		}
		if len(strings.TrimSpace(string(body))) > 0 {
			if err := json.Unmarshal(body, &req); err != nil {
				writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理请求格式无效"})
				return
			}
		}
	}

	session := s.ensureSession(w, r, req.Reset)
	hasActiveLogin := session.hasActiveLogin()
	log.Printf("[proxy][session] reset=%t hasActiveLogin=%t", req.Reset, hasActiveLogin)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"hasActiveLogin": hasActiveLogin,
	})
}

func (s *proxyServer) handleRequest(w http.ResponseWriter, r *http.Request) {
	if !s.applyCORSHeaders(w, r) {
		return
	}
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}

	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "仅支持 POST 代理请求"})
		return
	}

	var envelope proxyEnvelope
	if err := json.NewDecoder(r.Body).Decode(&envelope); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理请求格式无效"})
		return
	}

	method := strings.ToUpper(strings.TrimSpace(envelope.Method))
	rawURL := strings.TrimSpace(envelope.URL)
	if method == "" || rawURL == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理请求缺少 method 或 url"})
		return
	}

	targetURL, err := url.Parse(rawURL)
	if err != nil || targetURL.Host == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理目标地址无效"})
		return
	}
	var bodyBytes []byte
	if envelope.BodyBase64 != nil && *envelope.BodyBase64 != "" {
		decoded, err := base64.StdEncoding.DecodeString(*envelope.BodyBase64)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "代理请求格式无效"})
			return
		}
		bodyBytes = decoded
	}

	session := s.ensureSession(w, r, false)
	log.Printf("[proxy][request] method=%s url=%s followRedirects=%t", method, rawURL, envelope.FollowRedirects)
	response, err := session.send(method, targetURL, envelope.Headers, bodyBytes, envelope.FollowRedirects)
	if err != nil {
		log.Printf("proxy request failed: %v", err)
		if errors.Is(err, errTargetNotAllowed) {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "代理目标不被允许"})
			return
		}
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "代理请求失败"})
		return
	}
	hasActiveLogin := session.hasActiveLogin()
	log.Printf("[proxy][response] method=%s url=%s status=%d hasActiveLogin=%t", method, rawURL, response.StatusCode, hasActiveLogin)

	writeJSON(w, http.StatusOK, proxyResponse{
		StatusCode:     response.StatusCode,
		ReasonPhrase:   response.Status,
		Headers:        sanitizeHeaders(response.Header),
		BodyBase64:     base64.StdEncoding.EncodeToString(response.Body),
		HasActiveLogin: hasActiveLogin,
	})
}

func (s *proxyServer) ensureSession(w http.ResponseWriter, r *http.Request, reset bool) *proxySession {
	var sessionID string
	if cookie, err := r.Cookie(proxySessionCookieName); err == nil {
		sessionID = cookie.Value
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	session := s.sessions[sessionID]
	if session == nil {
		sessionID = createSessionID()
		session = s.newProxySession()
		s.sessions[sessionID] = session
	} else if reset {
		session = s.newProxySession()
		s.sessions[sessionID] = session
	}

	session.touch()
	secureCookie := strings.EqualFold(r.URL.Scheme, "https") ||
		strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https") ||
		r.TLS != nil
	http.SetCookie(w, &http.Cookie{
		Name:     proxySessionCookieName,
		Value:    sessionID,
		HttpOnly: true,
		Path:     "/",
		SameSite: http.SameSiteNoneMode,
		Secure:   secureCookie,
	})
	return session
}

func (s *proxyServer) cleanupLoop() {
	ticker := time.NewTicker(cleanupInterval)
	defer ticker.Stop()

	for range ticker.C {
		deadline := time.Now().Add(-idleSessionTimeout)
		s.mu.Lock()
		for sessionID, session := range s.sessions {
			if session.lastAccessAt.Before(deadline) {
				delete(s.sessions, sessionID)
			}
		}
		s.mu.Unlock()
	}
}

func (s *proxyServer) newProxySession() *proxySession {
	jar, err := cookiejar.New(nil)
	if err != nil {
		panic(err)
	}
	return &proxySession{
		client: &http.Client{
			Jar:       jar,
			Transport: s.transport,
			Timeout:   40 * time.Second,
		},
		policy:       s.policy,
		lastAccessAt: time.Now(),
		visited:      make(map[string]*url.URL),
	}
}

func (s *proxySession) touch() {
	s.lastAccessAt = time.Now()
}

// hasActiveLogin 只看 Cookie 罐里仍有效的 JSESSIONID。
// 教务系统的 JSESSIONID 常带 Path（如 /njlgdx），只查站点根路径会漏掉，
// 所以除了允许的目标根地址，还查本会话访问过的一级路径。
func (s *proxySession) hasActiveLogin() bool {
	for _, scope := range s.cookieScopes() {
		for _, cookie := range s.client.Jar.Cookies(scope) {
			if cookie.Name == "JSESSIONID" && cookie.Value != "" {
				return true
			}
		}
	}
	return false
}

func (s *proxySession) cookieScopes() []*url.URL {
	s.mu.Lock()
	defer s.mu.Unlock()
	scopes := append([]*url.URL(nil), s.policy.targetURLs...)
	for _, scope := range s.visited {
		scopes = append(scopes, scope)
	}
	return scopes
}

func (s *proxySession) remember(u *url.URL) {
	segment, _, _ := strings.Cut(strings.TrimPrefix(u.Path, "/"), "/")
	scope := &url.URL{Scheme: u.Scheme, Host: u.Host, Path: "/" + segment + "/"}
	s.mu.Lock()
	s.visited[scope.String()] = scope
	s.mu.Unlock()
}

type upstreamResponse struct {
	StatusCode int
	Status     string
	Header     http.Header
	Body       []byte
}

func (s *proxySession) send(method string, targetURL *url.URL, headers map[string]string, bodyBytes []byte, followRedirects bool) (*upstreamResponse, error) {
	if err := s.policy.checkTarget(targetURL); err != nil {
		return nil, err
	}

	var body io.Reader
	if len(bodyBytes) > 0 {
		body = bytes.NewReader(bodyBytes)
	}

	req, err := http.NewRequest(method, targetURL.String(), body)
	if err != nil {
		return nil, err
	}
	for key, value := range headers {
		// Host 由目标地址决定，不接受客户端改写，避免绕过目标白名单。
		if strings.EqualFold(key, "Host") {
			continue
		}
		req.Header.Set(key, value)
	}

	client := *s.client
	client.CheckRedirect = func(req *http.Request, via []*http.Request) error {
		if !followRedirects {
			return http.ErrUseLastResponse
		}
		if len(via) > maxRedirects {
			return fmt.Errorf("stopped after %d redirects", maxRedirects)
		}
		if err := s.policy.checkTarget(req.URL); err != nil {
			return err
		}
		// 一旦跳到别的源，就不再带客户端自己给的凭据；Cookie 罐按新站点另行附加。
		if leftOrigin(req, via) {
			req.Header.Del("Cookie")
			req.Header.Del("Authorization")
			req.Header.Del("Host")
		}
		s.remember(req.URL)
		return nil
	}

	s.remember(targetURL)
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	bodyData, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}

	return &upstreamResponse{
		StatusCode: resp.StatusCode,
		Status:     resp.Status,
		Header:     resp.Header.Clone(),
		Body:       bodyData,
	}, nil
}

// leftOrigin 判断这条跳转链是否离开过最初请求的源（scheme+host+port）。
func leftOrigin(req *http.Request, via []*http.Request) bool {
	first, _ := originKey(via[0].URL)
	for _, hop := range via[1:] {
		if key, _ := originKey(hop.URL); key != first {
			return true
		}
	}
	key, _ := originKey(req.URL)
	return key != first
}

func newProxyPolicy(rawTargets, rawOrigins string) (*proxyPolicy, error) {
	policy := &proxyPolicy{
		allowedTargets: make(map[string]struct{}),
		allowedOrigins: make(map[string]struct{}),
	}
	for _, item := range splitList(rawTargets) {
		key, err := parseOrigin(item)
		if err != nil {
			return nil, fmt.Errorf("invalid allowed target %q: %w", item, err)
		}
		if _, ok := policy.allowedTargets[key]; ok {
			continue
		}
		policy.allowedTargets[key] = struct{}{}
		target, _ := url.Parse(key + "/")
		policy.targetURLs = append(policy.targetURLs, target)
	}
	for _, item := range splitList(rawOrigins) {
		key, err := parseOrigin(item)
		if err != nil {
			return nil, fmt.Errorf("invalid allowed origin %q: %w", item, err)
		}
		policy.allowedOrigins[key] = struct{}{}
	}
	return policy, nil
}

func splitList(raw string) []string {
	var items []string
	for _, item := range strings.Split(raw, ",") {
		if item = strings.TrimSpace(item); item != "" {
			items = append(items, item)
		}
	}
	return items
}

// parseOrigin 把 scheme://host[:port] 规范成带端口的源；不接受路径、查询或通配符。
func parseOrigin(raw string) (string, error) {
	u, err := url.Parse(raw)
	if err != nil {
		return "", err
	}
	if (u.Path != "" && u.Path != "/") || u.RawQuery != "" || u.Fragment != "" {
		return "", errors.New("origin must not contain path, query or fragment")
	}
	return originKey(u)
}

func originKey(u *url.URL) (string, error) {
	scheme := strings.ToLower(u.Scheme)
	if scheme != "http" && scheme != "https" {
		return "", errors.New("scheme must be http or https")
	}
	if u.User != nil || u.Opaque != "" {
		return "", errors.New("userinfo is not allowed")
	}
	host := strings.ToLower(u.Hostname())
	if host == "" || strings.Contains(host, "*") {
		return "", errors.New("host must be an exact name")
	}
	port := u.Port()
	if port == "" {
		port = map[string]string{"http": "80", "https": "443"}[scheme]
	}
	return scheme + "://" + net.JoinHostPort(host, port), nil
}

func (p *proxyPolicy) checkTarget(u *url.URL) error {
	key, err := originKey(u)
	if err != nil {
		return fmt.Errorf("%w: %v", errTargetNotAllowed, err)
	}
	if _, ok := p.allowedTargets[key]; !ok {
		return fmt.Errorf("%w: %s", errTargetNotAllowed, key)
	}
	return nil
}

func (p *proxyPolicy) allowsOrigin(origin string) bool {
	key, err := parseOrigin(origin)
	if err != nil {
		return false
	}
	_, ok := p.allowedOrigins[key]
	return ok
}

// dialContext 在真正建连时解析并检查地址，再直连检查过的 IP，
// 防止白名单域名被解析（或 DNS 重绑定）到内网。
func (p *proxyPolicy) dialContext(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	var ips []netip.Addr
	if ip, err := netip.ParseAddr(host); err == nil {
		ips = []netip.Addr{ip}
	} else if ips, err = net.DefaultResolver.LookupNetIP(ctx, "ip", host); err != nil {
		return nil, err
	}
	for _, ip := range ips {
		if !p.isPublicAddr(ip) {
			return nil, fmt.Errorf("%w: %s resolves to %s", errTargetNotAllowed, host, ip)
		}
	}

	var dialer net.Dialer
	var lastErr error
	for _, ip := range ips {
		conn, err := dialer.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
		if err == nil {
			return conn, nil
		}
		lastErr = err
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("no address for %s", host)
	}
	return nil, lastErr
}

func (p *proxyPolicy) isPublicAddr(ip netip.Addr) bool {
	if p.allowLoopback && ip.IsLoopback() {
		return true
	}
	if ip.Is4In6() || ip.IsLoopback() || ip.IsPrivate() || ip.IsUnspecified() ||
		ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || ip.IsInterfaceLocalMulticast() ||
		ip.IsMulticast() {
		return false
	}
	for _, prefix := range blockedPrefixes {
		if prefix.Contains(ip) {
			return false
		}
	}
	return true
}

func sanitizeHeaders(headers http.Header) map[string]string {
	sanitized := make(map[string]string)
	for key, values := range headers {
		normalized := strings.ToLower(strings.TrimSpace(key))
		if _, ok := passthroughHeaders[normalized]; ok {
			sanitized[normalized] = strings.Join(values, ",")
		}
	}
	return sanitized
}

func createSessionID() string {
	buf := make([]byte, 24)
	if _, err := rand.Read(buf); err != nil {
		panic(err)
	}
	return strings.TrimRight(base64.URLEncoding.EncodeToString(buf), "=")
}

func writeJSON(w http.ResponseWriter, statusCode int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(statusCode)
	if err := json.NewEncoder(w).Encode(value); err != nil && !errors.Is(err, io.EOF) {
		log.Printf("write json failed: %v", err)
	}
}

// applyCORSHeaders 返回 false 表示来源不被允许，已写出 403。
// 没有 Origin 的请求（非浏览器、同源转发）照常放行。
func (s *proxyServer) applyCORSHeaders(w http.ResponseWriter, r *http.Request) bool {
	origin := strings.TrimSpace(r.Header.Get("Origin"))
	if origin == "" {
		return true
	}

	headers := w.Header()
	headers.Add("Vary", "Origin")
	if !s.policy.allowsOrigin(origin) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "来源不被允许"})
		return false
	}

	headers.Set("Access-Control-Allow-Origin", origin)
	headers.Set("Access-Control-Allow-Credentials", "true")
	headers.Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	headers.Set("Access-Control-Allow-Headers", "Content-Type")
	return true
}
