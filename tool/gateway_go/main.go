// 梨课程 OAuth 网关（百度网盘 / GitHub）。
//
// 由 tool/baidu_netdisk_gateway.js 等价重写为 Go，单文件、仅用标准库，
// 编译为静态二进制后由 systemd 直接运行，不需要 Node、PHP 或任何运行时依赖。
//
// 构建：
//   CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o gateway
//
// 运行：./gateway（读取同目录 .env，或直接用 systemd EnvironmentFile 注入）

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"text/template"
	"time"
)

const (
	baiduTokenURL               = "https://openapi.baidu.com/oauth/2.0/token"
	baiduAuthorizeURL           = "https://openapi.baidu.com/oauth/2.0/authorize"
	githubAuthorizeURL          = "https://github.com/login/oauth/authorize"
	githubTokenURL              = "https://github.com/login/oauth/access_token"
	defaultGithubAppRedirectURI = "likecheng://oauth/github"
	requestTimeout              = 8 * time.Second
	maxBodyBytes                = 1 << 20
)

var (
	statePattern         = regexp.MustCompile(`^[A-Za-z0-9._~-]{16,256}$`)
	codeChallengePattern = regexp.MustCompile(`^[A-Za-z0-9_-]{43,128}$`)
	codeVerifierPattern  = regexp.MustCompile(`^[A-Za-z0-9._~-]{43,128}$`)
	slugPattern          = regexp.MustCompile(`^[A-Za-z0-9-]+$`)
	htmlEscaper          = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;")
)

// ---------- 配置 ----------

type config struct {
	BaiduClientID     string
	BaiduClientSecret string
	BaiduRedirectURI  string
	BaiduAppName      string

	GithubClientID       string
	GithubClientSecret   string
	GithubRedirectURI    string
	GithubAppSlug        string
	GithubAppRedirectURI string

	Host string
	Port string
}

func loadConfig() config {
	return config{
		BaiduClientID:        strings.TrimSpace(os.Getenv("BAIDU_CLIENT_ID")),
		BaiduClientSecret:    strings.TrimSpace(os.Getenv("BAIDU_CLIENT_SECRET")),
		BaiduRedirectURI:     strings.TrimSpace(os.Getenv("BAIDU_REDIRECT_URI")),
		BaiduAppName:         strings.TrimSpace(os.Getenv("BAIDU_APP_NAME")),
		GithubClientID:       strings.TrimSpace(os.Getenv("GITHUB_CLIENT_ID")),
		GithubClientSecret:   strings.TrimSpace(os.Getenv("GITHUB_CLIENT_SECRET")),
		GithubRedirectURI:    strings.TrimSpace(os.Getenv("GITHUB_REDIRECT_URI")),
		GithubAppSlug:        strings.TrimSpace(os.Getenv("GITHUB_APP_SLUG")),
		GithubAppRedirectURI: strings.TrimSpace(os.Getenv("GITHUB_APP_REDIRECT_URI")),
		Host:                 envOr("HOST", "127.0.0.1"),
		Port:                 envOr("PORT", "8787"),
	}
}

func envOr(key, fallback string) string {
	if value := strings.TrimSpace(os.Getenv(key)); value != "" {
		return value
	}
	return fallback
}

func (c config) baiduConfigured() bool {
	return c.BaiduClientID != "" && c.BaiduClientSecret != "" &&
		c.BaiduRedirectURI != "" && c.BaiduAppName != ""
}

func (c config) githubConfigured() bool {
	return c.GithubClientID != "" && c.GithubClientSecret != "" &&
		validHTTPSURL(c.GithubRedirectURI) && validAppRedirectURI(c.GithubAppRedirectURI)
}

func (c config) githubAppRedirectURI() string {
	if c.GithubAppRedirectURI == "" {
		return defaultGithubAppRedirectURI
	}
	return c.GithubAppRedirectURI
}

