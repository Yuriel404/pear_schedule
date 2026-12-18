package campus

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"
)

// 实验教学管理系统（syjx）只读客户端。
//
// 接口契约与实测结论见 docs/实验教学管理系统接口.md：
// 全站是 ASP.NET WebForms，没有 JSON 业务接口，查询靠整页 HTML 解析；
// 登录是「CAS → ehall2 serviceShow → syjx casLogin.aspx」的两段式。
// 本客户端只提交 ddlkc 一个下拉框回发，不碰选课、预约、保存类控件。
const (
	// DefaultExperimentBaseURL 是实验教学管理系统的默认基地址。
	DefaultExperimentBaseURL = "https://syjx.njust.edu.cn"

	// defaultEhall2BaseURL 是 ehall2 门户地址，用于换取 syjx 的授权入口。
	defaultEhall2BaseURL = "https://ehall2.njust.edu.cn"

	// experimentServiceID 是 ehall2 门户里「实验教学管理系统」的服务 ID。
	experimentServiceID = "854314247189184512"

	// experimentLoginMaxHops 是 CAS 登录链允许的最大跳转次数（实测 7 跳左右）。
	experimentLoginMaxHops = 12
)

const experimentTimeout = 30 * time.Second

// ErrExperimentSessionExpired 表示实验教学系统会话已失效。
//
// 注意：该系统的失效响应是 HTTP 200 + 一段 alert 脚本，不是错误状态码；
// 出现该错误时调用方应重新走 AutoLogin（会话 Cookie 由调用方的 jar 持有）。
var ErrExperimentSessionExpired = errors.New("实验教学系统会话已失效，请重新登录统一身份认证")

// ExperimentTask 是一条实验教学任务。
//
// 服务端把时间塞在一个单元格里，形如：
// `2026-11-11 19:00-20:35 第12周星期三11-12节 (实验:2026-11-30)`，
// 所以 When 保留原文，其余字段由 parseExperimentWhen 拆出。
type ExperimentTask struct {
	// CourseCode / CourseName 来自课程下拉框标签 `[未完成][01022201]工程流体力学基础:2学分4学时`。
	CourseCode string
	CourseName string
	// Index 是实验在本课程内的序号。
	Index string
	Name  string
	Hours string
	// Teacher 为空表示这门实验还没有排课。
	Teacher string
	// When 是「实验时间及报告提交截止日期」单元格原文。
	When string
	// Location 为空表示还没有排课。
	Location string
	// Date 是实验日期，格式 yyyy-MM-dd；未排课时为空。
	Date string
	// StartTime / EndTime 是起止时刻，格式 HH:mm；未排课时为空。
	StartTime string
	EndTime   string
	// Deadline 是报告提交截止日期，格式 yyyy-MM-dd；可能为空。
	Deadline string
	// Week 是教学周次（第几周），未排课时为 0。
	Week int
	// Weekday 是星期，1 = 周一 … 7 = 周日，未排课时为 0。
	Weekday int
	// Done 表示操作列是否显示「完成」。
	Done bool
}

// ExperimentService 是实验教学管理系统的只读客户端。
type ExperimentService struct {
	// HTTP 可注入自定义客户端；为零值时使用默认客户端。
	HTTP *http.Client
	// BaseURL 是 syjx 基地址，末尾有无 `/` 都可以；为空时用默认地址。
	BaseURL string
	// idsBaseURL / ehall2BaseURL 仅测试注入；为空时用真实地址。
	idsBaseURL    string
	ehall2BaseURL string

	// jar 是 AutoLogin 时注入的 CookieJar，List 用它维持 ASP.NET 会话。
	jar      http.CookieJar
	sid      string
	screen   string
	loggedIn bool
}

// NewExperimentService 创建默认配置的实验教学系统客户端。
func NewExperimentService() *ExperimentService {
	return &ExperimentService{
		HTTP:    &http.Client{Timeout: experimentTimeout},
		BaseURL: DefaultExperimentBaseURL,
	}
}

// baseURL 返回去掉末尾 `/` 的基地址；空值回退到默认地址。
func (s *ExperimentService) baseURL() string {
	base := strings.TrimSpace(s.BaseURL)
	if base == "" {
		base = DefaultExperimentBaseURL
	}
	return strings.TrimRight(base, "/")
}

