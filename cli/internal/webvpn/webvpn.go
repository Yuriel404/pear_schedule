// Package webvpn 是南理工 WebVPN（网瑞达/Sangfor 那套）通道的 Go 实现。
//
// 它做四件事：
//
//  1. 把校内地址包装成 WebVPN 代理地址，或从包装地址还原本地逻辑地址
//     （AES-128-CFB 编码主机名，见 EncodeHost / Wrap / Unwrap）；
//  2. 用统一身份认证已有的 CASTGC 静默换出网关门票（EnsureTicket）；
//  3. 按「逐跳处理」规则请求包装地址：门票失效重换一次、被踢到 CAS 时
//     解包直连换票再包装、普通相对跳转按逻辑地址解析后再包装（Get）；
//  4. 按官方课程大纲链路取回完整大纲 HTML（FetchOfficialOutline）。
//
// 对应 Flutter 端 lib/services/webvpn_service.dart、webvpn_channel.dart、
// webvpn_session.dart，以及 njust_jwc_service.dart 里的
// _bootstrapWebVpnCourseOutline / _openWebVpnSsoWithCasTicket /
// _loadWebVpnCourseOutline / _followWebVpnRedirects。
// 权威说明见 docs/网络通道.md 与 docs/课程大纲数据源.md。
package webvpn

import (
	"bytes"
	"context"
	"crypto/aes"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"
	"golang.org/x/net/publicsuffix"
)

const (
	// HomeHost 是 WebVPN 网关域名。
	HomeHost = "webvpn.njust.edu.cn"
	// IDSHost 是统一身份认证域名。CAS 的 CASTGC 落在该域，任何模式下都直连，
	// 包装后请求会发往网关域，客户端不会带上这张票。
	IDSHost = "ids.njust.edu.cn"

	// TicketCookieName 是 WebVPN 门票 Cookie 名（服务端按域名拼了后缀，别手抄错）。
	TicketCookieName = "wengine_vpn_ticketwebvpn_njust_edu_cn"

	// UndergraduateSSOURL 是本科教务的 CAS service 地址。
	UndergraduateSSOURL = "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp"
	// OfficialCourseCatalogURL 是「课程总库」入口页。
	OfficialCourseCatalogURL = "https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz"
	// OfficialCourseOutlineWebVPNBase 是课程总库完整大纲接口的包装地址
	// （202.119.81.112:8080 → /http-8080/<hex>，不能误写成 /https/）。
	OfficialCourseOutlineWebVPNBase = "https://webvpn.njust.edu.cn/http-8080/" +
		"77726476706e69737468656265737421" +
		"a2a713d27661311e2659c7fdc907/kcxxAction.do"

	// DefaultUA 是默认 User-Agent。
	DefaultUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
		"(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"

	// cryptoSecret 是 Sangfor 老口令：AES-128-CFB 的 key 与 IV 都是它。
	cryptoSecret = "wrdvpnisthebest!"
	// keyHex 是口令本身的十六进制，拼在编码段最前面告诉服务端用的哪把钥匙。
	keyHex = "77726476706e69737468656265737421"

	loginPath = "/login?cas_login=true"

	maxLoginHops = 6
	maxGetHops   = 15
	maxBodyBytes = 16 << 20
)

// 错误分类：调用方据此把失败归到具体步骤。
var (
	// ErrNotWrapped 表示输入不是本网关的包装地址。
	ErrNotWrapped = errors.New("不是 WebVPN 包装地址")
	// ErrTicket 表示换票链路没走通（本地没有可用的 CASTGC，或票据被网关拒绝）。
	ErrTicket = errors.New("WebVPN 换票失败")
	// ErrCAS 表示统一身份认证会话失效，或 CAS 中转拿不到票据。
	ErrCAS = errors.New("统一身份认证会话已失效")
	// ErrSSO 表示本科教务 SSO 没拿到登录态（票据无效或教务侧拒收）。
	ErrSSO = errors.New("本科教务 SSO 失败")
	// ErrCatalog 表示课程总库入口打不开或登录失败。
	ErrCatalog = errors.New("课程总库入口失败")
	// ErrPageStructure 表示页面结构变化（找不到 iframe 入口、返回的不是大纲页等）。
	ErrPageStructure = errors.New("官方大纲页面结构变化")
)

var (
	// wrappedPathRE 匹配包装路径：/https/<hex>/... 与 /http-8080/<hex>/...
	wrappedPathRE = regexp.MustCompile(`^/(https?)(?:-(\d+))?/([0-9a-fA-F]+)(/.*)?$`)
	// schoolIPv4RE 是 202.119.0.0/16 校内地址段。
	schoolIPv4RE = regexp.MustCompile(`^202\.119\.\d{1,3}\.\d{1,3}$`)
	// outlineIDRE 是课程总库大纲标识允许的字符集。
	outlineIDRE = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)
)

// EncodeHost 返回主机名对应的路径编码段（含口令前缀）：hex(口令)+hex(密文)。
//
// AES-128-CFB128，key 与 IV 均为口令；CFB 的反馈寄存器首段用 IV，之后每段用
// 上一段密文（等价于 Java 的 AES/CFB/NoPadding）。失败（空主机名等）返回空串。
func EncodeHost(host string) string {
	host = strings.TrimSpace(host)
	if host == "" {
		return ""
	}
	secret := []byte(cryptoSecret)
	cipherText, err := cfbTransform([]byte(host), secret, secret, true)
	if err != nil {
		return ""
	}
	return keyHex + hex.EncodeToString(cipherText)
}