func (c config) githubInstallURL() string {
	if !slugPattern.MatchString(c.GithubAppSlug) {
		return ""
	}
	return "https://github.com/apps/" + c.GithubAppSlug + "/installations/new"
}

// ---------- 响应辅助 ----------

var corsHeaders = map[string]string{
	"Access-Control-Allow-Origin":  "*",
	"Access-Control-Allow-Methods": "GET, POST, OPTIONS",
	"Access-Control-Allow-Headers": "Content-Type",
	"Cache-Control":                "no-store",
}

// marshalJSON 关闭 HTML 转义，避免 & 被写成 \u0026，输出与 JS 版本保持一致。
func marshalJSON(data map[string]any) ([]byte, error) {
	var buffer bytes.Buffer
	encoder := json.NewEncoder(&buffer)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(data); err != nil {
		return nil, err
	}
	return bytes.TrimRight(buffer.Bytes(), "\n"), nil
}

func writeJSON(w http.ResponseWriter, status int, data map[string]any) {
	body, err := marshalJSON(data)
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	for key, value := range corsHeaders {
		w.Header().Set(key, value)
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(body)
}

func writeHTML(w http.ResponseWriter, status int, html string) {
	for key, value := range corsHeaders {
		w.Header().Set(key, value)
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Robots-Tag", "noindex, nofollow")
	w.Header().Set("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
	w.Header().Set("Content-Security-Policy",
		"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; "+
			"base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_, _ = io.WriteString(w, html)
}

func writeRedirect(w http.ResponseWriter, status int, location string) {
	w.Header().Set("Location", location)
	w.WriteHeader(status)
}

// ---------- 页面模板 ----------

type pageData struct {
	Title          string
	Heading        string
	Message        string
	Detail         string
	PrimaryHref    string
	PrimaryText    string
	ShowProgress   bool
	RedirectScript string
}

const pageTemplate = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="color-scheme" content="light dark">
  <meta name="theme-color" content="#f6f3fb" media="(prefers-color-scheme: light)">
  <meta name="theme-color" content="#211d2d" media="(prefers-color-scheme: dark)">
  <title>{{.Title | esc}} - 梨课程</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #f6f3fb;
      --text: #272136;
      --secondary: #716987;
      --brand: #6650a4;
      --brand-strong: #52407f;
      --line: #ded7ea;
      --soft: #ebe5f5;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #211d2d;
        --text: #f5f1fb;
        --secondary: #c9c1da;
        --brand: #b8a7ef;
        --brand-strong: #d0c3f8;
        --line: #433b58;
        --soft: #302a42;
      }
    }
    * { box-sizing: border-box; }
    html, body { min-height: 100%; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC",
        "Microsoft YaHei", sans-serif;
    }
    main {
      width: min(100%, 460px);
      min-height: 100svh;
      margin: 0 auto;
      padding:
        max(28px, env(safe-area-inset-top))
        24px
        max(28px, env(safe-area-inset-bottom));
      display: flex;
      flex-direction: column;
    }
    header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      color: var(--brand);
      font-size: 13px;
      font-weight: 700;
    }
    .channel { color: var(--secondary); font-weight: 600; }
    section { margin: auto 0; padding: 48px 0; }
    .eyebrow {
      margin: 0 0 10px;
      color: var(--brand);
      font-size: 13px;
      font-weight: 700;
    }
    h1 {
      margin: 0;
      font-size: clamp(28px, 8vw, 36px);
      line-height: 1.18;
      letter-spacing: 0;
    }
    .message {
      margin: 14px 0 0;
      color: var(--secondary);
      font-size: 15px;
      line-height: 1.65;
      overflow-wrap: anywhere;
    }
    .detail {
      margin: 8px 0 0;
      color: var(--secondary);
      font-size: 12px;
      line-height: 1.55;
    }
    .progress {
      width: 100%;
      height: 3px;
      margin-top: 28px;
      overflow: hidden;
      background: var(--soft);
      border-radius: 3px;
    }
    .progress span {
      display: block;
      width: 38%;
      height: 100%;
      background: var(--brand);
      border-radius: inherit;
      animation: move 1.25s ease-in-out infinite;
    }
    .action {
      min-height: 46px;
      margin-top: 28px;
      padding: 13px 20px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--brand-strong);
      color: #fff;
      border-radius: 10px;
      text-decoration: none;
      font-size: 15px;
      font-weight: 700;
    }
    .action:focus-visible {
      outline: 3px solid var(--brand);
      outline-offset: 3px;
    }
    footer {
      border-top: 1px solid var(--line);
      padding-top: 16px;
      color: var(--secondary);
      font-size: 11px;
      line-height: 1.55;
    }
    @keyframes move {
      from { transform: translateX(-110%); }
      to { transform: translateX(360%); }
    }
    @media (prefers-reduced-motion: reduce) {
      .progress span { animation: none; width: 100%; }
    }
  </style>
