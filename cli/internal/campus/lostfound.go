package campus

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// 失物招领（ehall 微应用 swzlxt）只读客户端。
//
// 接口契约与实测结论见 docs/失物招领接口.md：列表/详情都走移动端 api/* 命名空间，
// PC 端的 itemFind/*、modelpage/* 不在本客户端范围内。本文件只发 GET 查询，
// 不发布、不删除、不改任何远端数据。
const (
	// DefaultLostFoundBaseURL 是 ehall 失物招领微应用的接口基地址。
	DefaultLostFoundBaseURL = "https://ehall.njust.edu.cn/publicappnew/sys/swzlxt"

	// lostFoundDefaultPageSize 是列表的默认每页条数，与网页端一致。
	lostFoundDefaultPageSize = 10

	// lostFoundLoginMaxHops 是 CASTGC 换 ehall 会话时允许的最大跳转次数。
	lostFoundLoginMaxHops = 10
)

const (
	lostFoundTimeout      = 15 * time.Second
	lostFoundLoginTimeout = 30 * time.Second
)

// ErrEhallSessionExpired 表示 ehall 会话已失效（被踢回统一身份认证）。
//
// CLI 用 errors.Is 判断后提示「重新登录」，不要把它当成普通网络错误。
var ErrEhallSessionExpired = errors.New("ehall 登录状态已失效，请重新登录统一身份认证")

// LostFoundItem 是一条失物招领记录（列表与详情共用）。
//
// 字段名沿用学校接口的拼音缩写：WID 主键、BT 标题、WPMS 物品描述、FBSJ 发布时间、
// WPLX 物品类型、LXFS 联系方式、LQDD 领取地点、ZT 状态、DJRGH 登记人工号。
type LostFoundItem struct {
	ID          string
	Title       string
	Description string
	PublishTime string
	// Category 是物品类型：服务端返回 WPLX_DISPLAY（中文名，如「学生证」）时优先用它，
	// 否则退回 WPLX 代码（如 WP_XSZ）。只有代码可用于列表筛选参数 itemType。
	Category string
	// Contact 是联系方式原值；历史数据手机号可能带 `86-` 国家码前缀。
	Contact string
	// ContactType 是联系方式类型：优先 LXFSLX_DISPLAY（如「手机」），否则 LXFSLX 代码。
	ContactType string
	Place       string
	// Status 是记录状态：ON 进行中 / OFF 已关闭。
	Status string
	// OwnerID 是发布人学号（DJRGH）。
	OwnerID string
	// ImageURL 是服务端图片令牌（WPZP），不是可直接下载的 URL：
	// 需要先 POST getUploadedAttachment/{WPZP}.do 才能拿到附件地址。
	// 无图时为空。
	ImageURL string `json:"imageUrl,omitempty"`
}

// LostFoundService 是 ehall 失物招领的只读客户端。
type LostFoundService struct {
	// HTTP 可注入自定义客户端（测试或代理）；为零值时使用默认客户端。
	HTTP *http.Client
	// BaseURL 是 swzlxt 微应用基地址，末尾有无 `/` 都可以；为空时用默认地址。
	BaseURL string
	// idsBaseURL 是统一身份认证入口，仅测试注入；为空时用真实地址。
	idsBaseURL string
	// jar 是 AutoLogin 换票后保存的会话，后续业务请求要复用它。
	jar http.CookieJar
}

// NewLostFoundService 创建默认配置的失物招领客户端。
func NewLostFoundService() *LostFoundService {
	return &LostFoundService{
		HTTP:    &http.Client{Timeout: lostFoundTimeout},
		BaseURL: DefaultLostFoundBaseURL,
	}
}

// baseURL 返回去掉末尾 `/` 的基地址；空值回退到默认地址。
func (s *LostFoundService) baseURL() string {
	base := strings.TrimSpace(s.BaseURL)
	if base == "" {
		base = DefaultLostFoundBaseURL
	}
	return strings.TrimRight(base, "/")
}

// idsBase 返回统一身份认证入口地址。
func (s *LostFoundService) idsBase() string {
	base := strings.TrimSpace(s.idsBaseURL)
	if base == "" {
		base = defaultIDSBaseURL
	}
	return strings.TrimRight(base, "/")
}