// Wrap 把逻辑地址包装成 WebVPN 代理地址。
//
// 形如 https://webvpn.njust.edu.cn/<scheme[-port]>/<hex>/<path>?<query>。
// 非默认端口写作 /http-8080/；默认端口只写 /https/。输入可以省略协议
// （按 https 处理）。不做「是否校内」判断：调用方决定要不要包装。
func Wrap(rawURL string) (string, error) {
	target, err := normalize(rawURL)
	if err != nil {
		return "", err
	}
	scheme := strings.ToLower(target.Scheme)
	defaultPort := "80"
	if scheme == "https" {
		defaultPort = "443"
	}
	protocolSegment := scheme
	if port := target.Port(); port != "" && port != defaultPort {
		protocolSegment = scheme + "-" + port
	}
	encoded := EncodeHost(strings.ToLower(target.Hostname()))
	if encoded == "" {
		return "", fmt.Errorf("主机名无法编码：%s", target.Hostname())
	}
	path := target.EscapedPath()
	if path == "" {
		path = "/"
	}
	wrapped := "https://" + HomeHost + "/" + protocolSegment + "/" + encoded + path
	if target.RawQuery != "" {
		wrapped += "?" + target.RawQuery
	}
	return wrapped, nil
}

// Unwrap 把包装地址还原成直连的逻辑地址；不是本网关的包装地址时返回
// ErrNotWrapped。只用于诊断与「CAS 那一跳改直连」：路径前缀里记录了协议与
// 端口，主机名用同一套 AES-128-CFB 解回来。
func Unwrap(wrapped string) (string, error) {
	text := strings.TrimSpace(wrapped)
	if text == "" {
		return "", fmt.Errorf("%w：地址为空", ErrNotWrapped)
	}
	target, err := url.Parse(text)
	if err != nil {
		return "", fmt.Errorf("%w：地址无法解析：%v", ErrNotWrapped, err)
	}
	if !strings.EqualFold(target.Hostname(), HomeHost) {
		return "", fmt.Errorf("%w：主机不是 %s", ErrNotWrapped, HomeHost)
	}
	path := target.EscapedPath()
	match := wrappedPathRE.FindStringSubmatch(path)
	if match == nil {
		return "", fmt.Errorf("%w：路径格式不符：%s", ErrNotWrapped, path)
	}
	host, err := decryptHost(match[3])
	if err != nil {
		return "", err
	}
	logical := match[1] + "://" + host
	if match[2] != "" {
		logical += ":" + match[2]
	}
	rest := match[4]
	if rest == "" {
		rest = "/"
	}
	logical += rest
	if target.RawQuery != "" {
		logical += "?" + target.RawQuery
	}
	return logical, nil
}

// IsSchoolHost 判断主机是否属于学校域：njust.edu.cn 及子域、202.119.0.0/16。
//
// 仓库自己的 CDN（course-cdn.njust.store）不在其中，不会被误包装。
func IsSchoolHost(host string) bool {
	normalized := strings.ToLower(strings.TrimSpace(host))
	if normalized == "" {
		return false
	}
	if normalized == "njust.edu.cn" || strings.HasSuffix(normalized, ".njust.edu.cn") {
		return true
	}
	return schoolIPv4RE.MatchString(normalized)
}

// isSchoolTargetURL 判断逻辑地址是否要包装（网关自身与统一身份认证除外）。
func isSchoolTargetURL(u *url.URL) bool {
	host := strings.ToLower(u.Hostname())
	if host == "" || host == strings.ToLower(HomeHost) || host == strings.ToLower(IDSHost) {
		return false
	}
	return IsSchoolHost(host)
}

// OfficialCourseOutlineURL 拼出某门课官方大纲正文的包装地址。
func OfficialCourseOutlineURL(jx02id string) string {
	return OfficialCourseOutlineWebVPNBase +
		"?method=kcdgView" +
		"&jx02id=" + url.QueryEscape(strings.TrimSpace(jx02id)) +
		"&isentering$00"
}

// Client 是 WebVPN 通道客户端。
//
// HTTP 自带 CookieJar，里面需要已有统一身份认证的 CASTGC（与教务客户端共用
// 同一个 Jar 即可）。HomeBase / IDSBase 允许测试注入。
type Client struct {
	HTTP     *http.Client
	UA       string
	HomeBase string
	IDSBase  string
}

// New 用给定 CookieJar 创建客户端；jar 为空时新建一个。
func New(jar http.CookieJar) *Client {
	if jar == nil {
		jar, _ = cookiejar.New(&cookiejar.Options{PublicSuffixList: publicsuffix.List})
	}
	return &Client{
		HTTP: &http.Client{
			Timeout: 60 * time.Second,
			Jar:     jar,
		},
		UA:       DefaultUA,
		HomeBase: "https://" + HomeHost,
		IDSBase:  "https://" + IDSHost + "/authserver",
	}
}

func (c *Client) homeBase() string {
	base := strings.TrimRight(strings.TrimSpace(c.HomeBase), "/")
	if base == "" {
		return "https://" + HomeHost
	}
	return base
}

