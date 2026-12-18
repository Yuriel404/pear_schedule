package campus

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// 南京校区一卡通（ecard）电费只读客户端。
//
// 接口契约、认证链路与安全边界见 docs/一卡通电费查询设计.md：
// 认证复用统一身份认证的 CASTGC 换出 synjones-auth（HS256 JWT），
// 电费来自电控缴费项 feeitemid=181 的四级房间树（campus/building/floor/room）。
// 本客户端只发查询请求，不存在任何支付/充值路径；票据只存内存，不落盘。
const (
	// DefaultEcardBaseURL 是一卡通业务接口基地址。
	//
	// 不要从远程配置读取 baseApi：payApi 与它同源，读错不会报跨域，只会静默打错接口。
	DefaultEcardBaseURL = "http://ecard.njust.edu.cn/charge"

	// ecardOrigin 是一卡通站点根地址（票据换发也在该站）。
	ecardOrigin = "http://ecard.njust.edu.cn"

	// ecardDefaultFeeItemID 是电控缴费项（前端 URL 的 `?id=181`）。
	ecardDefaultFeeItemID = 181

	// ecardChargeReferer 是缴费应用的 Referer，接口会校验。
	ecardChargeReferer = ecardOrigin + "/charge-app/"

	// ecardBasicAuth 是前端 JS 里的明文常量 `charge:charge_secret` 的 Base64。
	// 它不是越权凭据：真正的鉴权在 synjones-auth。
	ecardBasicAuth = "Y2hhcmdlOmNoYXJnZV9zZWNyZXQ="

	// ecardLoginMaxHops 是 CASTGC 换一卡通票据时允许的最大跳转次数。
	ecardLoginMaxHops = 10
)

// ecardBerserkerService 是换票专用的 CAS service。
//
// 必须恰好是这条：协议是 http，targetUrl 指向 plat-pc；写成 https 或去掉参数
// 都会让换票链路断在最后一跳。
const ecardBerserkerService = ecardOrigin + "/berserker-auth/cas/login/wisedu" +
	"?targetUrl=" + ecardOrigin + "/plat-pc?name=loginTransit"

const ecardTimeout = 20 * time.Second

// ErrEcardSessionExpired 表示一卡通会话已失效：票据过期、或被其他设备顶掉。
//
// 一卡通服务端同一账号只保留一个活跃会话，换进程后复用旧票据也会 401；
// 出现该错误时提示用户重新登录即可，不要循环重试（会反复顶掉浏览器里的会话）。
var ErrEcardSessionExpired = errors.New("一卡通会话已失效（可能被其他设备顶掉），请重新登录统一身份认证")

// EcardBalance 是一次电费读数。
type EcardBalance struct {
	// Room 是房间名，如「27舍 孝陵卫校区 1307-C房间」。
	Room string
	// Balance 是剩余电量，单位度（kWh）。
	Balance float64
	// ReadAt 是抄表时间原文，如「2026-11-24 14:10:44」；缺失时为空。
	ReadAt string
}

// EcardService 是一卡通电费（南京校区）的只读客户端。
type EcardService struct {
	// HTTP 可注入自定义客户端；为零值时使用默认客户端。
	HTTP *http.Client
	// BaseURL 是业务接口基地址，末尾有无 `/` 都可以；为空时用默认地址。
	BaseURL string
	// idsBaseURL 仅测试注入；为空时用真实统一身份认证地址。
	idsBaseURL string

	// token 是最近一次 AutoLogin 换出的 synjones-auth，只在本实例内复用。
	token string
}

// NewEcardService 创建默认配置的一卡通客户端。
func NewEcardService() *EcardService {
	return &EcardService{
		HTTP:    &http.Client{Timeout: ecardTimeout},
		BaseURL: DefaultEcardBaseURL,
	}
}

// Token 返回最近一次 AutoLogin 换出的 synjones-auth 票据。
//
// 余额查询也可以把票据显式传给 Balance；票据是凭据，不要写日志、不落盘。
func (s *EcardService) Token() string {
	return s.token
}