// httpClient 返回注入的客户端，未注入时用默认客户端。
func (s *LostFoundService) httpClient() *http.Client {
	var base *http.Client
	if s.HTTP != nil {
		base = s.HTTP
	} else {
		base = http.DefaultClient
	}
	if s.jar == nil {
		return base
	}
	clone := *base
	clone.Jar = s.jar
	return &clone
}

// request 发送请求并读回响应体（不自动跟随跳转，便于识别被踢回 CAS 的 302）。
func (s *LostFoundService) request(request *http.Request) (*http.Response, []byte, error) {
	response, err := clientNoFollow(s.httpClient()).Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, nil, errors.New("访问失物招领系统超时，请稍后重试")
		}
		return nil, nil, fmt.Errorf("访问失物招领系统失败：%w", err)
	}
	body, err := readLimitedBody(response)
	if err != nil {
		return nil, nil, err
	}
	return response, body, nil
}

// List 查询失物招领列表。kind 为 `zl`（招领，有人捡到）或 `xw`（寻物，有人丢了）；
// category 为 `all` 或 WP_* 物品类型码；page 从 1 开始，pageSize <= 0 时用默认值 10。
//
// 只返回进行中（ZT=ON）的记录；第二个返回值是服务端给出的命中总数。
func (s *LostFoundService) List(ctx context.Context, kind, category string, page, pageSize int) ([]LostFoundItem, int, error) {
	return s.Search(ctx, kind, category, "", page, pageSize)
}

// Search 在列表接口基础上支持关键字检索（searchText 为空时等同 List）。
func (s *LostFoundService) Search(ctx context.Context, kind, category, searchText string, page, pageSize int) ([]LostFoundItem, int, error) {
	kind = strings.ToLower(strings.TrimSpace(kind))
	if kind != "zl" && kind != "xw" {
		return nil, 0, fmt.Errorf("失物招领类型必须是 zl（招领）或 xw（寻物），收到 %q", kind)
	}
	category = strings.TrimSpace(category)
	if category == "" {
		category = "all"
	}
	if page < 1 {
		page = 1
	}
	if pageSize <= 0 {
		pageSize = lostFoundDefaultPageSize
	}

	query := url.Values{}
	query.Set("type", kind)
	query.Set("itemType", category)
	query.Set("searchText", searchText)
	query.Set("pageNumber", strconv.Itoa(page))
	query.Set("pageSize", strconv.Itoa(pageSize))
	target := s.baseURL() + "/api/getLostAndFoundPagiNation.do?" + query.Encode()

	requestCtx, cancel := context.WithTimeout(ctx, lostFoundTimeout)
	defer cancel()
	request, err := http.NewRequestWithContext(requestCtx, http.MethodGet, target, nil)
	if err != nil {
		return nil, 0, fmt.Errorf("构造失物招领列表请求失败：%w", err)
	}
	request.Header.Set("Accept", "application/json, text/plain, */*")
	request.Header.Set("User-Agent", desktopChromeUA)
	request.Header.Set("Referer", s.baseURL()+"/mobile/lostFound/index.html")
	request.Header.Set("X-Requested-With", "XMLHttpRequest")

	response, body, err := s.request(request)
	if err != nil {
		return nil, 0, err
	}
	if err := checkEhallResponse(response, body, "读取失物招领列表"); err != nil {
		return nil, 0, err
	}
	payload, err := decodeJSONObject(body, "失物招领列表")
	if err != nil {
		return nil, 0, err
	}
	if err := checkEhallBusinessError(payload, "失物招领列表"); err != nil {
		return nil, 0, err
	}

	rawItems := payload["items"]
	if rawItems == nil {
		// 兼容「我发布的」接口的 rows 字段，两者结构一致。
		rawItems = payload["rows"]
	}
	items := make([]LostFoundItem, 0, 16)
	if len(rawItems) > 0 {
		var records []json.RawMessage
		if err := json.Unmarshal(rawItems, &records); err != nil {
			return nil, 0, fmt.Errorf("失物招领列表解析失败：items 不是数组（%w）", err)
		}
		for _, raw := range records {
			var record map[string]json.RawMessage
			if err := json.Unmarshal(raw, &record); err != nil {
				continue // 单条结构异常不该让整页结果消失
			}
			item := lostFoundItemFromRecord(record)
			if item.ID == "" && item.Title == "" {
				continue
			}
			items = append(items, item)
		}
	}
	total := rawJSONInt(payload["total"])
	if total == 0 && len(items) > 0 {
		// total 偶尔缺失；有结果时至少不能报 0 条。
		total = len(items)
	}
	return items, total, nil
}