func (c *Client) idsBase() string {
	base := strings.TrimRight(strings.TrimSpace(c.IDSBase), "/")
	if base == "" {
		return "https://" + IDSHost + "/authserver"
	}
	return base
}

func (c *Client) userAgent() string {
	if ua := strings.TrimSpace(c.UA); ua != "" {
		return ua
	}
	return DefaultUA
}

func (c *Client) httpClient() *http.Client {
	if c.HTTP != nil {
		return c.HTTP
	}
	client := New(nil)
	c.HTTP = client.HTTP
	return c.HTTP
}

// noFollowClient 返回不跟随跳转的客户端副本：逐跳语义必须由本包处理
// （门票失效、CAS 中转、相对路径透传都要在客户端判定）。
func (c *Client) noFollowClient() *http.Client {
	source := c.httpClient()
	clone := *source
	clone.CheckRedirect = func(*http.Request, []*http.Request) error {
		return http.ErrUseLastResponse
	}
	return &clone
}

// fetchOnce 发一次不跟随跳转的 GET，返回响应与响应体。
func (c *Client) fetchOnce(ctx context.Context, rawURL, referer string) (*http.Response, []byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, nil, err
	}
	req.Header.Set("User-Agent", c.userAgent())
	req.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	if trimmed := strings.TrimSpace(referer); trimmed != "" {
		req.Header.Set("Referer", trimmed)
	}
	resp, err := c.noFollowClient().Do(req)
	if err != nil {
		return nil, nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxBodyBytes))
	if err != nil {
		return resp, nil, fmt.Errorf("读取响应失败：%v", err)
	}
	return resp, body, nil
}

// EnsureTicket 确保会话已经拿到可用的 WebVPN 门票。
//
// 链路（实测）：GET webvpn/login?cas_login=true → ids/authserver/login（需把
// http 升级为 https）→ webvpn/login?cas_login=true&ticket=ST-... → /。
// 只允许在 WebVPN 与 IDS 两个域之间跳转；停在网关 200 才算成功。
//
// ⚠️ 不能只看门票 Cookie：网关在第一次匿名请求时就会下发一张
// wengine_vpn_ticket…，带着它访问校内地址只会被弹回门户页。
func (c *Client) EnsureTicket(ctx context.Context) error {
	current, err := url.Parse(c.homeBase() + loginPath)
	if err != nil {
		return fmt.Errorf("%w：登录地址无法解析：%v", ErrTicket, err)
	}
	referer := c.homeBase() + "/"
	for hop := 0; hop < maxLoginHops; hop++ {
		resp, _, err := c.fetchOnce(ctx, current.String(), referer)
		if err != nil {
			return fmt.Errorf("%w：请求 WebVPN 门户失败：%v", ErrTicket, err)
		}
		location := strings.TrimSpace(resp.Header.Get("Location"))
		isRedirect := resp.StatusCode >= 300 && resp.StatusCode < 400
		if !isRedirect || location == "" {
			if resp.StatusCode == http.StatusOK && strings.EqualFold(current.Hostname(), HomeHost) {
				return nil
			}
			return fmt.Errorf(
				"%w：登录跳转停在 %s（HTTP %d），请在 CLI 重新登录教务",
				ErrTicket, current.Hostname(), resp.StatusCode,
			)
		}
		next, err := resolveLoginRedirect(current, location)
		if err != nil {
			return fmt.Errorf("%w：%v", ErrTicket, err)
		}
		referer = current.String()
		current = next
	}
	return fmt.Errorf("%w：登录跳转次数过多", ErrTicket)
}

// resolveLoginRedirect 处理换票过程中的一跳：只允许在 WebVPN 与 IDS 之间跳转，
// 并把 IDS 的 HTTP 地址升级为 HTTPS（CAS 的登录 Cookie 只在 HTTPS 下发送）。
func resolveLoginRedirect(current *url.URL, location string) (*url.URL, error) {
	next, err := current.Parse(strings.TrimSpace(location))
	if err != nil {
		return nil, fmt.Errorf("登录跳转地址无法解析：%v", err)
	}
	switch strings.ToLower(next.Hostname()) {
	case strings.ToLower(IDSHost):
		next.Scheme = "https"
		next.Host = IDSHost
		return next, nil
	case strings.ToLower(HomeHost):
		return next, nil
	default:
		return nil, fmt.Errorf("登录跳转到了未知地址：%s", next.Hostname())
	}
}

// dropTicketCookies 丢弃网关门票 Cookie，供「门票失效后重换一次」使用。
func (c *Client) dropTicketCookies() {
	jar := c.httpClient().Jar
	if jar == nil {
		return
	}
	base, err := url.Parse(c.homeBase() + "/")
	if err != nil {
		return
	}
	for _, cookie := range jar.Cookies(base) {
		if cookie.Name != TicketCookieName && !strings.HasPrefix(cookie.Name, "wengine_vpn_ticket") {
			continue
		}
		jar.SetCookies(base, []*http.Cookie{{
			Name:    cookie.Name,
			Value:   "",
			Path:    "/",
			Expires: time.Unix(0, 0),
			MaxAge:  -1,
		}})
	}
}