// idsBase 返回统一身份认证入口地址。
func (s *ExperimentService) idsBase() string {
	base := strings.TrimSpace(s.idsBaseURL)
	if base == "" {
		base = defaultIDSBaseURL
	}
	return strings.TrimRight(base, "/")
}

// ehall2Base 返回 ehall2 门户地址。
func (s *ExperimentService) ehall2Base() string {
	base := strings.TrimSpace(s.ehall2BaseURL)
	if base == "" {
		base = defaultEhall2BaseURL
	}
	return strings.TrimRight(base, "/")
}

// httpClient 返回注入的客户端，未注入时用默认客户端。
func (s *ExperimentService) httpClient() *http.Client {
	if s.HTTP != nil {
		return s.HTTP
	}
	return http.DefaultClient
}

// requestClient 返回带会话 Cookie 且不自动跟随跳转的客户端。
func (s *ExperimentService) requestClient() *http.Client {
	// s.jar 优先于 HTTP.Jar：AutoLogin 注入的 jar 就是这次会话的凭据。
	if s.jar != nil {
		return clientWithJar(s.httpClient(), s.jar)
	}
	return clientNoFollow(s.httpClient())
}

// AutoLogin 用 CASTGC 建立 syjx 会话。
//
// 链路（见 docs/实验教学管理系统接口.md 第 2 节）：
//  1. CAS：`{ids}/login?service=<ehall2/login>`，CASTGC 命中后直接回跳 ehall2；
//  2. ehall2：`getLoginUserAndGuest` 确认登录用户；
//  3. ehall2：`serviceShow?isMobile=0&serviceId=<854314247189184512>` 取带 gid_ 的入口；
//  4. 跟随入口的完整回跳链（casLogin.aspx → CAS → casLogin.aspx），
//     从终点页面取 sid / screen。
//
// 全链必须自动跟随，手工拼 ticket 会一直停在「您已长时间没有操作本系统」。
func (s *ExperimentService) AutoLogin(ctx context.Context, jar http.CookieJar) error {
	if jar == nil {
		return errors.New("缺少 CookieJar：无法用 CASTGC 登录实验教学系统")
	}
	idsBase := s.idsBase()
	idsURL, err := url.Parse(idsBase)
	if err != nil {
		return fmt.Errorf("统一身份认证地址无效：%w", err)
	}
	if !jarHasCookie(jar, idsURL, "CASTGC") {
		return fmt.Errorf("%w：本地会话 Cookie 里没有 CASTGC", ErrExperimentSessionExpired)
	}
	ehall2Base := s.ehall2Base()
	loginCtx, cancel := context.WithTimeout(ctx, experimentTimeout)
	defer cancel()
	client := clientWithJar(s.httpClient(), jar)

	entry, err := url.Parse(idsBase + "/login?service=" + url.QueryEscape(ehall2Base+"/login"))
	if err != nil {
		return fmt.Errorf("构造统一身份认证入口失败：%w", err)
	}
	if _, err := followLoginChain(loginCtx, client, entry, experimentLoginMaxHops, nil); err != nil {
		return err
	}

	referer := ehall2Base + "/default/index.html#/"
	userBody, err := s.readJSON(loginCtx, client, ehall2Base+"/getLoginUserAndGuest?_t="+cacheBuster(), referer, "ehall2 登录态")
	if err != nil {
		return err
	}
	if !ehall2HasUser(userBody) {
		return fmt.Errorf("%w：ehall2 没有返回登录用户", ErrExperimentSessionExpired)
	}

	serviceBody, err := s.readJSON(
		loginCtx,
		client,
		ehall2Base+"/serviceShow?isMobile=0&serviceId="+experimentServiceID+"&_t="+cacheBuster(),
		referer,
		"实验系统授权",
	)
	if err != nil {
		return err
	}
	serviceURL := ehall2ServiceURL(serviceBody)
	if serviceURL == "" {
		return fmt.Errorf("%w：serviceShow 没有返回实验系统入口地址", ErrExperimentSessionExpired)
	}
	target, err := url.Parse(serviceURL)
	if err != nil {
		return fmt.Errorf("实验系统入口地址无效：%w", err)
	}
	chain, err := followLoginChain(loginCtx, client, target, experimentLoginMaxHops, nil)
	if err != nil {
		return err
	}
	if experimentSessionExpiredBody(chain.Body) {
		return fmt.Errorf("%w：登录后落在「长时间没有操作」提示页", ErrExperimentSessionExpired)
	}
	sid := matchExperimentParam(chain.URL, chain.Body, "sid")
	screen := matchExperimentParam(chain.URL, chain.Body, "screen")
	if sid == "" || screen == "" {
		return fmt.Errorf("%w：登录未拿到 sid/screen", ErrExperimentSessionExpired)
	}
	s.sid = sid
	s.screen = screen
	s.jar = jar
	s.loggedIn = true
	return nil
}