// Detail 查询一条失物招领的详情。相比列表，详情多出联系人、联系方式与领取地点。
//
// id 是列表返回的 WID；kind 与列表一致（zl/xw），服务端用它选择招领或失物表。
func (s *LostFoundService) Detail(ctx context.Context, id, kind string) (*LostFoundItem, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return nil, errors.New("失物招领记录 ID（WID）不能为空")
	}
	kind = strings.ToLower(strings.TrimSpace(kind))
	if kind != "zl" && kind != "xw" {
		return nil, fmt.Errorf("失物招领类型必须是 zl（招领）或 xw（寻物），收到 %q", kind)
	}
	query := url.Values{}
	query.Set("WID", id)
	query.Set("type", kind)
	target := s.baseURL() + "/api/getItemDetailById.do?" + query.Encode()

	requestCtx, cancel := context.WithTimeout(ctx, lostFoundTimeout)
	defer cancel()
	request, err := http.NewRequestWithContext(requestCtx, http.MethodGet, target, nil)
	if err != nil {
		return nil, fmt.Errorf("构造失物招领详情请求失败：%w", err)
	}
	request.Header.Set("Accept", "application/json, text/plain, */*")
	request.Header.Set("User-Agent", desktopChromeUA)
	request.Header.Set("Referer", s.baseURL()+"/mobile/lostFound/index.html")
	request.Header.Set("X-Requested-With", "XMLHttpRequest")

	response, body, err := s.request(request)
	if err != nil {
		return nil, err
	}
	if err := checkEhallResponse(response, body, "读取失物招领详情"); err != nil {
		return nil, err
	}
	payload, err := decodeJSONObject(body, "失物招领详情")
	if err != nil {
		return nil, err
	}
	if err := checkEhallBusinessError(payload, "失物招领详情"); err != nil {
		return nil, err
	}

	record := payload
	// 移动端详情接口直接返回记录本身；兼容外层包一层 data 的形态。
	if rawData, ok := payload["data"]; ok {
		trimmed := bytes.TrimSpace(rawData)
		if len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) {
			return nil, fmt.Errorf("没有找到这条失物招领记录（WID=%s）", id)
		}
		var nested map[string]json.RawMessage
		if err := json.Unmarshal(rawData, &nested); err != nil {
			return nil, fmt.Errorf("失物招领详情解析失败：%w", err)
		}
		record = nested
	}
	item := lostFoundItemFromRecord(record)
	if item.ID == "" && item.Title == "" {
		return nil, fmt.Errorf("没有找到这条失物招领记录（WID=%s）", id)
	}
	return &item, nil
}