// baseURL 返回去掉末尾 `/` 的基地址；空值回退到默认地址。
func (s *EcardService) baseURL() string {
	base := strings.TrimSpace(s.BaseURL)
	if base == "" {
		base = DefaultEcardBaseURL
	}
	return strings.TrimRight(base, "/")
}

// idsBase 返回统一身份认证入口地址。
func (s *EcardService) idsBase() string {
	base := strings.TrimSpace(s.idsBaseURL)
	if base == "" {
		base = defaultIDSBaseURL
	}
	return strings.TrimRight(base, "/")
}

// httpClient 返回注入的客户端，未注入时用默认客户端。
func (s *EcardService) httpClient() *http.Client {
	if s.HTTP != nil {
		return s.HTTP
	}
	return http.DefaultClient
}

// AutoLogin 用 CASTGC 换出一卡通票据（synjones-auth），并保存在本实例内。
//
// 链路（见 docs/一卡通电费查询设计.md 第 1 节）：
//
//	GET {ids}/authserver?service=<berserker service>
//	  → CAS（CASTGC 命中）
//	  → http://ecard.../berserker-auth/cas/login/wisedu?ticket=ST-...
//	  → http://ecard.../plat-pc/serviceclassification?...&synjones-auth=<JWT>
//	  → http://ecard.../plat-pc/?...&synjones-auth=<JWT>
//
// 两个必须处理的细节：CAS 回跳的 Location 写成 https，但 ecard 的 443 在校外
// 不可达，必须改写回 http；票据在落地地址的查询串里，不在响应头或 Cookie 里。
func (s *EcardService) AutoLogin(ctx context.Context, jar http.CookieJar) error {
	if jar == nil {
		return errors.New("缺少 CookieJar：无法用 CASTGC 换取一卡通票据")
	}
	idsBase := s.idsBase()
	idsURL, err := url.Parse(idsBase)
	if err != nil {
		return fmt.Errorf("统一身份认证地址无效：%w", err)
	}
	if !jarHasCookie(jar, idsURL, "CASTGC") {
		return fmt.Errorf("%w：本地会话 Cookie 里没有 CASTGC", ErrEcardSessionExpired)
	}
	entry, err := url.Parse(idsBase + "?service=" + url.QueryEscape(ecardBerserkerService))
	if err != nil {
		return fmt.Errorf("构造一卡通换票入口失败：%w", err)
	}
	loginCtx, cancel := context.WithTimeout(ctx, ecardTimeout)
	defer cancel()
	chain, err := followLoginChain(loginCtx, clientWithJar(s.httpClient(), jar), entry, ecardLoginMaxHops, rewriteEcardHTTPS)
	if err != nil {
		return err
	}
	token := strings.TrimSpace(chain.URL.Query().Get("synjones-auth"))
	if token == "" {
		return fmt.Errorf("%w：换票链路没有返回 synjones-auth，请先登录统一身份认证后重试", ErrEcardSessionExpired)
	}
	s.token = token
	return nil
}

// Balance 查询「我的房间」当前的剩余电量。
//
// token 为空时使用 AutoLogin 换到并保存在实例里的票据；feeitemID <= 0 时用
// 默认的 181（电控缴费）。查询分三步：
//  1. GET singleFeeitem 读顶层 sceneinfo（我的房间四级编码）；
//  2. POST getThirdData（type=select，level=0..3）逐级确认房间；
//  3. POST getThirdData（type=IEC，level=4）取 showData 文本，解析余量与抄表时间。
//
// 只读：本方法不会调用 sceneBind/add，也不会触发任何缴费。
func (s *EcardService) Balance(ctx context.Context, token string, feeitemID int) (*EcardBalance, error) {
	token = strings.TrimSpace(token)
	if token == "" {
		token = s.token
	}
	if token == "" {
		return nil, errors.New("尚未换取一卡通票据，请先调用 AutoLogin")
	}
	if feeitemID <= 0 {
		feeitemID = ecardDefaultFeeItemID
	}
	requestCtx, cancel := context.WithTimeout(ctx, ecardTimeout)
	defer cancel()
	client := clientNoFollow(s.httpClient())

	scene, err := s.fetchSceneInfo(requestCtx, client, token, feeitemID)
	if err != nil {
		return nil, err
	}
	resolved, err := s.walkScene(requestCtx, client, token, feeitemID, parseEcardScene(scene))
	if err != nil {
		return nil, err
	}
	showText, err := s.fetchReading(requestCtx, client, token, feeitemID, resolved)
	if err != nil {
		return nil, err
	}
	balance, readAt, err := parseEcardShowData(showText)
	if err != nil {
		return nil, err
	}
	room := strings.TrimSpace(ecardLabel(resolved["building"]) + " " + ecardLabel(resolved["room"]))
	if room == "" {
		room = strings.TrimSpace(scene)
	}
	return &EcardBalance{Room: room, Balance: balance, ReadAt: readAt}, nil
}