// List 拉取实验教学任务列表。
//
// 先 GET xkkebiao.aspx，解析默认学期的任务表；若任务表没有随首屏返回，
// 按 docs 第 7 节的 WebForms 约定做一次只读回发（__EVENTTARGET=ddlkc，
// 回发目标只允许 ddlkc 这一个下拉框）。页面结构变化或会话失效应返回明确
// error，绝不把「解析不到」伪装成「没有实验」。
func (s *ExperimentService) List(ctx context.Context) ([]ExperimentTask, error) {
	if !s.loggedIn || strings.TrimSpace(s.sid) == "" || strings.TrimSpace(s.screen) == "" {
		return nil, errors.New("尚未登录实验教学系统，请先调用 AutoLogin 建立会话")
	}
	requestCtx, cancel := context.WithTimeout(ctx, experimentTimeout)
	defer cancel()
	client := s.requestClient()
	pageURL := s.baseURL() + "/student/xkkebiao.aspx?sid=" + url.QueryEscape(s.sid) + "&screen=" + url.QueryEscape(s.screen)

	body, err := s.fetchPage(requestCtx, client, pageURL)
	if err != nil {
		return nil, err
	}
	if dir := os.Getenv("NJUST_DEBUG_DIR"); dir != "" {
		_ = os.WriteFile(filepath.Join(dir, "experiment_page.html"), body, 0o644)
	}
	document, err := parseHTMLDocument(body)
	if err != nil {
		return nil, fmt.Errorf("实验任务页解析失败：%w", err)
	}
	tasks, found := parseExperimentTasks(document)
	if !found {
		// 首屏没有任务表时做一次课程下拉框回发；只回发 ddlkc，不碰其它控件。
		posted, postErr := s.postbackCourse(requestCtx, client, document, pageURL)
		if postErr != nil {
			return nil, postErr
		}
		if posted != nil {
			document = posted
			tasks, found = parseExperimentTasks(document)
		}
	}
	if !found {
		// 学生没有实验任务时页面仍可能只有课程下拉框、没有任务表；
		// 这种情况按空列表处理，而不是报“结构已变化”。
		if looksLikeEmptyExperimentPage(body) {
			return []ExperimentTask{}, nil
		}
		return nil, errors.New("没有找到实验任务表，实验教学系统页面结构可能已变化")
	}
	return tasks, nil
}

// looksLikeEmptyExperimentPage 判断页面是不是「本学期没有实验任务」的空页。
func looksLikeEmptyExperimentPage(body []byte) bool {
	text := string(body)
	hasCourseSelect := strings.Contains(text, "ddlxq") || strings.Contains(text, "ddlkc")
	// 学生没有实验任务时，页面仍有「实验教学任务」标题和课程下拉框，但不会出现任务表。
	hasPageTitle := strings.Contains(text, "实验教学任务") || strings.Contains(text, "制定课表")
	return hasCourseSelect && hasPageTitle
}

