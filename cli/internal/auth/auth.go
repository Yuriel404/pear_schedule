// Package auth 实现南理工统一身份认证（IDS/CAS）登录与教务会话建立。
package auth

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"regexp"
	"strings"
	"time"

	"golang.org/x/net/html"
	"golang.org/x/net/publicsuffix"
)

// 常量：与官方客户端保持一致。
const (
	IDSAuthBase      = "https://ids.njust.edu.cn/authserver"
	IDSEhallService  = "https%3A%2F%2Fehall2.njust.edu.cn%2Flogin"
	IDSLoginURL      = IDSAuthBase + "/login?service=" + IDSEhallService
	PortalHomeURL    = "https://ehall2.njust.edu.cn/login"
	ServiceShowURL   = "https://ehall2.njust.edu.cn/serviceShow?isMobile=0"
	BkjwSSOURL       = "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp"
	YjsLeftMenuURL   = "https://yjs.njust.edu.cn/Gstudent/leftmenu.aspx?UID="
	GradServiceID    = "854314156332171264"
	DefaultUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36 LiKeCheng/1.0"
)

var randomChars = []byte("ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678")

// CaptchaError 表示需要用户输入验证码。
type CaptchaError struct {
	Image []byte
}

func (e *CaptchaError) Error() string { return "统一身份认证需要验证码" }

// SingleSessionError 表示账号在别处登录，需要用户决定是否继续。
type SingleSessionError struct {
	HTML string
	Tip  string
}

func (e *SingleSessionError) Error() string {
	if e.Tip != "" {
		return "账号已在其他设备登录：" + e.Tip
	}
	return "账号已在其他设备登录"
}

// AuthError 是登录失败。
type AuthError struct{ Message string }

func (e *AuthError) Error() string { return e.Message }

// Credential 是登录凭据。
type Credential struct {
	StudentID string
	Password  string
	Captcha   string
}

// Result 是登录结果。
type Result struct {
	StudentID   string
	Graduate    bool
	Jar         http.CookieJar
	Cookies     []*http.Cookie
	ScheduleURL string
	ScoreURL    string
}

// Client 是登录客户端（手动处理跳转）。
type Client struct {
	HTTP *http.Client
	UA   string
}

// NewClient 创建登录客户端（CookieJar 内部共享）。
func NewClient() (*Client, error) {
	jar, err := cookiejar.New(&cookiejar.Options{PublicSuffixList: publicsuffix.List})
	if err != nil {
		return nil, err
	}
	return &Client{
		HTTP: &http.Client{
			Timeout: 30 * time.Second,
			Jar:     jar,
			CheckRedirect: func(req *http.Request, via []*http.Request) error {
				return http.ErrUseLastResponse
			},
		},
		UA: DefaultUserAgent,
	}, nil
}

// Jar 返回 CookieJar。
func (c *Client) Jar() http.CookieJar { return c.HTTP.Jar }