// Get 请求一个逻辑地址（或已经是包装形态的地址），返回响应体与最终实际请求的
// 包装地址。
//
// 内部先包装、再手动逐跳（≤15 跳），与 Flutter 端 njust_session_* 的语义一致：
//
//   - 门票失效：网关把请求送到自己的门户 /login。丢弃门票、重新换票，重放原
//     请求一次（只重放一次，避免网关持续要求登录时死循环）。
//   - 业务系统未登录被踢到 CAS：网关给的是包装过的 ids 地址。解包后直连 ids，
//     不跟随跳转取 Location 里的 ticket，再包装回去继续请求。中转只做一次。
//   - 普通跳转：按逻辑地址解析下一跳（网关把业务系统相对路径原样透传的情况），
//     需要包装时再包装；Referer 同步改写成包装地址。
func (c *Client) Get(ctx context.Context, rawURL, referer string) ([]byte, string, error) {
	logical, wire, err := c.initialTargets(rawURL)
	if err != nil {
		return nil, "", err
	}
	currentReferer := strings.TrimSpace(referer)
	ticketRetried := false
	casRelayed := false

	for hop := 0; hop < maxGetHops; hop++ {
		response, body, err := c.fetchOnce(ctx, wire.String(), c.wireReferer(currentReferer))
		if err != nil {
			return nil, "", fmt.Errorf("请求 %s 失败：%v", displayURL(logical), err)
		}
		status := response.StatusCode
		if status < 300 || status >= 400 {
			if status >= 400 {
				return nil, "", fmt.Errorf("请求 %s 失败：HTTP %d", displayURL(logical), status)
			}
			return body, wire.String(), nil
		}
		location := strings.TrimSpace(response.Header.Get("Location"))
		if location == "" {
			return nil, "", fmt.Errorf("请求 %s 失败：HTTP %d 但没有 Location", displayURL(logical), status)
		}
		previousWire := wire.String()
		nextWire, err := wire.Parse(location)
		if err != nil {
			return nil, "", fmt.Errorf("跳转地址无法解析：%v", err)
		}
		nextHost := strings.ToLower(nextWire.Hostname())

		switch {
		case nextHost == strings.ToLower(HomeHost) && isTicketLoginLocation(nextWire):
			// 情况一：门票失效。重换一次并重放原请求。
			if ticketRetried {
				return nil, "", fmt.Errorf("WebVPN 门票已失效：重新换票后仍被要求登录")
			}
			ticketRetried = true
			casRelayed = false
			c.dropTicketCookies()
			if err := c.EnsureTicket(ctx); err != nil {
				return nil, "", err
			}
			logical, wire, err = c.initialTargets(rawURL)
			if err != nil {
				return nil, "", err
			}
			currentReferer = strings.TrimSpace(referer)

		case nextHost == strings.ToLower(HomeHost) && isWrappedPath(nextWire.EscapedPath()):
			// 网关返回的仍是包装地址：可能是 CAS 中转，也可能是业务跳转。
			target, unwrapErr := Unwrap(nextWire.String())
			if unwrapErr != nil {
				return nil, "", fmt.Errorf("WebVPN 包装地址无法还原：%v", unwrapErr)
			}
			targetURL, parseErr := url.Parse(target)
			if parseErr != nil {
				return nil, "", fmt.Errorf("WebVPN 包装地址无法解析：%v", parseErr)
			}
			if strings.EqualFold(targetURL.Hostname(), IDSHost) {
				// 情况二：被踢到统一身份认证，解包直连换票再包装。
				targetURL, err = c.relayCAS(ctx, targetURL, casRelayed)
				if err != nil {
					return nil, "", err
				}
				casRelayed = true
				logical = targetURL
				wire, err = c.wireURL(logical)
				if err != nil {
					return nil, "", err
				}
				currentReferer = c.homeBase() + "/"
				continue
			}
			logical = targetURL
			wire = nextWire
			currentReferer = previousWire

		case nextHost == strings.ToLower(IDSHost):
			// 网关直接把请求送到直连的统一身份认证。
			targetURL, relayErr := c.relayCAS(ctx, nextWire, casRelayed)
			if relayErr != nil {
				return nil, "", relayErr
			}
			casRelayed = true
			logical = targetURL
			wire, relayErr = c.wireURL(logical)
			if relayErr != nil {
				return nil, "", relayErr
			}
			currentReferer = c.homeBase() + "/"

		case nextHost == strings.ToLower(HomeHost):
			// 情况三之一：网关把业务系统的相对路径原样透传（未补 /http... 前缀）。
			nextLogical, resolveErr := resolvePassthrough(nextWire, location, logical)
			if resolveErr != nil {
				return nil, "", resolveErr
			}
			if strings.EqualFold(nextLogical.Hostname(), IDSHost) {
				targetURL, relayErr := c.relayCAS(ctx, nextLogical, casRelayed)
				if relayErr != nil {
					return nil, "", relayErr
				}
				casRelayed = true
				logical = targetURL
				wire, relayErr = c.wireURL(logical)
				if relayErr != nil {
					return nil, "", relayErr
				}
				currentReferer = c.homeBase() + "/"
				continue
			}
			next, wireErr := c.wireURL(nextLogical)
			if wireErr != nil {
				return nil, "", wireErr
			}
			logical = nextLogical
			wire = next
			currentReferer = previousWire

		default:
			// 情况三之二：普通绝对跳转。校内地址包装，校外地址拒绝。
			if !IsSchoolHost(nextHost) {
				return nil, "", fmt.Errorf("WebVPN 跳转到了未知地址：%s", nextWire.Hostname())
			}
			next, wireErr := c.wireURL(nextWire)
			if wireErr != nil {
				return nil, "", wireErr
			}
			logical = nextWire
			wire = next
			currentReferer = previousWire
		}
	}
	return nil, "", fmt.Errorf("WebVPN 跳转次数过多（超过 %d 跳）", maxGetHops)
}