// fetchPage GET 一个业务页面并做失效判定。
func (s *ExperimentService) fetchPage(ctx context.Context, client *http.Client, target string) ([]byte, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, fmt.Errorf("构造实验任务页请求失败：%w", err)
	}
	request.Header.Set("Accept", experimentHTMLAccept)
	request.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	request.Header.Set("User-Agent", desktopChromeUA)
	request.Header.Set("Referer", s.baseURL()+"/student/xsDefault.aspx")
	response, err := client.Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, errors.New("访问实验教学系统超时，请稍后重试")
		}
		return nil, fmt.Errorf("访问实验教学系统失败：%w", err)
	}
	body, err := readLimitedBody(response)
	if err != nil {
		return nil, err
	}
	if response.StatusCode >= 300 && response.StatusCode < 400 {
		return nil, fmt.Errorf("请求实验任务页被重定向（HTTP %d）：%w", response.StatusCode, ErrExperimentSessionExpired)
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("请求实验任务页失败（HTTP %d）", response.StatusCode)
	}
	if experimentSessionExpiredBody(body) {
		return nil, fmt.Errorf("%w：请求被踢回登录提示", ErrExperimentSessionExpired)
	}
	if len(bytes.TrimSpace(body)) == 0 {
		return nil, fmt.Errorf("%w：实验任务页返回为空（sid 可能缺失）", ErrExperimentSessionExpired)
	}
	return body, nil
}

// readJSON GET 一个 ehall2 JSON 接口；失败时按会话失效给出明确错误。
func (s *ExperimentService) readJSON(ctx context.Context, client *http.Client, target, referer, label string) ([]byte, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, fmt.Errorf("构造%s请求失败：%w", label, err)
	}
	request.Header.Set("Accept", "application/json, text/plain, */*")
	request.Header.Set("User-Agent", desktopChromeUA)
	request.Header.Set("Referer", referer)
	request.Header.Set("X-Requested-With", "XMLHttpRequest")
	response, err := client.Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, fmt.Errorf("访问%s超时，请稍后重试", label)
		}
		return nil, fmt.Errorf("访问%s失败：%w", label, err)
	}
	body, err := readLimitedBody(response)
	if err != nil {
		return nil, err
	}
	if response.StatusCode >= 300 && response.StatusCode < 400 {
		return nil, fmt.Errorf("%w：%s被重定向（HTTP %d）", ErrExperimentSessionExpired, label, response.StatusCode)
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s失败（HTTP %d）", label, response.StatusCode)
	}
	if experimentSessionExpiredBody(body) || looksLikeHTML(body) {
		return nil, fmt.Errorf("%w：%s返回了网页而不是数据", ErrExperimentSessionExpired, label)
	}
	return body, nil
}

// postbackCourse 按 WebForms 约定做一次只读回发：取页面隐藏域，设置
// __EVENTTARGET=ddlkc 与当前选中的课程，POST 回页面自身。
//
// 返回 (nil, nil) 表示页面没有可回发的课程下拉框（此时由调用方报「找不到任务表」）。
func (s *ExperimentService) postbackCourse(ctx context.Context, client *http.Client, document *html.Node, pageURL string) (*html.Node, error) {
	courseValue, ok := experimentSelectedValue(document, "ddlkc")
	if !ok || courseValue == "" {
		return nil, nil
	}
	form := findExperimentForm(document)
	if form == nil {
		return nil, nil
	}
	fields := experimentHiddenFields(document)
	// 只允许切换课程下拉框；选课、预约、保存类控件一律不提交。
	fields["__EVENTTARGET"] = "ddlkc"
	fields["__EVENTARGUMENT"] = ""
	fields["ddlkc"] = courseValue

	target := pageURL
	if action := strings.TrimSpace(htmlAttribute(form, "action")); action != "" &&
		!strings.HasPrefix(strings.ToLower(action), "javascript") {
		if base, err := url.Parse(pageURL); err == nil {
			if resolved, err := base.Parse(action); err == nil {
				target = resolved.String()
			}
		}
	}
	formValues := url.Values{}
	for name, value := range fields {
		formValues.Set(name, value)
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, target, strings.NewReader(formValues.Encode()))
	if err != nil {
		return nil, fmt.Errorf("构造实验任务页回发请求失败：%w", err)
	}
	request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	request.Header.Set("Accept", experimentHTMLAccept)
	request.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	request.Header.Set("User-Agent", desktopChromeUA)
	request.Header.Set("Referer", pageURL)
	response, err := client.Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, errors.New("访问实验教学系统超时，请稍后重试")
		}
		return nil, fmt.Errorf("实验任务页回发失败：%w", err)
	}
	body, err := readLimitedBody(response)
	if err != nil {
		return nil, err
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("实验任务页回发失败（HTTP %d）", response.StatusCode)
	}
	if experimentSessionExpiredBody(body) {
		return nil, fmt.Errorf("%w：回发被踢回登录提示", ErrExperimentSessionExpired)
	}
	posted, err := parseHTMLDocument(body)
	if err != nil {
		return nil, fmt.Errorf("实验任务页回发结果解析失败：%w", err)
	}
	return posted, nil
}