// fetchSceneInfo 读「我的房间」sceneinfo；未绑定时返回明确错误。
func (s *EcardService) fetchSceneInfo(ctx context.Context, client *http.Client, token string, feeitemID int) (string, error) {
	query := url.Values{}
	query.Set("feeitemid", strconv.Itoa(feeitemID))
	target := s.baseURL() + "/feeitem/singleFeeitem?" + query.Encode()
	envelope, err := s.callAPI(ctx, client, http.MethodGet, target, token, nil, "读取电费项")
	if err != nil {
		return "", err
	}
	scene := strings.TrimSpace(rawJSONText(envelope.Sceneinfo))
	if scene == "" || strings.EqualFold(scene, "null") {
		return "", errors.New("还没有绑定宿舍房间：请先在一卡通平台绑定房间后再查询")
	}
	return scene, nil
}

// ecardLevelKeys 是电费树的四级键名，也是 sceneinfo 与请求参数的键名。
var ecardLevelKeys = []string{"campus", "building", "floor", "room"}

// walkScene 按 level=0..3 逐级取得四级完整值（含 `&` 与中文名）。
//
// 参数值必须传服务端给的完整 value（如 `3173&1307-C房间`），只传编码会 500；
// sceneinfo 里存的正是这个完整值，所以每级优先在候选中找同名项，找不到时
// 直接用 sceneinfo 的值（房间没变时两者一致）。
func (s *EcardService) walkScene(ctx context.Context, client *http.Client, token string, feeitemID int, scene map[string]string) (map[string]string, error) {
	resolved := make(map[string]string, len(ecardLevelKeys))
	for level, key := range ecardLevelKeys {
		form := url.Values{}
		form.Set("feeitemid", strconv.Itoa(feeitemID))
		form.Set("type", "select")
		form.Set("level", strconv.Itoa(level))
		for previous := 0; previous < level; previous++ {
			previousKey := ecardLevelKeys[previous]
			form.Set(previousKey, resolved[previousKey])
		}
		envelope, err := s.callAPI(
			ctx, client, http.MethodPost,
			s.baseURL()+"/feeitem/getThirdData",
			token, form, "读取房间列表",
		)
		if err != nil {
			return nil, err
		}
		wanted := strings.TrimSpace(scene[key])
		chosen := ""
		if wanted != "" {
			candidates := ecardMapNodes(envelope.MapData, "data")
			for _, candidate := range candidates {
				if strings.TrimSpace(candidate.Value) == wanted {
					chosen = candidate.Value
					break
				}
			}
			if chosen == "" {
				wantedLabel := ecardLabel(wanted)
				for _, candidate := range candidates {
					if ecardLabel(candidate.Value) == wantedLabel {
						chosen = candidate.Value
						break
					}
				}
			}
			if chosen == "" {
				chosen = wanted
			}
		}
		if chosen == "" {
			return nil, fmt.Errorf("「我的房间」缺少%s信息，请重新绑定宿舍房间", ecardKeyName(key))
		}
		resolved[key] = chosen
	}
	return resolved, nil
}