// initialTargets 把输入解析成「逻辑地址 + 实际发送地址」。
//
// 输入可能已经是包装地址（镜像 source 的快路径就是这种），此时直接按原样请求；
// 否则按校内地址规则包装。
func (c *Client) initialTargets(rawURL string) (*url.URL, *url.URL, error) {
	trimmed := strings.TrimSpace(rawURL)
	if trimmed == "" {
		return nil, nil, fmt.Errorf("缺少要请求的地址")
	}
	target, err := url.Parse(trimmed)
	if err != nil {
		return nil, nil, fmt.Errorf("地址无法解析：%v", err)
	}
	if target.Host == "" || (target.Scheme != "http" && target.Scheme != "https") {
		return nil, nil, fmt.Errorf("地址必须带 http/https 与主机名：%s", trimmed)
	}
	if strings.EqualFold(target.Hostname(), HomeHost) && isWrappedPath(target.EscapedPath()) {
		logicalText, unwrapErr := Unwrap(target.String())
		if unwrapErr != nil {
			return nil, nil, unwrapErr
		}
		logical, parseErr := url.Parse(logicalText)
		if parseErr != nil {
			return nil, nil, fmt.Errorf("包装地址还原后无法解析：%v", parseErr)
		}
		return logical, target, nil
	}
	wire, err := c.wireURL(target)
	if err != nil {
		return nil, nil, err
	}
	return target, wire, nil
}

// wireURL 返回逻辑地址对应的实际发送地址：校内地址包装，其余原样。
func (c *Client) wireURL(logical *url.URL) (*url.URL, error) {
	if !isSchoolTargetURL(logical) {
		return logical, nil
	}
	wrapped, err := Wrap(logical.String())
	if err != nil {
		return nil, fmt.Errorf("校内地址无法包装成 WebVPN 地址：%v", err)
	}
	wire, err := url.Parse(wrapped)
	if err != nil {
		return nil, fmt.Errorf("包装地址无法解析：%v", err)
	}
	return wire, nil
}

// wireReferer 把 Referer 换成包装地址。只改请求地址、不改 Referer 时，
// 表现为「页面能开，但表单提交被拒」。
func (c *Client) wireReferer(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ""
	}
	target, err := url.Parse(trimmed)
	if err != nil || target.Host == "" {
		return trimmed
	}
	wire, err := c.wireURL(target)
	if err != nil {
		return trimmed
	}
	return wire.String()
}

// relayCAS 解包后的直连 CAS 中转：直连统一身份认证，不跟随跳转，取 Location
// 里的一次性 service ticket。只中转一次，第二次说明业务系统仍不认票据。
func (c *Client) relayCAS(ctx context.Context, idsURL *url.URL, alreadyRelayed bool) (*url.URL, error) {
	if alreadyRelayed {
		return nil, fmt.Errorf("%w：业务系统仍不认票据", ErrCAS)
	}
	if !strings.EqualFold(idsURL.Hostname(), IDSHost) {
		return nil, fmt.Errorf("%w：CAS 中转目标不是统一身份认证地址", ErrCAS)
	}
	direct := &url.URL{
		Scheme:   "https",
		Host:     IDSHost,
		Path:     idsURL.Path,
		RawQuery: idsURL.RawQuery,
	}
	response, body, err := c.fetchOnce(ctx, direct.String(), "")
	if err != nil {
		return nil, fmt.Errorf("%w：直连统一身份认证失败：%v", ErrCAS, err)
	}
	if isLoginPage(body) {
		return nil, fmt.Errorf("%w：统一身份认证要求重新登录", ErrCAS)
	}
	status := response.StatusCode
	if status < 300 || status >= 400 {
		return nil, fmt.Errorf("%w：统一身份认证没有返回票据跳转（HTTP %d）", ErrCAS, status)
	}
	location := strings.TrimSpace(response.Header.Get("Location"))
	if location == "" {
		return nil, fmt.Errorf("%w：统一身份认证没有返回票据跳转", ErrCAS)
	}
	next, err := direct.Parse(location)
	if err != nil {
		return nil, fmt.Errorf("%w：票据跳转地址无法解析：%v", ErrCAS, err)
	}
	if strings.EqualFold(next.Hostname(), IDSHost) {
		return nil, fmt.Errorf("%w：统一身份认证仍停在登录页", ErrCAS)
	}
	if next.Query().Get("ticket") == "" {
		return nil, fmt.Errorf("%w：票据跳转缺少 ticket", ErrCAS)
	}
	return next, nil
}