// ---------------------------------------------------------------------------
// HTML / 时间解析
// ---------------------------------------------------------------------------

// experimentHTMLAccept 是业务页请求的 Accept 头。
const experimentHTMLAccept = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"

// experimentSessionExpiredBody 判断业务页是否是「您已长时间没有操作本系统」提示。
//
// 该提示是 HTTP 200 + 约 99 字节的 alert 脚本，不能看状态码。
func experimentSessionExpiredBody(body []byte) bool {
	if len(body) == 0 {
		return false
	}
	text := string(body)
	return strings.Contains(text, "长时间没有操作") || strings.Contains(text, "重新登陆")
}

// ehall2HasUser 判断 ehall2 getLoginUserAndGuest 是否返回登录用户（data.wid 非空）。
func ehall2HasUser(body []byte) bool {
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(body, &payload); err != nil {
		return false
	}
	var data map[string]json.RawMessage
	if err := json.Unmarshal(payload["data"], &data); err != nil {
		return false
	}
	wid := rawJSONText(data["wid"])
	return wid != "" && !strings.EqualFold(wid, "null")
}

// ehall2ServiceURL 从 serviceShow 响应里取 serviceUrl，并把 &amp; 还原成 &。
func ehall2ServiceURL(body []byte) string {
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(body, &payload); err != nil {
		return ""
	}
	var data map[string]json.RawMessage
	if err := json.Unmarshal(payload["data"], &data); err != nil {
		return ""
	}
	var grants []map[string]json.RawMessage
	if err := json.Unmarshal(data["grantData"], &grants); err != nil || len(grants) == 0 {
		return ""
	}
	serviceURL := strings.TrimSpace(rawJSONText(grants[0]["serviceUrl"]))
	// JSON 里的地址带 HTML 转义后的 `&amp;`，还原成 `&`。
	return strings.ReplaceAll(serviceURL, "&amp;", "&")
}

// matchExperimentParam 从终点页面正文里取 sid/screen，取不到再看终点 URL 的查询串。
func matchExperimentParam(finalURL *url.URL, body []byte, key string) string {
	// 页面里常把 sid/screen 写进 iframe 地址；值只可能是 URL 安全字符。
	pattern := regexp.MustCompile(key + `=([0-9A-Za-z_-]+)`)
	if match := pattern.FindSubmatch(body); len(match) == 2 {
		return string(match[1])
	}
	if finalURL != nil {
		return strings.TrimSpace(finalURL.Query().Get(key))
	}
	return ""
}

// cacheBuster 生成 ehall2 接口的防缓存时间戳。
func cacheBuster() string {
	return strconv.FormatInt(time.Now().UnixMilli(), 10)
}

// findExperimentForm 找页面里的 POST 表单。
func findExperimentForm(root *html.Node) *html.Node {
	forms := findHTMLTags(root, "form")
	for _, form := range forms {
		if strings.EqualFold(htmlAttribute(form, "method"), "post") {
			return form
		}
	}
	if len(forms) > 0 {
		return forms[0]
	}
	return nil
}

// experimentHiddenFields 收集页面里所有隐藏 input 的 name/value。
func experimentHiddenFields(root *html.Node) map[string]string {
	fields := map[string]string{}
	for _, input := range findHTMLTags(root, "input") {
		if !strings.EqualFold(htmlAttribute(input, "type"), "hidden") {
			continue
		}
		name := strings.TrimSpace(htmlAttribute(input, "name"))
		if name == "" {
			continue
		}
		fields[name] = htmlAttribute(input, "value")
	}
	return fields
}