// fetchReading 发 IEC 查询并返回 showData 里的读数文本。
func (s *EcardService) fetchReading(ctx context.Context, client *http.Client, token string, feeitemID int, resolved map[string]string) (string, error) {
	form := url.Values{}
	form.Set("feeitemid", strconv.Itoa(feeitemID))
	form.Set("type", "IEC")
	form.Set("level", "4")
	for _, key := range ecardLevelKeys {
		form.Set(key, resolved[key])
	}
	envelope, err := s.callAPI(
		ctx, client, http.MethodPost,
		s.baseURL()+"/feeitem/getThirdData",
		token, form, "读取电费余额",
	)
	if err != nil {
		return "", err
	}
	return ecardShowDataText(envelope.MapData), nil
}

// ecardEnvelope 是 charge 接口的通用响应外壳。
type ecardEnvelope struct {
	Code      json.RawMessage `json:"code"`
	Message   string          `json:"message"`
	Msg       string          `json:"msg"`
	Sceneinfo json.RawMessage `json:"sceneinfo"`
	MapData   json.RawMessage `json:"map"`
}

// callAPI 发送一次 charge 接口请求并检查业务码。
func (s *EcardService) callAPI(ctx context.Context, client *http.Client, method, target, token string, form url.Values, label string) (*ecardEnvelope, error) {
	var body io.Reader
	if form != nil {
		body = strings.NewReader(form.Encode())
	}
	request, err := http.NewRequestWithContext(ctx, method, target, body)
	if err != nil {
		return nil, fmt.Errorf("构造%s请求失败：%w", label, err)
	}
	if form != nil {
		request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	}
	request.Header.Set("synjones-auth", "bearer "+token)
	request.Header.Set("Authorization", "Basic "+ecardBasicAuth)
	request.Header.Set("Accept", "application/json, text/plain, */*")
	request.Header.Set("Referer", ecardChargeReferer)
	request.Header.Set("User-Agent", desktopChromeUA)

	response, err := client.Do(request)
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return nil, errors.New("访问一卡通超时，请稍后重试")
		}
		return nil, fmt.Errorf("访问一卡通失败：%w", err)
	}
	data, err := readLimitedBody(response)
	if err != nil {
		return nil, err
	}
	if response.StatusCode == http.StatusUnauthorized {
		return nil, fmt.Errorf("%w：%s返回 401", ErrEcardSessionExpired, label)
	}
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s失败（HTTP %d）%s", label, response.StatusCode, bodySnippet(data))
	}
	var envelope ecardEnvelope
	if err := json.Unmarshal(data, &envelope); err != nil {
		return nil, fmt.Errorf("%s返回异常，请稍后重试（响应解析失败：%w）", label, err)
	}
	code := rawJSONInt(envelope.Code)
	switch {
	case code == http.StatusUnauthorized:
		return nil, fmt.Errorf("%w：%s被其他设备顶掉", ErrEcardSessionExpired, label)
	case code != 0 && code != http.StatusOK:
		message := strings.TrimSpace(envelope.Message)
		if message == "" {
			message = strings.TrimSpace(envelope.Msg)
		}
		if message == "" {
			message = "未知错误"
		}
		return nil, fmt.Errorf("%s失败：%s", label, message)
	}
	return &envelope, nil
}

// ecardNode 是电费树某一级的候选项。
type ecardNode struct {
	Name  string
	Value string
}

// ecardMapNodes 取 map.<field> 下的候选节点数组。
func ecardMapNodes(raw json.RawMessage, field string) []ecardNode {
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(raw, &payload); err != nil {
		return nil
	}
	var records []map[string]json.RawMessage
	if err := json.Unmarshal(payload[field], &records); err != nil {
		return nil
	}
	nodes := make([]ecardNode, 0, len(records))
	for _, record := range records {
		nodes = append(nodes, ecardNode{
			Name:  rawJSONText(record["name"]),
			Value: rawJSONText(record["value"]),
		})
	}
	return nodes
}

// ecardShowDataText 取 map.showData 里的读数文本（键名是中文「信息」）。
func ecardShowDataText(raw json.RawMessage) string {
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(raw, &payload); err != nil {
		return ""
	}
	var showData map[string]json.RawMessage
	if err := json.Unmarshal(payload["showData"], &showData); err != nil {
		return ""
	}
	for _, key := range []string{"信息", "info"} {
		if text := rawJSONText(showData[key]); text != "" {
			return text
		}
	}
	for _, value := range showData {
		if text := rawJSONText(value); text != "" {
			return text
		}
	}
	return ""
}