// FetchOfficialOutline 按官方课程大纲链路取回完整大纲 HTML。
//
// 链路（全部经 WebVPN，见 docs/课程大纲数据源.md）：
//
//	a. EnsureTicket 换出网关门票；
//	b. 直连 CAS 申请本科教务 service ticket（不跟随跳转，Location 必须落在
//	   bkjw.njust.edu.cn 且带 ticket）；
//	c. 包装带 ticket 的教务地址并访问，正文须含 Top1_divLoginName；
//	d. 包装课程总库入口，正文须含「课程总库」，取出 iframe#llsykb_find 的 src；
//	e. 访问该 Logon.do 地址（正文须含「课程总库列表」），从路径里截出 basePath；
//	f. 用 basePath/kcxxAction.do?method=kcdgView&jx02id=... 取大纲正文。
func (c *Client) FetchOfficialOutline(ctx context.Context, jx02id string) ([]byte, error) {
	id := strings.TrimSpace(jx02id)
	if id == "" || !outlineIDRE.MatchString(id) {
		return nil, fmt.Errorf("课程大纲标识无效：%q", jx02id)
	}

	// a. 换网关门票。
	if err := c.EnsureTicket(ctx); err != nil {
		return nil, err
	}

	// b. 直连 CAS 申请本科教务 service ticket。
	ssoURL, err := c.undergraduateServiceTicket(ctx)
	if err != nil {
		return nil, err
	}

	// c. 包装带 ticket 的教务地址，确认已拿到教务登录态。
	ssoBody, ssoWire, err := c.Get(ctx, ssoURL.String(), c.homeBase()+"/")
	if err != nil {
		return nil, fmt.Errorf("%w：访问带票据的本科教务地址失败：%v", ErrSSO, err)
	}
	if !bytes.Contains(ssoBody, []byte("Top1_divLoginName")) {
		return nil, fmt.Errorf("%w：本科教务页面没有登录态标记（票据可能已失效）", ErrSSO)
	}

	// d. 课程总库入口。
	catalog, parseErr := url.Parse(OfficialCourseCatalogURL)
	if parseErr != nil {
		return nil, fmt.Errorf("%w：课程总库地址无法解析：%v", ErrCatalog, parseErr)
	}
	catalogBody, catalogWire, err := c.Get(ctx, catalog.String(), ssoWire)
	if err != nil {
		return nil, fmt.Errorf("%w：课程总库入口请求失败：%v", ErrCatalog, err)
	}
	if !bytes.Contains(catalogBody, []byte("课程总库")) {
		return nil, fmt.Errorf("%w：课程总库入口返回内容不对（可能落到了登录页）", ErrCatalog)
	}
	document, parseErr := html.Parse(bytes.NewReader(catalogBody))
	if parseErr != nil {
		return nil, fmt.Errorf("%w：课程总库页面解析失败：%v", ErrPageStructure, parseErr)
	}
	iframe := findElementByID(document, "llsykb_find")
	iframeSrc := strings.TrimSpace(elementAttr(iframe, "src"))
	if iframe == nil || iframeSrc == "" {
		return nil, fmt.Errorf("%w：课程总库页面找不到 #llsykb_find 入口", ErrPageStructure)
	}

	// e. 访问 iframe 给出的短期 Logon.do 地址。
	logonLogical, logonWire, err := c.resolveIframeTarget(catalog, iframeSrc)
	if err != nil {
		return nil, err
	}
	logonBody, _, err := c.Get(ctx, logonLogical.String(), catalogWire)
	if err != nil {
		return nil, fmt.Errorf("%w：课程总库登录页请求失败：%v", ErrCatalog, err)
	}
	if !bytes.Contains(logonBody, []byte("课程总库列表")) {
		return nil, fmt.Errorf("%w：课程总库登录失败（没有课程总库列表）", ErrCatalog)
	}
	basePath, err := logonBasePath(logonWire)
	if err != nil {
		return nil, err
	}

	// f. 用 basePath 拼出大纲正文地址。$00 是页面脚本里的占位参数，原样保留。
	outlineURL := c.homeBase() + basePath + "/kcxxAction.do" +
		"?method=kcdgView" +
		"&jx02id=" + url.QueryEscape(id) +
		"&isentering$00"
	referer := c.homeBase() + basePath + "//Logon.do"
	body, _, err := c.Get(ctx, outlineURL, referer)
	if err != nil {
		return nil, fmt.Errorf("%w：大纲正文请求失败：%v", ErrPageStructure, err)
	}
	if !bytes.Contains(body, []byte("课程大纲查看")) ||
		!bytes.Contains(body, []byte(`name="kcbh"`)) ||
		!bytes.Contains(body, []byte(`name="kcmc"`)) {
		return nil, fmt.Errorf("%w：返回内容不是大纲页（可能落到了登录页）", ErrPageStructure)
	}
	return body, nil
}

