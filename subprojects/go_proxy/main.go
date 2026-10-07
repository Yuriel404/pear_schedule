package main

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"strings"
	"sync"
	"time"
)

const (
	proxySessionCookieName = "njust_schedule_proxy_session"
	idleSessionTimeout     = 2 * time.Hour
	cleanupInterval        = 10 * time.Minute
)

var (
	passthroughHeaders = map[string]struct{}{
		"content-type":  {},
		"location":      {},
		"cache-control": {},
	}
)

type proxyServer struct {
	mu       sync.RWMutex
	sessions map[string]*proxySession
}

type proxySession struct {
	client       *http.Client
	cookies      map[string]*http.Cookie
	lastAccessAt time.Time
}

type proxyEnvelope struct {
	Method          string            `json:"method"`
	URL             string            `json:"url"`
	Headers         map[string]string `json:"headers"`
	BodyBase64      *string           `json:"bodyBase64"`
	FollowRedirects bool              `json:"followRedirects"`
}

type proxyResponse struct {
	StatusCode    int               `json:"statusCode"`
	ReasonPhrase  string            `json:"reasonPhrase,omitempty"`
	Headers       map[string]string `json:"headers"`
	BodyBase64    string            `json:"bodyBase64"`
	HasActiveLogin bool             `json:"hasActiveLogin"`
}

type sessionRequest struct {
	Reset bool `json:"reset"`
}

func main() {
	host := flag.String("host", "0.0.0.0", "listen host")
	port := flag.Int("port", 8081, "listen port")
	flag.Parse()

	server := &proxyServer{
		sessions: make(map[string]*proxySession),
	}

	go server.cleanupLoop()

	mux := http.NewServeMux()
	mux.HandleFunc("/__proxy__/health", server.handleHealth)
	mux.HandleFunc("/__proxy__/session", server.handleSession)
	mux.HandleFunc("/__proxy__/request", server.handleRequest)

	address := fmt.Sprintf("%s:%d", *host, *port)
	log.Printf("Go proxy listening on http://%s", address)
	if err := http.ListenAndServe(address, mux); err != nil {
		log.Fatal(err)
	}
}

func (s *proxyServer) handleHealth(w http.ResponseWriter, r *http.Request) {
	applyCORSHeaders(w, r)
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *proxyServer) handleSession(w http.ResponseWriter, r *http.Request) {
	applyCORSHeaders(w, r)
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

	sessionID, session := s.ensureSession(w, r, req.Reset)
	_ = sessionID
	log.Printf("[proxy][session] reset=%t hasActiveLogin=%t", req.Reset, session.hasActiveLogin())
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"hasActiveLogin": session.hasActiveLogin(),
	})
}

func (s *proxyServer) handleRequest(w http.ResponseWriter, r *http.Request) {
	applyCORSHeaders(w, r)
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

	_, session := s.ensureSession(w, r, false)
	log.Printf("[proxy][request] method=%s url=%s followRedirects=%t", method, rawURL, envelope.FollowRedirects)
	response, err := session.send(method, targetURL, envelope.Headers, bodyBytes, envelope.FollowRedirects)
	if err != nil {
		log.Printf("proxy request failed: %v", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "代理请求失败"})
		return
	}
	log.Printf("[proxy][response] method=%s url=%s status=%d hasActiveLogin=%t", method, rawURL, response.StatusCode, session.hasActiveLogin())

	writeJSON(w, http.StatusOK, proxyResponse{
		StatusCode:    response.StatusCode,
		ReasonPhrase:  response.Status,
		Headers:       sanitizeHeaders(response.Header),
		BodyBase64:    base64.StdEncoding.EncodeToString(response.Body),
		HasActiveLogin: session.hasActiveLogin(),
	})
}

func (s *proxyServer) ensureSession(w http.ResponseWriter, r *http.Request, reset bool) (string, *proxySession) {
	var sessionID string
	if cookie, err := r.Cookie(proxySessionCookieName); err == nil {
		sessionID = cookie.Value
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	session := s.sessions[sessionID]
	if session == nil {
		sessionID = createSessionID()
		session = newProxySession()
		s.sessions[sessionID] = session
	} else if reset {
		session = newProxySession()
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
	return sessionID, session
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

func newProxySession() *proxySession {
	jar, err := cookiejar.New(nil)
	if err != nil {
		panic(err)
	}
	return &proxySession{
		client: &http.Client{
			Jar:     jar,
			Timeout: 40 * time.Second,
		},
		cookies:      make(map[string]*http.Cookie),
		lastAccessAt: time.Now(),
	}
}

func (s *proxySession) touch() {
	s.lastAccessAt = time.Now()
}

func (s *proxySession) hasActiveLogin() bool {
	cookie := s.cookies["JSESSIONID"]
	return cookie != nil && cookie.Value != ""
}

type upstreamResponse struct {
	StatusCode int
	Status     string
	Header     http.Header
	Body       []byte
}

func (s *proxySession) send(method string, targetURL *url.URL, headers map[string]string, bodyBytes []byte, followRedirects bool) (*upstreamResponse, error) {
	var body io.Reader
	if len(bodyBytes) > 0 {
		body = bytes.NewReader(bodyBytes)
	}

	req, err := http.NewRequest(method, targetURL.String(), body)
	if err != nil {
		return nil, err
	}
	for key, value := range headers {
		req.Header.Set(key, value)
	}

	client := *s.client
	if !followRedirects {
		client.CheckRedirect = func(req *http.Request, via []*http.Request) error {
			return http.ErrUseLastResponse
		}
	}

	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	for _, cookie := range resp.Cookies() {
		cloned := *cookie
		s.cookies[cookie.Name] = &cloned
	}
	if resp.Request != nil && resp.Request.URL != nil && s.client.Jar != nil {
		for _, cookie := range s.client.Jar.Cookies(resp.Request.URL) {
			cloned := *cookie
			s.cookies[cookie.Name] = &cloned
		}
	}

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

func applyCORSHeaders(w http.ResponseWriter, r *http.Request) {
	origin := strings.TrimSpace(r.Header.Get("Origin"))
	if origin == "" {
		return
	}

	headers := w.Header()
	headers.Set("Access-Control-Allow-Origin", origin)
	headers.Set("Access-Control-Allow-Credentials", "true")
	headers.Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	headers.Set("Access-Control-Allow-Headers", "Content-Type")
	headers.Add("Vary", "Origin")
}