var (
	// ecardBalanceRegExp 匹配「当前房间剩余电量为447.12度」里的度数。
	ecardBalanceRegExp = regexp.MustCompile(`剩余电量\s*为?\s*(-?[0-9]+(?:\.[0-9]+)?)\s*度`)
	// ecardReadAtRegExp 匹配「抄表时间2026-11-24 14:10:44」里的时间。
	ecardReadAtRegExp = regexp.MustCompile(`抄表时间\s*([0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}:[0-9]{2})`)
)

// parseEcardShowData 从 showData 文本解析余量与抄表时间。
//
// 解析不出余额时返回 error（而不是 0）：0 度是一个合法的真实读数，
// 不能把「解析失败」伪装成「没电了」。
func parseEcardShowData(text string) (float64, string, error) {
	text = strings.TrimSpace(text)
	if text == "" {
		return 0, "", errors.New("服务端没有返回电费读数（我的房间可能已失效，请重新绑定）")
	}
	match := ecardBalanceRegExp.FindStringSubmatch(text)
	if len(match) != 2 {
		return 0, "", fmt.Errorf("无法从服务端返回中解析剩余电量：%s", ecardShortText(text))
	}
	balance, err := strconv.ParseFloat(match[1], 64)
	if err != nil {
		return 0, "", fmt.Errorf("无法从服务端返回中解析剩余电量：%s", ecardShortText(text))
	}
	readAt := ""
	if timeMatch := ecardReadAtRegExp.FindStringSubmatch(text); len(timeMatch) == 2 {
		readAt = strings.TrimSpace(timeMatch[1])
	}
	return balance, readAt, nil
}

// parseEcardScene 解析 `campus:0&南京理工大学#南京理工大学;building:...;room:...`。
//
// 返回的 value 是接口要求的完整值（`#` 前部分），`#` 后只是给前端显示的短名。
func parseEcardScene(scene string) map[string]string {
	values := map[string]string{}
	for _, segment := range strings.Split(scene, ";") {
		colon := strings.Index(segment, ":")
		if colon <= 0 {
			continue
		}
		key := strings.TrimSpace(segment[:colon])
		rest := segment[colon+1:]
		if hash := strings.Index(rest, "#"); hash >= 0 {
			rest = rest[:hash]
		}
		if value := strings.TrimSpace(rest); value != "" {
			values[key] = value
		}
	}
	return values
}

// ecardLabel 取 value 里 `&` 之后的展示名；没有 `&` 时原样返回。
func ecardLabel(value string) string {
	value = strings.TrimSpace(value)
	if index := strings.Index(value, "&"); index >= 0 {
		return strings.TrimSpace(value[index+1:])
	}
	return value
}

// ecardKeyName 把四级键名翻成中文，用于错误提示。
func ecardKeyName(key string) string {
	switch key {
	case "campus":
		return "校区"
	case "building":
		return "楼栋"
	case "floor":
		return "楼层"
	case "room":
		return "房间"
	default:
		return key
	}
}

// rewriteEcardHTTPS 把 ecard 的 https 回跳地址改写成 http。
//
// CAS 回跳的 Location 写的是 https，但 ecard 的 443 在校外不可达；
// 只改 ecard.njust.edu.cn 这一个域，其它跳转（CAS 自身）保持原样。
func rewriteEcardHTTPS(target *url.URL) *url.URL {
	if target == nil {
		return nil
	}
	if strings.EqualFold(target.Scheme, "https") && strings.EqualFold(target.Host, "ecard.njust.edu.cn") {
		rewritten := *target
		rewritten.Scheme = "http"
		return &rewritten
	}
	return target
}

// ecardShortText 把一段文本压成一行短文，用于错误信息。
func ecardShortText(text string) string {
	text = strings.Join(strings.Fields(text), " ")
	if text == "" {
		return "（空）"
	}
	runes := []rune(text)
	if len(runes) > 120 {
		text = string(runes[:120]) + "…"
	}
	return text
}