// undergraduateServiceTicket 直连 CAS 申请本科教务的一次性 service ticket。
//
// WebVPN 的「代理版 CAS」与直连 CAS 使用不同 Cookie 作用域；依赖门户自动 SSO
// 会在代理版登录页打转。稳定做法是先向直连 CAS 申请 bkjw 的 service ticket，
// 再把带 ticket 的教务地址转成 WebVPN 地址，让网关自己消费票据。
func (c *Client) undergraduateServiceTicket(ctx context.Context) (*url.URL, error) {
	casURL := c.idsBase() + "/login?service=" + url.QueryEscape(UndergraduateSSOURL)
	base, err := url.Parse(casURL)
	if err != nil {
		return nil, fmt.Errorf("%w：统一身份认证登录地址无法解析：%v", ErrCAS, err)
	}
	response, body, err := c.fetchOnce(ctx, casURL, "")
	if err != nil {
		return nil, fmt.Errorf("%w：直连统一身份认证失败：%v", ErrCAS, err)
	}
	if isLoginPage(body) {
		return nil, fmt.Errorf("%w：统一身份认证返回登录页，请先在 CLI 重新登录教务", ErrCAS)
	}
	status := response.StatusCode
	if status < 300 || status >= 400 {
		return nil, fmt.Errorf("%w：统一身份认证没有返回票据跳转（HTTP %d）", ErrCAS, status)
	}
	location := strings.TrimSpace(response.Header.Get("Location"))
	if location == "" {
		return nil, fmt.Errorf("%w：统一身份认证没有返回票据跳转", ErrCAS)
	}
	target, err := base.Parse(location)
	if err != nil {
		return nil, fmt.Errorf("%w：票据跳转地址无法解析：%v", ErrCAS, err)
	}
	switch {
	case strings.EqualFold(target.Hostname(), "bkjw.njust.edu.cn"):
		if target.Query().Get("ticket") == "" {
			return nil, fmt.Errorf("%w：本科教务票据缺少 ticket 参数", ErrSSO)
		}
		return target, nil
	case strings.EqualFold(target.Hostname(), IDSHost):
		return nil, fmt.Errorf("%w：统一身份认证要求重新登录", ErrCAS)
	default:
		return nil, fmt.Errorf("%w：票据跳转到了非本科教务地址：%s", ErrSSO, target.Hostname())
	}
}

// resolveIframeTarget 解析课程总库 iframe 的 src。
//
// src 可能是相对路径、绝对地址，或已经是包装地址。逻辑地址以课程总库页为基准
// 解析，再按需包装。
func (c *Client) resolveIframeTarget(catalog *url.URL, src string) (*url.URL, *url.URL, error) {
	parsed, err := url.Parse(strings.TrimSpace(src))
	if err != nil {
		return nil, nil, fmt.Errorf("%w：课程总库入口地址无法解析：%v", ErrPageStructure, err)
	}
	var logical *url.URL
	if strings.EqualFold(parsed.Hostname(), HomeHost) && isWrappedPath(parsed.EscapedPath()) {
		logicalText, unwrapErr := Unwrap(parsed.String())
		if unwrapErr != nil {
			return nil, nil, fmt.Errorf("%w：课程总库入口包装地址无法还原：%v", ErrPageStructure, unwrapErr)
		}
		logical, err = url.Parse(logicalText)
		if err != nil {
			return nil, nil, fmt.Errorf("%w：课程总库入口地址无法解析：%v", ErrPageStructure, err)
		}
	} else {
		logical = catalog.ResolveReference(parsed)
	}
	if !isSchoolTargetURL(logical) {
		return nil, nil, fmt.Errorf("%w：课程总库入口指向校外地址：%s", ErrPageStructure, logical.Host)
	}
	wire, err := c.wireURL(logical)
	if err != nil {
		return nil, nil, fmt.Errorf("%w：%v", ErrPageStructure, err)
	}
	return logical, wire, nil
}

// logonBasePath 从 Logon.do 的包装路径里截出课程总库的基路径。
//
// 形如 /http-8080/<hex>：它把「校园网主机 + 端口」编成 WebVPN 前缀，不含任何
// 凭据，可以安全复用。
func logonBasePath(wire *url.URL) (string, error) {
	if wire == nil {
		return "", fmt.Errorf("%w：课程总库入口为空", ErrPageStructure)
	}
	path := wire.EscapedPath()
	index := strings.Index(path, "/Logon.do")
	if index < 0 {
		return "", fmt.Errorf("%w：课程总库入口地址里没有 /Logon.do：%s", ErrPageStructure, path)
	}
	basePath := strings.TrimRight(path[:index], "/")
	if basePath == "" {
		return "", fmt.Errorf("%w：课程总库路径为空", ErrPageStructure)
	}
	if !strings.HasPrefix(basePath, "/http") {
		return "", fmt.Errorf("%w：课程总库入口不是 WebVPN 包装路径：%s", ErrPageStructure, path)
	}
	return basePath, nil
}

// normalize 把输入规整成带协议的 URL；规则与 Flutter 端 WebVpnService.normalize
// 一致：可省略协议，主机名必须带点。
func normalize(raw string) (*url.URL, error) {
	text := strings.TrimSpace(raw)
	if text == "" {
		return nil, fmt.Errorf("地址为空")
	}
	if !strings.Contains(text, "://") {
		text = "https://" + text
	}
	target, err := url.Parse(text)
	if err != nil {
		return nil, fmt.Errorf("地址无法解析：%v", err)
	}
	if target.Scheme != "http" && target.Scheme != "https" {
		return nil, fmt.Errorf("只支持 http/https 地址：%s", raw)
	}
	if target.Host == "" || !strings.Contains(target.Hostname(), ".") {
		return nil, fmt.Errorf("地址缺少合法主机名：%s", raw)
	}
	return target, nil
}