// AutoLogin 用统一身份认证的 CASTGC 换出 ehall 会话。
//
// 流程见 docs/失物招领接口.md 第二节：带 CASTGC 请求
// `{ids}/login?service=<ehall 业务地址>`，逐跳跟随重定向（≤10 跳），
// 成功后 CookieJar 里会出现 ehall 的 MOD_AUTH_CAS 与 _WEU。
// jar 必须由调用方提供并预先放入 CASTGC；studentID 只用于错误提示，不参与换票。
func (s *LostFoundService) AutoLogin(ctx context.Context, jar http.CookieJar, studentID string) error {
	if jar == nil {
		return errors.New("缺少 CookieJar：无法用 CASTGC 换取 ehall 会话")
	}
	// 换票成功后 List/Detail 要用同一个 jar 才能带上 ehall 会话。
	s.jar = jar
	idsBase := s.idsBase()
	idsURL, err := url.Parse(idsBase)
	if err != nil {
		return fmt.Errorf("统一身份认证地址无效：%w", err)
	}
	if !jarHasCookie(jar, idsURL, "CASTGC") {
		return loginContextError(studentID, fmt.Errorf("%w：本地会话 Cookie 里没有 CASTGC", ErrEhallSessionExpired))
	}

	// 业务地址同时是 CAS 的 service 与登录成功判定依据。
	// ehall 门户换票固定用「师生服务平台」的初始化接口当 service（与 App 一致），
	// 换成失物招领 API 本身不会被 ehall 网关接受。
	ehallBase, err := url.Parse(s.baseURL())
	if err != nil {
		return fmt.Errorf("构造 ehall 地址失败：%w", err)
	}
	ehallOrigin := &url.URL{Scheme: ehallBase.Scheme, Host: ehallBase.Host, Path: "/"}
	// 换票前先丢掉旧票：服务端超时后本地 Cookie 依然存在，留着会误判成「换票成功」。
	clearJarCookies(jar, ehallOrigin, "MOD_AUTH_CAS", "_WEU")

	const ehallRouteConfigURL = "https://ehall.njust.edu.cn/publicappnew/sys/zxzxapp/configSet/noraml/getRouteConfig.do"
	entry, err := url.Parse(s.idsBase() + "/login?service=" + url.QueryEscape(ehallRouteConfigURL))
	if err != nil {
		return fmt.Errorf("构造统一身份认证入口失败：%w", err)
	}
	loginCtx, cancel := context.WithTimeout(ctx, lostFoundLoginTimeout)
	defer cancel()
	chain, err := followLoginChain(loginCtx, clientWithJar(s.httpClient(), jar), entry, lostFoundLoginMaxHops, nil)
	if err != nil {
		return loginContextError(studentID, err)
	}
	if jarHasCookie(jar, ehallOrigin, "MOD_AUTH_CAS", "_WEU") {
		return nil
	}
	if looksLikeEhallLoginPage(chain.Body) {
		return loginContextError(studentID, ErrEhallSessionExpired)
	}
	return loginContextError(studentID, fmt.Errorf(
		"ehall 换票未完成：响应里没有 MOD_AUTH_CAS/_WEU（HTTP %d）",
		chain.Response.StatusCode,
	))
}

// loginContextError 在错误信息里带上当前学号（有值时），方便排查是哪个账号的会话失效。
// 用 %w 保留底层错误，调用方仍可用 errors.Is 判断 ErrEhallSessionExpired。
func loginContextError(studentID string, err error) error {
	studentID = strings.TrimSpace(studentID)
	if studentID == "" {
		return err
	}
	return fmt.Errorf("学生 %s 登录 ehall 失败：%w", studentID, err)
}

// lostFoundItemFromRecord 把接口返回的一条记录映射成对外模型。
func lostFoundItemFromRecord(record map[string]json.RawMessage) LostFoundItem {
	category := rawJSONText(record["WPLX_DISPLAY"])
	if category == "" {
		category = rawJSONText(record["WPLX"])
	}
	contactType := rawJSONText(record["LXFSLX_DISPLAY"])
	if contactType == "" {
		contactType = rawJSONText(record["LXFSLX"])
	}
	status := strings.ToUpper(rawJSONText(record["ZT"]))
	if status == "" {
		status = "ON"
	}
	image := rawJSONText(record["WPZP"])
	if strings.EqualFold(image, "null") {
		image = ""
	}
	return LostFoundItem{
		ID:          rawJSONText(record["WID"]),
		Title:       rawJSONText(record["BT"]),
		Description: rawJSONText(record["WPMS"]),
		PublishTime: rawJSONText(record["FBSJ"]),
		Category:    category,
		Contact:     rawJSONText(record["LXFS"]),
		ContactType: contactType,
		Place:       rawJSONText(record["LQDD"]),
		Status:      status,
		OwnerID:     rawJSONText(record["DJRGH"]),
		ImageURL:    image,
	}
}