// experimentOption 是下拉框的一个选项。
type experimentOption struct {
	Value    string
	Label    string
	Selected bool
}

// findHTMLSelectByName 找指定 name 的 select 元素。
func findHTMLSelectByName(root *html.Node, name string) *html.Node {
	var found *html.Node
	walkHTML(root, func(node *html.Node) {
		if found == nil && node.Type == html.ElementNode && node.Data == "select" &&
			strings.EqualFold(htmlAttribute(node, "name"), name) {
			found = node
		}
	})
	return found
}

// htmlHasAttribute 判断元素是否带有某个属性（布尔属性如 selected 值为空串）。
func htmlHasAttribute(node *html.Node, key string) bool {
	if node == nil {
		return false
	}
	for _, attribute := range node.Attr {
		if strings.EqualFold(attribute.Key, key) {
			return true
		}
	}
	return false
}

// experimentSelectOptions 返回 select 下的选项（按文档顺序，跳过空 value）。
func experimentSelectOptions(root *html.Node, name string) []experimentOption {
	selectNode := findHTMLSelectByName(root, name)
	if selectNode == nil {
		return nil
	}
	options := make([]experimentOption, 0, 8)
	for _, option := range findHTMLTags(selectNode, "option") {
		value := strings.TrimSpace(htmlAttribute(option, "value"))
		if value == "" {
			continue
		}
		options = append(options, experimentOption{
			Value:    value,
			Label:    cleanHTMLText(htmlText(option)),
			Selected: htmlHasAttribute(option, "selected"),
		})
	}
	return options
}

// experimentSelectedValue 返回下拉框当前选中项的 value；没有 selected 时取第一个。
func experimentSelectedValue(root *html.Node, name string) (string, bool) {
	options := experimentSelectOptions(root, name)
	for _, option := range options {
		if option.Selected {
			return option.Value, true
		}
	}
	if len(options) > 0 {
		return options[0].Value, true
	}
	return "", false
}

// experimentSelectedLabel 返回下拉框当前选中项的文本；没有 selected 时取第一个。
func experimentSelectedLabel(root *html.Node, name string) string {
	options := experimentSelectOptions(root, name)
	for _, option := range options {
		if option.Selected {
			return option.Label
		}
	}
	if len(options) > 0 {
		return options[0].Label
	}
	return ""
}

// experimentTableHasHeader 判断表格是否带「实验名称」表头。
func experimentTableHasHeader(table *html.Node) bool {
	for _, cell := range findHTMLTags(table, "th") {
		if strings.Contains(cleanHTMLText(htmlText(cell)), "实验名称") {
			return true
		}
	}
	return false
}

// experimentRowCells 返回 tr 的直接子 td 单元格。
func experimentRowCells(row *html.Node) []*html.Node {
	cells := make([]*html.Node, 0, 8)
	for _, child := range htmlChildElements(row) {
		if child.Data == "td" {
			cells = append(cells, child)
		}
	}
	return cells
}

// experimentCellText 取单元格文本：先把 <br> 换成空格再合并空白。
//
// 时间列常写成多行（`2026-11-11<br>19:00-20:35 ...`），直接取文本会把
// 日期和时刻粘成 `2026-11-1119:00-...`。
func experimentCellText(node *html.Node) string {
	var builder strings.Builder
	walkHTML(node, func(child *html.Node) {
		switch {
		case child.Type == html.TextNode:
			builder.WriteString(child.Data)
		case child.Type == html.ElementNode && child.Data == "br":
			builder.WriteString(" ")
		}
	})
	return cleanHTMLText(builder.String())
}