// IsGraduateID 判断学号是否属于研究生（去掉字母前缀后首位不是 9 即研究生）。
func IsGraduateID(studentID string) bool {
	id := strings.ToUpper(strings.TrimSpace(studentID))
	id = strings.TrimLeft(id, "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
	if id == "" {
		return false
	}
	return id[0] != '9'
}

// Login 执行完整登录。可能返回 *CaptchaError / *SingleSessionError。
func (c *Client) Login(ctx context.Context, cred Credential) (*Result, error) {
	studentID := strings.TrimSpace(cred.StudentID)
	if studentID == "" || cred.Password == "" {
		return nil, &AuthError{Message: "学号和密码不能为空"}
	}
	loginPageURL := IDSLoginURL
	page, finalURL, err := c.getFollow(ctx, loginPageURL, "", 10)
	if err != nil {
		return nil, fmt.Errorf("打开统一身份认证登录页失败：%w", err)
	}
	if isSingleSessionPage(page) {
		return nil, &SingleSessionError{HTML: string(page), Tip: extractSingleSessionTip(page)}
	}
	execution, salt, err := extractLoginForm(page)
	if err != nil {
		return nil, err
	}
	needCaptcha, err := c.needCaptcha(ctx, studentID)
	if err != nil {
		return nil, err
	}
	if needCaptcha && strings.TrimSpace(cred.Captcha) == "" {
		img, err := c.fetchCaptcha(ctx)
		if err != nil {
			return nil, err
		}
		return nil, &CaptchaError{Image: img}
	}
	encrypted, err := EncryptPassword(cred.Password, salt)
	if err != nil {
		return nil, err
	}
	form := url.Values{}
	form.Set("username", studentID)
	form.Set("password", encrypted)
	form.Set("execution", execution)
	form.Set("_eventId", "submit")
	form.Set("captcha", strings.TrimSpace(cred.Captcha))
	form.Set("lt", "")
	form.Set("cllt", "userNameLogin")
	form.Set("dllt", "generalLogin")
	form.Set("rememberMe", "true")
	body, status, location, err := c.postNoRedirect(ctx, finalURL, form, finalURL)
	if err != nil {
		return nil, fmt.Errorf("提交登录表单失败：%w", err)
	}
	if status >= 300 && status < 400 {
		if location == "" {
			return nil, &AuthError{Message: "登录跳转缺少 Location，可能页面改版"}
		}
		next, err := resolveURL(finalURL, location)
		if err != nil {
			return nil, err
		}
		body, _, err = c.followRedirects(ctx, next, finalURL, 15)
		if err != nil {
			return nil, err
		}
	}
	if msg := extractFormError(body); msg != "" {
		return nil, &AuthError{Message: "登录失败：" + msg}
	}
	if isLoginPage(body) {
		return nil, &AuthError{Message: "登录失败，请检查学号、密码或验证码"}
	}
	return c.finishLogin(ctx, studentID)
}

// ContinueSingleSession 在用户确认后继续登录（踢掉其他设备）。
func (c *Client) ContinueSingleSession(ctx context.Context, pageHTML string) (*Result, error) {
	action, fields, err := parseContinueForm([]byte(pageHTML), IDSLoginURL)
	if err != nil {
		return nil, err
	}
	form := url.Values{}
	for k, v := range fields {
		form.Set(k, v)
	}
	body, status, location, err := c.postNoRedirect(ctx, action, form, IDSLoginURL)
	if err != nil {
		return nil, fmt.Errorf("提交继续登录表单失败：%w", err)
	}
	if status >= 300 && status < 400 {
		if location == "" {
			return nil, &AuthError{Message: "继续登录跳转缺少 Location"}
		}
		next, err := resolveURL(action, location)
		if err != nil {
			return nil, err
		}
		body, _, err = c.followRedirects(ctx, next, action, 15)
		if err != nil {
			return nil, err
		}
	}
	if isLoginPage(body) {
		return nil, &AuthError{Message: "继续登录失败，请重新运行 njust-cli login"}
	}
	// 学号未提供，交给调用方补写；这里从 URL 无法可靠取到，返回空学号。
	return c.finishLogin(ctx, "")
}

func (c *Client) finishLogin(ctx context.Context, studentID string) (*Result, error) {
	grad := IsGraduateID(studentID)
	result := &Result{StudentID: studentID, Graduate: grad}
	if grad {
		if err := c.finishGraduateLogin(ctx, result); err != nil {
			return nil, err
		}
	} else {
		if err := c.finishUndergraduateLogin(ctx, result); err != nil {
			return nil, err
		}
	}
	result.Cookies = allCookies(c.HTTP.Jar)
	result.Jar = c.HTTP.Jar
	return result, nil
}

func (c *Client) finishUndergraduateLogin(ctx context.Context, result *Result) error {
	body, finalURL, err := c.getFollow(ctx, BkjwSSOURL, IDSLoginURL, 15)
	if err != nil {
		return fmt.Errorf("进入本科教务失败：%w", err)
	}
	_ = finalURL
	if !bytes.Contains(body, []byte("Top1_divLoginName")) && !bytes.Contains(body, []byte("学生个人中心")) {
		if isLoginPage(body) {
			return &AuthError{Message: "本科教务系统登录未完成，请重新登录"}
		}
		return &AuthError{Message: "本科教务系统登录未完成（页面未出现登录标识）"}
	}
	return nil
}

type grantResponse struct {
	Data struct {
		GrantData []struct {
			ServiceURL string `json:"serviceUrl"`
		} `json:"grantData"`
	} `json:"data"`
}

func (c *Client) finishGraduateLogin(ctx context.Context, result *Result) error {
	u, _ := url.Parse(ServiceShowURL)
	q := u.Query()
	q.Set("isMobile", "0")
	q.Set("serviceId", GradServiceID)
	q.Set("_t", fmt.Sprintf("%d", time.Now().UnixMilli()))
	u.RawQuery = q.Encode()
	body, _, err := c.getFollow(ctx, u.String(), IDSLoginURL, 10)
	if err != nil {
		return fmt.Errorf("研究生服务授权失败：%w", err)
	}
	var grant grantResponse
	if err := json.Unmarshal(body, &grant); err != nil {
		return fmt.Errorf("研究生服务授权响应解析失败：%w", err)
	}
	if len(grant.Data.GrantData) == 0 || grant.Data.GrantData[0].ServiceURL == "" {
		return &AuthError{Message: "研究生服务授权失败"}
	}
	serviceURL := strings.ReplaceAll(grant.Data.GrantData[0].ServiceURL, "&amp;", "&")
	if _, _, err := c.getFollow(ctx, serviceURL, IDSLoginURL, 10); err != nil {
		return fmt.Errorf("进入研究生门户失败：%w", err)
	}
	menuBody, _, err := c.getFollow(ctx, YjsLeftMenuURL+url.QueryEscape(result.StudentID), serviceURL, 10)
	if err != nil {
		return fmt.Errorf("读取研究生菜单失败：%w", err)
	}
	result.ScheduleURL, result.ScoreURL = extractGraduateMenus(menuBody)
	if result.ScheduleURL == "" {
		return &AuthError{Message: "未找到研究生课表入口"}
	}
	return nil
}

var nodesRe = regexp.MustCompile(`name\s*:\s*'([^']+)'[^}]*?url\s*:\s*'([^']+)'`)

func extractGraduateMenus(page []byte) (scheduleURL, scoreURL string) {
	base, _ := url.Parse("https://yjs.njust.edu.cn/Gstudent/")
	for _, m := range nodesRe.FindAllSubmatch(page, -1) {
		name, raw := string(m[1]), string(m[2])
		ref, err := url.Parse(strings.ReplaceAll(raw, "&amp;", "&"))
		if err != nil {
			continue
		}
		resolved := base.ResolveReference(ref).String()
		if strings.Contains(name, "课表") && scheduleURL == "" {
			scheduleURL = resolved
		}
		if strings.Contains(name, "成绩") && scoreURL == "" {
			scoreURL = resolved
		}
	}
	return
}

// ---------- 密码加密 ----------

// EncryptPassword 复刻 IDS 登录页的密码加密：AES-128-CBC + PKCS7，随机 64 字符前缀。
func EncryptPassword(password, salt string) (string, error) {
	key := []byte(salt)
	if len(key) != 16 {
		return "", &AuthError{Message: "登录页返回的 pwdEncryptSalt 不是 16 字节，可能页面改版"}
	}
	prefix, err := randomString(64)
	if err != nil {
		return "", err
	}
	iv, err := randomString(16)
	if err != nil {
		return "", err
	}
	plain := []byte(prefix + password)
	pad := 16 - len(plain)%16
	for i := 0; i < pad; i++ {
		plain = append(plain, byte(pad))
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return "", err
	}
	out := make([]byte, len(plain))
	cipher.NewCBCEncrypter(block, []byte(iv)).CryptBlocks(out, plain)
	return base64.StdEncoding.EncodeToString(out), nil
}

func randomString(length int) (string, error) {
	buf := make([]byte, length)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	out := make([]byte, length)
	for i, b := range buf {
		out[i] = randomChars[int(b)%len(randomChars)]
	}
	return string(out), nil
}

// ---------- HTTP 辅助 ----------

func (c *Client) defaultHeaders(req *http.Request, referer string) {
	req.Header.Set("User-Agent", c.UA)
	req.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
}

// fetchRaw 发一个请求并读取正文（本客户端的 CheckRedirect 保证不会自动跟随）。
func (c *Client) fetchRaw(ctx context.Context, method, rawURL string, form url.Values, referer string) (*http.Response, []byte, error) {
	var bodyReader io.Reader
	if form != nil {
		bodyReader = bytes.NewReader([]byte(form.Encode()))
	}
	req, err := http.NewRequestWithContext(ctx, method, rawURL, bodyReader)
	if err != nil {
		return nil, nil, err
	}
	c.defaultHeaders(req, referer)
	if form != nil {
		req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	if strings.HasPrefix(rawURL, "https://ids.njust.edu.cn/") {
		req.Header.Set("Origin", "https://ids.njust.edu.cn")
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, nil, err
	}
	data, readErr := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
	resp.Body.Close()
	if readErr != nil {
		return resp, nil, readErr
	}
	return resp, data, nil
}

// followRedirects 从 startURL 开始手动跟随重定向（GET），返回最终正文与 URL。
func (c *Client) followRedirects(ctx context.Context, startURL, referer string, maxHops int) ([]byte, string, error) {
	current := startURL
	ref := referer
	for hops := 0; hops <= maxHops; hops++ {
		resp, data, err := c.fetchRaw(ctx, http.MethodGet, current, nil, ref)
		if err != nil {
			return nil, current, err
		}
		if resp.StatusCode >= 300 && resp.StatusCode < 400 {
			loc := resp.Header.Get("Location")
			if loc == "" {
				return data, current, nil
			}
			next, err := resolveURL(current, loc)
			if err != nil {
				return nil, current, err
			}
			ref = current
			current = next
			continue
		}
		return data, current, nil
	}
	return nil, current, fmt.Errorf("重定向次数过多（超过 %d 跳）", maxHops)
}

func (c *Client) getFollow(ctx context.Context, rawURL, referer string, maxHops int) ([]byte, string, error) {
	return c.followRedirects(ctx, rawURL, referer, maxHops)
}

// postNoRedirect 提交表单并返回正文、状态码与 Location。
func (c *Client) postNoRedirect(ctx context.Context, rawURL string, form url.Values, referer string) ([]byte, int, string, error) {
	resp, data, err := c.fetchRaw(ctx, http.MethodPost, rawURL, form, referer)
	if err != nil {
		return nil, 0, "", err
	}
	return data, resp.StatusCode, resp.Header.Get("Location"), nil
}

func resolveURL(baseURL, ref string) (string, error) {
	base, err := url.Parse(baseURL)
	if err != nil {
		return "", err
	}
	u, err := base.Parse(ref)
	if err != nil {
		return "", err
	}
	return u.String(), nil
}

func (c *Client) needCaptcha(ctx context.Context, studentID string) (bool, error) {
	raw := fmt.Sprintf("%s/checkNeedCaptcha.htl?username=%s&_=%d", IDSAuthBase, url.QueryEscape(studentID), time.Now().UnixMilli())
	resp, body, err := c.fetchRaw(ctx, http.MethodGet, raw, nil, IDSLoginURL)
	if err != nil {
		return false, fmt.Errorf("验证码状态查询失败：%w", err)
	}
	if resp.StatusCode != http.StatusOK {
		return false, fmt.Errorf("验证码状态查询失败（HTTP %d）", resp.StatusCode)
	}
	var parsed struct {
		IsNeed *bool `json:"isNeed"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil || parsed.IsNeed == nil {
		return false, fmt.Errorf("验证码状态查询失败：响应格式异常")
	}
	return *parsed.IsNeed, nil
}

func (c *Client) fetchCaptcha(ctx context.Context) ([]byte, error) {
	raw := fmt.Sprintf("%s/getCaptcha.htl?_=%d", IDSAuthBase, time.Now().UnixMilli())
	resp, body, err := c.fetchRaw(ctx, http.MethodGet, raw, nil, IDSLoginURL)
	if err != nil || resp.StatusCode != http.StatusOK || len(body) == 0 {
		return nil, fmt.Errorf("验证码图片加载失败，请重试")
	}
	return body, nil
}

func allCookies(jar http.CookieJar) []*http.Cookie {
	var out []*http.Cookie
	seen := map[string]bool{}
	for _, raw := range []string{
		"https://ids.njust.edu.cn/", "https://bkjw.njust.edu.cn/", "https://ehall2.njust.edu.cn/",
		"https://yjs.njust.edu.cn/", "https://ehall.njust.edu.cn/",
	} {
		u, err := url.Parse(raw)
		if err != nil {
			continue
		}
		for _, cookie := range jar.Cookies(u) {
			key := cookie.Name + "|" + cookie.Domain + "|" + cookie.Path
			if seen[key] {
				continue
			}
			seen[key] = true
			out = append(out, cookie)
		}
	}
	return out
}

// ---------- 页面解析 ----------

func isLoginPage(body []byte) bool {
	s := string(body)
	for _, marker := range []string{"pwdEncryptSalt", "authserver/login", "请先登录系统", "登录个人中心", "Verifyservlet", "verifycode.servlet"} {
		if strings.Contains(s, marker) {
			return true
		}
	}
	return false
}

func isSingleSessionPage(body []byte) bool {
	s := string(body)
	return strings.Contains(s, "单处登录提示") || strings.Contains(s, "_eventId=continue")
}

func extractLoginForm(page []byte) (execution, salt string, err error) {
	doc, parseErr := html.Parse(bytes.NewReader(page))
	if parseErr != nil {
		return "", "", fmt.Errorf("登录页解析失败：%w", parseErr)
	}
	var walk func(*html.Node)
	walk = func(n *html.Node) {
		if n.Type == html.ElementNode && n.Data == "input" {
			name := attr(n, "name")
			id := attr(n, "id")
			value := attr(n, "value")
			if name == "execution" && execution == "" {
				execution = value
			}
			if id == "pwdEncryptSalt" && salt == "" {
				salt = value
			}
		}
		for c := n.FirstChild; c != nil; c = c.NextSibling {
			walk(c)
		}
	}
	walk(doc)
	if execution == "" || salt == "" {
		return "", "", &AuthError{Message: "统一身份认证登录页解析失败（缺少 execution 或 pwdEncryptSalt），可能已登录或页面改版"}
	}
	return execution, salt, nil
}

var tipDescRe = regexp.MustCompile(`(?s)class="[^"]*tip-desc1[^"]*"[^>]*>(.*?)<`)

func extractSingleSessionTip(page []byte) string {
	if m := tipDescRe.FindSubmatch(page); m != nil {
		return stripTags(string(m[1]))
	}
	return ""
}

func parseContinueForm(page []byte, baseURL string) (string, map[string]string, error) {
	doc, err := html.Parse(bytes.NewReader(page))
	if err != nil {
		return "", nil, err
	}
	var action string
	fields := map[string]string{}
	var walk func(*html.Node)
	walk = func(n *html.Node) {
		if action == "" && n.Type == html.ElementNode && n.Data == "form" {
			// 优先带 _eventId=continue 的表单。
			if strings.Contains(renderNode(n), "_eventId") {
				action = attr(n, "action")
				for c := n.FirstChild; c != nil; c = c.NextSibling {
					collectInputs(c, fields)
				}
				return
			}
		}
		for c := n.FirstChild; c != nil; c = c.NextSibling {
			walk(c)
		}
	}
	walk(doc)
	if action == "" {
		return "", nil, &AuthError{Message: "单处登录页面解析失败"}
	}
	base, err := url.Parse(baseURL)
	if err != nil {
		return "", nil, err
	}
	ref, err := base.Parse(action)
	if err != nil {
		return "", nil, err
	}
	return ref.String(), fields, nil
}

func collectInputs(n *html.Node, fields map[string]string) {
	if n.Type == html.ElementNode && n.Data == "input" {
		name := attr(n, "name")
		if name == "" {
			return
		}
		inputType := strings.ToLower(attr(n, "type"))
		switch inputType {
		case "submit", "button", "image", "file":
			// 不提交按钮类字段。
		case "checkbox", "radio":
			if hasAttr(n, "checked") {
				fields[name] = attr(n, "value")
			}
		default:
			fields[name] = attr(n, "value")
		}
	}
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		collectInputs(c, fields)
	}
}

func renderNode(n *html.Node) string {
	var b strings.Builder
	var walk func(*html.Node)
	walk = func(x *html.Node) {
		if x.Type == html.TextNode {
			b.WriteString(x.Data)
		}
		for c := x.FirstChild; c != nil; c = c.NextSibling {
			walk(c)
		}
	}
	walk(n)
	return b.String()
}

var formErrorRe = regexp.MustCompile(`(?s)id="formErrorTip"[^>]*>(.*?)</span>`)

func extractFormError(page []byte) string {
	if m := formErrorRe.FindSubmatch(page); m != nil {
		return strings.TrimSpace(stripTags(string(m[1])))
	}
	return ""
}

func attr(n *html.Node, key string) string {
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return a.Val
		}
	}
	return ""
}

func hasAttr(n *html.Node, key string) bool {
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return true
		}
	}
	return false
}

var tagRe = regexp.MustCompile(`<[^>]*>`)

func stripTags(s string) string {
	return strings.TrimSpace(tagRe.ReplaceAllString(strings.ReplaceAll(s, "&nbsp;", " "), ""))
}