// checkEhallResponse 判断 ehall 业务响应是否可用：3xx/HTML 都按登录失效处理。
//
// 该站点的错误响应也常返回 200 + HTML 登录页，不能只看状态码。
func checkEhallResponse(response *http.Response, body []byte, label string) error {
	if response.StatusCode >= 300 && response.StatusCode < 400 {
		location := strings.TrimSpace(response.Header.Get("Location"))
		if isCASLoginLocation(location) {
			return fmt.Errorf("%s被重定向到统一身份认证：%w", label, ErrEhallSessionExpired)
		}
		return fmt.Errorf("%s被重定向（HTTP %d，Location=%s），请稍后重试", label, response.StatusCode, location)
	}
	if looksLikeHTML(body) {
		return fmt.Errorf("%s返回了网页而不是数据（可能登录已失效）：%w", label, ErrEhallSessionExpired)
	}
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("%s失败（HTTP %d）%s", label, response.StatusCode, bodySnippet(body))
	}
	return nil
}

// checkEhallBusinessError 识别 200 + `{"success":false,"msg":...}` 的业务失败。
func checkEhallBusinessError(payload map[string]json.RawMessage, label string) error {
	if !strings.EqualFold(rawJSONText(payload["success"]), "false") {
		return nil
	}
	message := rawJSONText(payload["msg"])
	if message == "" {
		message = rawJSONText(payload["message"])
	}
	if message == "" {
		message = "服务端返回了错误"
	}
	return fmt.Errorf("%s失败：%s", label, message)
}

// ---------------------------------------------------------------------------
// 以下为三个只读客户端（失物招领 / 实验教学 / 一卡通）共用的小工具。
// 放在本文件是为了不改动既有文件，同时避免三份重复实现。
// ---------------------------------------------------------------------------

// defaultIDSBaseURL 是统一身份认证（CASTGC 换票）入口。
const defaultIDSBaseURL = "https://ids.njust.edu.cn/authserver"

// clientNoFollow 复制一个不自动跟随重定向的客户端：调用方需要自己看 3xx 的
// Location 来判断「被踢回登录页」还是正常跳转。
func clientNoFollow(base *http.Client) *http.Client {
	if base == nil {
		base = http.DefaultClient
	}
	client := *base
	client.CheckRedirect = func(*http.Request, []*http.Request) error {
		return http.ErrUseLastResponse
	}
	return &client
}

// clientWithJar 返回使用指定 CookieJar、且不自动跟随跳转的客户端副本。
func clientWithJar(base *http.Client, jar http.CookieJar) *http.Client {
	client := clientNoFollow(base)
	if jar != nil {
		client.Jar = jar
	}
	return client
}

// readLimitedBody 读取响应体（最多 4MB），并关闭响应体。
func readLimitedBody(response *http.Response) ([]byte, error) {
	defer response.Body.Close() //nolint:errcheck // 只读响应，关闭错误无意义
	body, err := io.ReadAll(io.LimitReader(response.Body, 4<<20))
	if err != nil {
		return nil, fmt.Errorf("读取响应失败：%w", err)
	}
	return body, nil
}

// loginChainResult 是逐跳跟随重定向后的终点。
type loginChainResult struct {
	URL      *url.URL
	Response *http.Response
	Body     []byte
}

// followLoginChain 手动逐跳跟随重定向，返回最后一跳（非 3xx）的响应。
//
// rewrite 可对每一跳的地址做改写（一卡通要把 CAS 回跳的 https 改回 http）；
// 超过 maxHops 仍未结束返回错误。
func followLoginChain(ctx context.Context, client *http.Client, entry *url.URL, maxHops int, rewrite func(*url.URL) *url.URL) (*loginChainResult, error) {
	if client == nil {
		client = http.DefaultClient
	}
	if entry == nil {
		return nil, errors.New("登录入口地址为空")
	}
	current := entry
	for hop := 0; hop < maxHops; hop++ {
		request, err := http.NewRequestWithContext(ctx, http.MethodGet, current.String(), nil)
		if err != nil {
			return nil, fmt.Errorf("构造登录请求失败：%w", err)
		}
		request.Header.Set("User-Agent", desktopChromeUA)
		request.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
		request.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
		response, err := client.Do(request)
		if err != nil {
			if errors.Is(err, context.DeadlineExceeded) {
				return nil, errors.New("登录统一身份认证超时，请稍后重试")
			}
			return nil, fmt.Errorf("访问统一身份认证失败：%w", err)
		}
		body, err := readLimitedBody(response)
		if err != nil {
			return nil, err
		}
		if response.StatusCode >= 300 && response.StatusCode < 400 {
			location := strings.TrimSpace(response.Header.Get("Location"))
			if location == "" {
				return &loginChainResult{URL: current, Response: response, Body: body}, nil
			}
			next, err := current.Parse(location)
			if err != nil {
				return nil, fmt.Errorf("登录跳转地址无效：%w", err)
			}
			if rewrite != nil {
				next = rewrite(next)
			}
			current = next
			continue
		}
		return &loginChainResult{URL: current, Response: response, Body: body}, nil
	}
	return nil, fmt.Errorf("登录跳转超过 %d 次仍未结束，请检查网络后重试", maxHops)
}