</head>
<body>
  <main>
    <header><span>梨课程</span><span class="channel">GitHub</span></header>
    <section aria-live="polite">
      <p class="eyebrow">{{.Title | esc}}</p>
      <h1>{{.Heading | esc}}</h1>
      <p class="message">{{.Message | esc}}</p>
      {{if .Detail}}<p class="detail">{{.Detail | esc}}</p>{{end}}
      {{if .ShowProgress}}<div class="progress" aria-hidden="true"><span></span></div>{{end}}
      {{if .PrimaryHref}}<a class="action" href="{{.PrimaryHref | esc}}">{{.PrimaryText | esc}}</a>{{end}}
      <noscript><p class="detail">如果没有自动跳转，请点击上方按钮。</p></noscript>
    </section>
    <footer>此页面只用于完成梨课程授权，不保存课程、备份或账号密码。</footer>
  </main>
  {{.RedirectScript}}
</body>
</html>`

var pageTmpl = template.Must(template.New("page").Funcs(template.FuncMap{
	"esc": func(value string) string { return htmlEscaper.Replace(value) },
}).Parse(pageTemplate))

func renderPage(data pageData) string {
	var builder strings.Builder
	if err := pageTmpl.Execute(&builder, data); err != nil {
		return ""
	}
	return builder.String()
}

// encodePairs 按插入顺序拼接查询串，与 URLSearchParams 的输出一致。
func encodePairs(pairs [][2]string) string {
	parts := make([]string, 0, len(pairs))
	for _, pair := range pairs {
		parts = append(parts, url.QueryEscape(pair[0])+"="+url.QueryEscape(pair[1]))
	}
	return strings.Join(parts, "&")
}

func appDeepLink(base string, pairs [][2]string) string {
	separator := "?"
	if strings.Contains(base, "?") {
		separator = "&"
	}
	return base + separator + encodePairs(pairs)
}

// jsonStringLiteral 把字符串编码为 JSON 字符串字面量（含引号），不转义 HTML 字符。
func jsonStringLiteral(value string) (string, bool) {
	var buffer bytes.Buffer
	encoder := json.NewEncoder(&buffer)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		return "", false
	}
	return strings.TrimRight(buffer.String(), "\n"), true
}

func redirectScript(href string, delayMs int) string {
	if href == "" || delayMs <= 0 {
		return ""
	}
	literal, ok := jsonStringLiteral(href)
	if !ok {
		return ""
	}
	return fmt.Sprintf("<script>setTimeout(() => { window.location.href = %s; }, %d);</script>", literal, delayMs)
}

func renderAppCallbackHTML(title, message string, pairs [][2]string, appRedirectURI string) string {
	href := appDeepLink(appRedirectURI, pairs)
	return renderPage(pageData{
		Title:          title,
		Heading:        "正在返回梨课程",
		Message:        message,
		PrimaryHref:    href,
		PrimaryText:    "返回梨课程",
		ShowProgress:   true,
		RedirectScript: redirectScript(href, 800),
	})
}

func renderOAuthCallbackHTML(title, code, state, appRedirectURI string) string {
	pairs := [][2]string{{"code", code}}
	if state != "" {
		pairs = append(pairs, [2]string{"state", state})
	}
	return renderAppCallbackHTML(title, "授权已经完成，正在返回梨课程。", pairs, appRedirectURI)
}

func renderCallbackErrorHTML(message, appRedirectURI, errorCode, detail string) string {
	if appRedirectURI == "" {
		appRedirectURI = defaultGithubAppRedirectURI
	}
	if errorCode == "" {
		errorCode = "oauth_failed"
	}
	href := appDeepLink(appRedirectURI, [][2]string{{"error", errorCode}})
	return renderPage(pageData{
		Title:       "GitHub",
		Heading:     "授权没有完成",
		Message:     message,
		Detail:      detail,
		PrimaryHref: href,
		PrimaryText: "返回梨课程",
	})
}

func renderStatusHTML() string {
	return renderPage(pageData{
		Title:   "服务状态",
		Heading: "梨课程服务正常",
		Message: "授权服务可用。请从梨课程内发起网盘或 GitHub 连接。",
	})
}

// ---------- 校验 ----------

func validState(value string) bool {
	return statePattern.MatchString(value)
}

func validCodeChallenge(value string) bool {
	return codeChallengePattern.MatchString(value)
}

func validCodeVerifier(value string) bool {
	return codeVerifierPattern.MatchString(value)
}

func validHTTPSURL(value string) bool {
	parsed, err := url.Parse(value)
	if err != nil {
		return false
	}
	return parsed.Scheme == "https" && parsed.Host != ""
}

func validAppRedirectURI(value string) bool {
	if value == "" {
		value = defaultGithubAppRedirectURI
	}
	parsed, err := url.Parse(value)
	if err != nil {
		return false
	}
	return parsed.Scheme == "likecheng" && parsed.Host == "oauth"
}

func normalizeError(value, fallback string) string {
	if trimmed := strings.TrimSpace(value); trimmed != "" {
		return trimmed
	}
	return fallback
}

// ---------- 授权链接 ----------

func baiduAuthorizationURL(query url.Values, cfg config) string {
	params := url.Values{}
	params.Set("response_type", "code")
	params.Set("client_id", cfg.BaiduClientID)
	params.Set("redirect_uri", cfg.BaiduRedirectURI)
	params.Set("scope", "basic,netdisk")
	params.Set("display", "mobile")
	if state := query.Get("state"); state != "" {
		params.Set("state", state)
	}
	return baiduAuthorizeURL + "?" + params.Encode()
}

func githubAuthorizationURL(query url.Values, cfg config) (string, error) {
	state := query.Get("state")
	challenge := query.Get("code_challenge")
	if !validState(state) {
		return "", errors.New("Invalid or missing state")
	}
	if !validCodeChallenge(challenge) {
		return "", errors.New("Invalid or missing code_challenge")
	}
	params := url.Values{}
	params.Set("client_id", cfg.GithubClientID)
	params.Set("redirect_uri", cfg.GithubRedirectURI)
	params.Set("state", state)
	params.Set("scope", "offline_access")
	params.Set("code_challenge", challenge)
	params.Set("code_challenge_method", "S256")
	params.Set("prompt", "select_account")
	return githubAuthorizeURL + "?" + params.Encode(), nil
}

// ---------- 令牌交换 ----------

type tokenResult struct {
	status int
	body   map[string]any
}

func postForm(ctx context.Context, endpoint string, form url.Values, headers map[string]string, timeoutMessage string) (int, map[string]any, error) {
	ctx, cancel := context.WithTimeout(ctx, requestTimeout)
	defer cancel()

	request, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, strings.NewReader(form.Encode()))
	if err != nil {
		return 0, nil, err
	}
	request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	for key, value := range headers {
		request.Header.Set(key, value)
	}

	response, err := http.DefaultClient.Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) || os.IsTimeout(err) {
			return 0, nil, errors.New(timeoutMessage)
		}
		var netErr net.Error
		if errors.As(err, &netErr) && netErr.Timeout() {
			return 0, nil, errors.New(timeoutMessage)
		}
		return 0, nil, err
	}
	defer response.Body.Close()

	raw, err := io.ReadAll(io.LimitReader(response.Body, maxBodyBytes))
	if err != nil {
		return 0, nil, err
	}
	data := map[string]any{}
	if len(raw) > 0 {
		if err := json.Unmarshal(raw, &data); err != nil {
			return 0, nil, errors.New("OAuth provider returned invalid JSON")
		}
	}
	return response.StatusCode, data, nil
}

func exchangeBaiduToken(ctx context.Context, body map[string]any, cfg config) tokenResult {
	code := stringField(body, "code")
	grantType := stringFieldDefault(body, "grant_type", "authorization_code")
	refreshToken := stringField(body, "refresh_token")

	form := url.Values{}
	form.Set("client_id", cfg.BaiduClientID)
	form.Set("client_secret", cfg.BaiduClientSecret)

	switch grantType {
	case "refresh_token":
		if refreshToken == "" {
			return tokenResult{400, map[string]any{"success": false, "error": "Missing refresh_token"}}
		}
		form.Set("grant_type", "refresh_token")
		form.Set("refresh_token", refreshToken)
	case "authorization_code":
		if code == "" {
			return tokenResult{400, map[string]any{"success": false, "error": "Missing authorization code"}}
		}
		form.Set("grant_type", "authorization_code")
		form.Set("code", code)
		form.Set("redirect_uri", cfg.BaiduRedirectURI)
	default:
		return tokenResult{400, map[string]any{"success": false, "error": "Unsupported grant_type"}}
	}

	status, data, err := postForm(ctx, baiduTokenURL, form, nil, "Baidu API request timeout")
	if err != nil {
		return tokenResult{502, map[string]any{"success": false, "error": err.Error()}}
	}
	if status < 200 || status >= 300 || hasError(data) {
		return tokenResult{400, map[string]any{
			"success": false,
			"error":   normalizeError(stringFieldDefault(data, "error_description", stringField(data, "error")), "Baidu OAuth failed"),
		}}
	}

	payload := map[string]any{"success": true}
	copyIfPresent(payload, data, "access_token", "refresh_token", "expires_in")
	payload["scope"] = stringField(data, "scope")
	return tokenResult{200, payload}
}

func exchangeGithubToken(ctx context.Context, body map[string]any, cfg config) tokenResult {
	if !cfg.githubConfigured() {
		return tokenResult{500, map[string]any{"success": false, "error": "GitHub server configuration missing"}}
	}

	code := stringField(body, "code")
	grantType := stringFieldDefault(body, "grant_type", "authorization_code")
	refreshToken := stringField(body, "refresh_token")
	codeVerifier := stringField(body, "code_verifier")

	form := url.Values{}
	form.Set("client_id", cfg.GithubClientID)
	form.Set("client_secret", cfg.GithubClientSecret)

	switch grantType {
	case "refresh_token":
		if refreshToken == "" {
			return tokenResult{400, map[string]any{"success": false, "error": "Missing refresh_token"}}
		}
		form.Set("grant_type", "refresh_token")
		form.Set("refresh_token", refreshToken)
	case "authorization_code":
		if code == "" {
			return tokenResult{400, map[string]any{"success": false, "error": "Missing authorization code"}}
		}
		if !validCodeVerifier(codeVerifier) {
			return tokenResult{400, map[string]any{"success": false, "error": "Invalid or missing code_verifier"}}
		}
		form.Set("grant_type", "authorization_code")
		form.Set("code", code)
		form.Set("code_verifier", codeVerifier)
		form.Set("redirect_uri", cfg.GithubRedirectURI)
	default:
		return tokenResult{400, map[string]any{"success": false, "error": "Unsupported grant_type"}}
	}

	headers := map[string]string{
		"Accept":     "application/json",
		"User-Agent": "LiKeCheng-OAuth-Gateway",
	}
	status, data, err := postForm(ctx, githubTokenURL, form, headers, "GitHub API request timeout")
	if err != nil {
		return tokenResult{502, map[string]any{"success": false, "error": err.Error()}}
	}
	if status < 200 || status >= 300 || hasError(data) {
		return tokenResult{400, map[string]any{
			"success": false,
			"error":   normalizeError(stringFieldDefault(data, "error_description", stringField(data, "error")), "GitHub OAuth failed"),
		}}
	}

	payload := map[string]any{"success": true}
	copyIfPresent(payload, data, "access_token", "refresh_token", "expires_in",
		"refresh_token_expires_in", "token_type")
	payload["scope"] = stringField(data, "scope")
	return tokenResult{200, payload}
}

func hasError(data map[string]any) bool {
	value, ok := data["error"]
	if !ok || value == nil {
		return false
	}
	if text, isString := value.(string); isString {
		return text != ""
	}
	return true
}

func copyIfPresent(dst, src map[string]any, keys ...string) {
	for _, key := range keys {
		if value, ok := src[key]; ok && value != nil {
			dst[key] = value
		}
	}
}

func stringField(data map[string]any, key string) string {
	value, ok := data[key]
	if !ok || value == nil {
		return ""
	}
	if text, isString := value.(string); isString {
		return text
	}
	return fmt.Sprint(value)
}

func stringFieldDefault(data map[string]any, key, fallback string) string {
	value, ok := data[key]
	if !ok || value == nil {
		return fallback
	}
	if text, isString := value.(string); isString {
		if text == "" {
			return fallback
		}
		return text
	}
	return fmt.Sprint(value)
}

// ---------- HTTP 处理 ----------

type server struct {
	cfg config
}

func (s *server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodOptions {
		for key, value := range corsHeaders {
			w.Header().Set(key, value)
		}
		w.WriteHeader(http.StatusNoContent)
		return
	}

	if r.URL.Path == "/healthz" && (r.Method == http.MethodGet || r.Method == http.MethodHead) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		w.WriteHeader(http.StatusOK)
		_, _ = io.WriteString(w, "ok")
		return
	}

	path := strings.TrimRight(r.URL.Path, "/")
	if path == "" {
		path = "/"
	}
	query := r.URL.Query()

	if r.Method == http.MethodGet || r.Method == http.MethodHead {
		s.handleGet(w, r, path, query)
		return
	}
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", "GET, POST, OPTIONS")
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{
			"success": false,
			"error":   "Method " + r.Method + " not allowed",
		})
		return
	}
	s.handlePost(w, r)
}

func (s *server) handleGet(w http.ResponseWriter, r *http.Request, path string, query url.Values) {
	cfg := s.cfg

	switch path {
	case "/github/authorize":
		if !cfg.githubConfigured() {
			writeHTML(w, 500, renderCallbackErrorHTML(
				"GitHub 授权服务暂时不可用，请稍后重试。",
				cfg.githubAppRedirectURI(), "service_unavailable", ""))
			return
		}
		target, err := githubAuthorizationURL(query, cfg)
		if err != nil {
			writeHTML(w, 400, renderCallbackErrorHTML(
				"授权请求不完整，请返回梨课程重新连接。",
				cfg.githubAppRedirectURI(), "invalid_request", err.Error()))
			return
		}
		writeRedirect(w, http.StatusFound, target)
		return

	case "/github/callback":
		if !cfg.githubConfigured() {
			writeHTML(w, 500, renderCallbackErrorHTML(
				"GitHub 授权服务暂时不可用，请稍后重试。",
				cfg.githubAppRedirectURI(), "service_unavailable", ""))
			return
		}
		if oauthError := query.Get("error"); oauthError != "" {
			message := "GitHub 没有完成这次授权，请返回梨课程后重试。"
			code := "oauth_failed"
			if oauthError == "access_denied" {
				message = "你已取消 GitHub 授权。"
				code = "access_denied"
			}
			writeHTML(w, 400, renderCallbackErrorHTML(
				message, cfg.githubAppRedirectURI(), code,
				normalizeError(query.Get("error_description"), "")))
			return
		}
		code := query.Get("code")
		state := query.Get("state")
		if code == "" || !validState(state) {
			writeHTML(w, 400, renderCallbackErrorHTML(
				"授权信息不完整，请返回梨课程重新连接。",
				cfg.githubAppRedirectURI(), "invalid_callback", ""))
			return
		}
		writeHTML(w, 200, renderOAuthCallbackHTML(
			"GitHub 授权成功", code, state, cfg.githubAppRedirectURI()))
		return

	case "/github/setup":
		if !cfg.githubConfigured() {
			writeHTML(w, 500, renderCallbackErrorHTML(
				"GitHub 授权服务暂时不可用，请稍后重试。",
				cfg.githubAppRedirectURI(), "service_unavailable", ""))
			return
		}
		pairs := [][2]string{{"setup", "1"}}
		if installationID := query.Get("installation_id"); installationID != "" {
			pairs = append(pairs, [2]string{"installation_id", installationID})
		}
		if setupAction := query.Get("setup_action"); setupAction != "" {
			pairs = append(pairs, [2]string{"setup_action", setupAction})
		}
		writeHTML(w, 200, renderAppCallbackHTML(
			"GitHub App 安装完成",
			"GitHub App 已连接，正在返回梨课程刷新私有仓库列表。",
			pairs, cfg.githubAppRedirectURI()))
		return
	}

	switch query.Get("action") {
	case "github_authorize":
		if !cfg.githubConfigured() {
			writeJSON(w, 500, map[string]any{"success": false, "error": "GitHub server configuration missing"})
			return
		}
		target, err := githubAuthorizationURL(query, cfg)
		if err != nil {
			writeJSON(w, 400, map[string]any{"success": false, "error": err.Error()})
			return
		}
		writeRedirect(w, http.StatusFound, target)
		return

	case "github_config":
		configured := cfg.githubConfigured()
		status := 200
		if !configured {
			status = 500
		}
		writeJSON(w, status, map[string]any{
			"success":          configured,
			"provider":         "github",
			"configured":       configured,
			"app_redirect_uri": cfg.githubAppRedirectURI(),
			"install_url":      cfg.githubInstallURL(),
		})
		return

	case "config":
		if !cfg.baiduConfigured() {
			writeJSON(w, 500, map[string]any{"success": false, "error": "Server configuration missing"})
			return
		}
		writeJSON(w, 200, map[string]any{
			"success":  true,
			"app_name": cfg.BaiduAppName,
			"scope":    "basic,netdisk",
		})
		return

	case "authorize":
		if !cfg.baiduConfigured() {
			writeJSON(w, 500, map[string]any{"success": false, "error": "Server configuration missing"})
			return
		}
		writeRedirect(w, http.StatusFound, baiduAuthorizationURL(query, cfg))
		return
	}

	if code := query.Get("code"); code != "" {
		if !cfg.baiduConfigured() {
			writeHTML(w, 500, renderCallbackErrorHTML(
				"Baidu server configuration missing",
				defaultGithubAppRedirectURI, "oauth_failed", ""))
			return
		}
		writeHTML(w, 200, renderOAuthCallbackHTML(
			"百度网盘授权成功", code, query.Get("state"), "likecheng://oauth/baidu"))
		return
	}

	if strings.Contains(r.Header.Get("Accept"), "text/html") {
		writeHTML(w, 200, renderStatusHTML())
		return
	}
	writeJSON(w, 200, map[string]any{
		"service":   "LiKeCheng OAuth Gateway",
		"status":    "operational",
		"providers": []string{"baidu", "github"},
		"privacy":   "stateless-token-exchange",
	})
}

func (s *server) handlePost(w http.ResponseWriter, r *http.Request) {
	raw, err := io.ReadAll(io.LimitReader(r.Body, maxBodyBytes))
	if err != nil {
		writeJSON(w, 400, map[string]any{"success": false, "error": "Invalid JSON payload"})
		return
	}

	var decoded any
	if len(raw) == 0 || json.Unmarshal(raw, &decoded) != nil {
		writeJSON(w, 400, map[string]any{"success": false, "error": "Invalid JSON payload"})
		return
	}

	body, _ := decoded.(map[string]any)
	if body == nil {
		body = map[string]any{}
	}

	provider := strings.ToLower(stringFieldDefault(body, "provider", "baidu"))
	switch provider {
	case "github":
		result := exchangeGithubToken(r.Context(), body, s.cfg)
		writeJSON(w, result.status, result.body)
	case "baidu":
		if !s.cfg.baiduConfigured() {
			writeJSON(w, 500, map[string]any{"success": false, "error": "Server configuration missing"})
			return
		}
		result := exchangeBaiduToken(r.Context(), body, s.cfg)
		writeJSON(w, result.status, result.body)
	default:
		writeJSON(w, 400, map[string]any{"success": false, "error": "Unsupported provider: " + provider})
	}
}

// ---------- 进程入口 ----------

func loadEnvFile(path string) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return
	}
	for _, line := range strings.Split(string(raw), "\n") {
		trimmed := strings.TrimSpace(strings.TrimSuffix(line, "\r"))
		if trimmed == "" || strings.HasPrefix(trimmed, "#") {
			continue
		}
		eq := strings.Index(trimmed, "=")
		if eq <= 0 {
			continue
		}
		key := strings.TrimSpace(trimmed[:eq])
		value := strings.TrimSpace(trimmed[eq+1:])
		if len(value) >= 2 {
			first, last := value[0], value[len(value)-1]
			if (first == '"' && last == '"') || (first == '\'' && last == '\'') {
				value = value[1 : len(value)-1]
			}
		}
		if _, exists := os.LookupEnv(key); !exists {
			_ = os.Setenv(key, value)
		}
	}
}

func main() {
	executable, err := os.Executable()
	if err == nil {
		loadEnvFile(filepath.Join(filepath.Dir(executable), ".env"))
	}
	loadEnvFile(".env")

	cfg := loadConfig()
	handler := &server{cfg: cfg}

	address := net.JoinHostPort(cfg.Host, cfg.Port)
	httpServer := &http.Server{
		Addr:              address,
		Handler:           logRequests(handler),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       65 * time.Second,
	}

	log.Printf("[gateway] listening on http://%s", address)
	if !cfg.baiduConfigured() {
		log.Printf("[gateway] 缺少百度环境变量：BAIDU_CLIENT_ID / BAIDU_CLIENT_SECRET / BAIDU_REDIRECT_URI / BAIDU_APP_NAME")
	}

	shutdown := make(chan os.Signal, 1)
	signal.Notify(shutdown, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-shutdown
		log.Printf("[gateway] 收到停止信号，关闭监听")
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = httpServer.Shutdown(ctx)
	}()

	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("[gateway] 启动失败: %v", err)
	}
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (recorder *statusRecorder) WriteHeader(status int) {
	recorder.status = status
	recorder.ResponseWriter.WriteHeader(status)
}

func logRequests(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		started := time.Now()
		recorder := &statusRecorder{ResponseWriter: w, status: 200}
		next.ServeHTTP(recorder, r)
		log.Printf("[gateway] %s %s %d %dms", r.Method, r.URL.RequestURI(), recorder.status, time.Since(started).Milliseconds())
	})
}