// parseExperimentTasks 在同一页面里找带「实验名称」表头的任务表并解析。
//
// 第二个返回值表示是否找到了任务表：找到了但 0 行是合法结果（确实没有实验），
// 找不到表则说明页面结构变化，不能当成空列表。
func parseExperimentTasks(root *html.Node) ([]ExperimentTask, bool) {
	courseCode, courseName := parseExperimentCourseLabel(experimentSelectedLabel(root, "ddlkc"))
	for _, table := range findHTMLTags(root, "table") {
		if !experimentTableHasHeader(table) {
			continue
		}
		tasks := make([]ExperimentTask, 0, 16)
		for _, row := range findHTMLTags(table, "tr") {
			cells := experimentRowCells(row)
			if len(cells) < 6 {
				continue
			}
			index := experimentCellText(cells[0])
			if _, err := strconv.Atoi(index); err != nil {
				continue // 表头行或非数据行
			}
			when := experimentCellText(cells[4])
			task := ExperimentTask{
				CourseCode: courseCode,
				CourseName: courseName,
				Index:      index,
				Name:       experimentCellText(cells[1]),
				Hours:      experimentCellText(cells[2]),
				Teacher:    experimentCellText(cells[3]),
				When:       when,
				Location:   experimentCellText(cells[5]),
			}
			if len(cells) > 6 {
				action := experimentCellText(cells[6])
				task.Done = strings.Contains(action, "完成") && !strings.Contains(action, "未完成")
			}
			parseExperimentWhen(&task)
			tasks = append(tasks, task)
		}
		return tasks, true
	}
	return nil, false
}

// parseExperimentCourseLabel 解析课程下拉框标签：
// `[未完成][01022201]工程流体力学基础:2学分4学时` → (01022201, 工程流体力学基础)。
func parseExperimentCourseLabel(label string) (code, name string) {
	match := experimentCourseRegExp.FindStringSubmatch(label)
	if len(match) < 3 {
		return "", cleanHTMLText(label)
	}
	return match[1], cleanHTMLText(match[2])
}

var (
	// experimentTimeRegExp 拆「2026-11-11 19:00-20:35 第12周星期三11-12节」。
	// 服务端偶尔把分钟写成一位（`14:0`），所以时刻只要求「数字:数字」。
	experimentTimeRegExp = regexp.MustCompile(
		`(\d{4}-\d{2}-\d{2})\s+(\d{1,2}:\d{1,2})-(\d{1,2}:\d{1,2})\s+` +
			`第(\d+)周星期([一二三四五六日天])\s*([^\s(]+)`)
	// experimentDeadlineRegExp 拆「(实验:2026-11-30)」里的报告提交截止日期。
	experimentDeadlineRegExp = regexp.MustCompile(`实验\s*[:：]\s*(\d{4}-\d{2}-\d{2})`)
	experimentCourseRegExp   = regexp.MustCompile(`\[(\d+)\]\s*([^:：]+)`)
)

// experimentWeekdays 把「星期X」映射成 1..7。
var experimentWeekdays = map[string]int{
	"一": 1,
	"二": 2,
	"三": 3,
	"四": 4,
	"五": 5,
	"六": 6,
	"日": 7,
	"天": 7,
}

// parseExperimentWhen 把时间单元格原文拆成结构化字段并写回任务。
//
// 原文形如 `2026-11-11 19:00-20:35 第12周星期三11-12节 (实验:2026-11-30)`；
// 未排课时整格为空，此时 Date 保持空串、Week/Weekday 保持 0。
func parseExperimentWhen(task *ExperimentTask) {
	if match := experimentTimeRegExp.FindStringSubmatch(task.When); len(match) == 7 {
		task.Date = match[1]
		task.StartTime = normalizeExperimentClock(match[2])
		task.EndTime = normalizeExperimentClock(match[3])
		if week, err := strconv.Atoi(match[4]); err == nil {
			task.Week = week
		}
		task.Weekday = experimentWeekdays[match[5]]
	}
	if match := experimentDeadlineRegExp.FindStringSubmatch(task.When); len(match) == 2 {
		task.Deadline = match[1]
	}
}

// normalizeExperimentClock 把 `14:0` 补成 `14:00`；格式不对时原样返回。
func normalizeExperimentClock(value string) string {
	parts := strings.Split(strings.TrimSpace(value), ":")
	if len(parts) != 2 {
		return value
	}
	hour, errHour := strconv.Atoi(parts[0])
	minute, errMinute := strconv.Atoi(parts[1])
	if errHour != nil || errMinute != nil {
		return value
	}
	return fmt.Sprintf("%02d:%02d", hour, minute)
}