// isTicketLoginLocation 判断网关门户登录路径（门票失效）。
//
// 资源地址以 /http、/https、/http-<端口>、/https-<端口> 开头；不满足这些前缀
// 且落在网关域上的就是门户路径。常见的相对业务路径（网关原样透传
// /njlgdx/... 的情况）不在这里处理，见 Get 的普通跳转分支。
func isTicketLoginLocation(target *url.URL) bool {
	if !strings.EqualFold(target.Hostname(), HomeHost) {
		return false
	}
	path := strings.ToLower(target.Path)
	switch {
	case path == "" || path == "/":
		return true
	case path == "/login" || strings.HasPrefix(path, "/login/") || strings.HasPrefix(path, "/login?"):
		return true
	default:
		return false
	}
}

// isWrappedPath 判断路径是否是 WebVPN 包装资源路径。
func isWrappedPath(path string) bool {
	return wrappedPathRE.MatchString(path)
}

// resolvePassthrough 处理网关原样透传的相对路径：以还原后的逻辑地址为基准解析。
func resolvePassthrough(nextWire *url.URL, location string, logical *url.URL) (*url.URL, error) {
	parsed, err := url.Parse(strings.TrimSpace(location))
	if err != nil {
		return nil, fmt.Errorf("跳转地址无法解析：%v", err)
	}
	if parsed.IsAbs() {
		// 网关给出的绝对地址不一定是业务地址：取其路径，拼回当前逻辑主机。
		return &url.URL{
			Scheme:     logical.Scheme,
			Host:       logical.Host,
			Path:       parsed.Path,
			RawPath:    parsed.RawPath,
			RawQuery:   parsed.RawQuery,
			ForceQuery: parsed.ForceQuery,
		}, nil
	}
	return logical.ResolveReference(parsed), nil
}

// displayURL 返回适合写进错误信息的地址（去掉查询串，避免票据出现在报错里）。
func displayURL(target *url.URL) string {
	if target == nil {
		return ""
	}
	return target.Scheme + "://" + target.Host + target.EscapedPath()
}

// isLoginPage 判断响应体是不是统一身份认证登录页（稳定特征：密码加密盐 + CAS
// execution）。
func isLoginPage(body []byte) bool {
	return bytes.Contains(body, []byte("pwdEncryptSalt")) &&
		bytes.Contains(body, []byte("execution"))
}

// cfbTransform 是 AES-128-CFB128 的加解密实现。
//
// 与 Java 的 AES/CFB/NoPadding 等价：反馈寄存器首段用 IV，之后每段用上一段
// 密文；最后不足 16 字节的段取密钥流前 n 字节异或即可（与 Flutter 端
// WebVpnService._encryptHex / _decryptHex 的推进方式一致）。
func cfbTransform(input, key, iv []byte, encrypt bool) ([]byte, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	size := block.BlockSize()
	output := make([]byte, len(input))
	feedback := make([]byte, size)
	copy(feedback, iv)
	keystream := make([]byte, size)
	segment := make([]byte, size)
	for offset := 0; offset < len(input); {
		block.Encrypt(keystream, feedback)
		length := len(input) - offset
		if length > size {
			length = size
		}
		for index := 0; index < length; index++ {
			segment[index] = input[offset+index] ^ keystream[index]
		}
		copy(output[offset:], segment[:length])
		if encrypt {
			// 反馈寄存器 = 本段密文（segment 已按块长补零，最后一段不会再被使用）。
			copy(feedback, segment)
		} else {
			// 反馈寄存器 = 本段输入的密文（同样保留原始密文字节）。
			for index := 0; index < size; index++ {
				feedback[index] = 0
			}
			copy(feedback, input[offset:offset+length])
		}
		offset += length
	}
	return output, nil
}

// decryptHost 解出编码段里的主机名：hex(口令 || 密文) → 主机名。
func decryptHost(encoded string) (string, error) {
	raw, err := hex.DecodeString(encoded)
	if err != nil {
		return "", fmt.Errorf("编码段不是合法十六进制：%v", err)
	}
	if len(raw) <= 16 {
		return "", fmt.Errorf("编码段长度不足")
	}
	secret := []byte(cryptoSecret)
	plain, err := cfbTransform(raw[16:], secret, secret, false)
	if err != nil {
		return "", err
	}
	return string(plain), nil
}

// findElementByID 找出第一个指定 id 的元素。
func findElementByID(root *html.Node, id string) *html.Node {
	var found *html.Node
	var walk func(*html.Node)
	walk = func(node *html.Node) {
		if found != nil {
			return
		}
		if node.Type == html.ElementNode && elementAttr(node, "id") == id {
			found = node
			return
		}
		for child := node.FirstChild; child != nil; child = child.NextSibling {
			walk(child)
		}
	}
	walk(root)
	return found
}

// elementAttr 取元素属性值（属性名大小写不敏感）。
func elementAttr(node *html.Node, key string) string {
	if node == nil {
		return ""
	}
	for _, attr := range node.Attr {
		if strings.EqualFold(attr.Key, key) {
			return attr.Val
		}
	}
	return ""
}

// 保持 strconv 引用：URL 端口解析在 url 包里做，这里留一个编译期占位，
// 避免删代码时忘记 import。
var _ = strconv.Itoa