// jarHasCookie 判断 CookieJar 里是否有指定名字且值非空的 Cookie。
func jarHasCookie(jar http.CookieJar, site *url.URL, names ...string) bool {
	if jar == nil || site == nil {
		return false
	}
	for _, cookie := range jar.Cookies(site) {
		for _, name := range names {
			if strings.EqualFold(cookie.Name, name) && strings.TrimSpace(cookie.Value) != "" {
				return true
			}
		}
	}
	return false
}

// clearJarCookies 把指定站点的会话 Cookie 置为失效。
//
// ehall 的会话 Cookie 是服务端票：客户端删掉本地这张，才能让本轮换票的
// 结果由本轮响应证明，而不是被上一轮的旧票冒充。
func clearJarCookies(jar http.CookieJar, site *url.URL, names ...string) {
	if jar == nil || site == nil {
		return
	}
	for _, path := range []string{"/", "/publicappnew", "/publicappnew/"} {
		for _, name := range names {
			jar.SetCookies(site, []*http.Cookie{{
				Name:   name,
				Value:  "",
				Path:   path,
				MaxAge: -1,
			}})
		}
	}
}

// looksLikeHTML 判断响应体是否是一段 HTML（业务接口应返回 JSON）。
func looksLikeHTML(body []byte) bool {
	trimmed := bytes.TrimSpace(body)
	return len(trimmed) > 0 && trimmed[0] == '<'
}

// ehallLoginMarkers 是 ehall/CAS 登录页的特征串。
var ehallLoginMarkers = []string{
	"authserver/login",
	"pwdEncryptSalt",
	"login?service=",
	"cas/login",
	"统一身份认证",
	"请先登录",
}

// looksLikeEhallLoginPage 判断响应体是不是被踢回统一身份认证后的登录页。
func looksLikeEhallLoginPage(body []byte) bool {
	if !looksLikeHTML(body) {
		return false
	}
	text := string(body)
	for _, marker := range ehallLoginMarkers {
		if strings.Contains(text, marker) {
			return true
		}
	}
	return false
}

// isCASLoginLocation 判断重定向地址是否指向统一身份认证登录页。
func isCASLoginLocation(location string) bool {
	location = strings.ToLower(strings.TrimSpace(location))
	if location == "" {
		return false
	}
	for _, marker := range []string{"authserver/login", "cas/login", "/login?service="} {
		if strings.Contains(location, marker) {
			return true
		}
	}
	return false
}

// decodeJSONObject 把响应体解析成 JSON 对象。
func decodeJSONObject(body []byte, label string) (map[string]json.RawMessage, error) {
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(body, &payload); err != nil {
		return nil, fmt.Errorf("%s解析失败：%w", label, err)
	}
	if payload == nil {
		return nil, fmt.Errorf("%s解析失败：响应不是 JSON 对象", label)
	}
	return payload, nil
}

// bodySnippet 把错误响应体压成一行短文，用于拼接可读错误信息。
func bodySnippet(body []byte) string {
	text := strings.Join(strings.Fields(string(body)), " ")
	if text == "" {
		return ""
	}
	runes := []rune(text)
	if len(runes) > 120 {
		text = string(runes[:120]) + "…"
	}
	return "：" + text
}
