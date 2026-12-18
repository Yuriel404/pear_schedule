// Package campus 提供校园服务的只读客户端：图书馆 OPAC 检索/馆藏与江阴宿舍电费（yff）。
//
// 接口契约与全部实测结论见 docs/图书馆接口.md 与 docs/宿舍电费yff接口探测.md。
// 本包只发查询请求，不缓存数据、不下单、不轮询；错误一律用带中文说明的普通
// error 返回，由调用方决定退出码与提示。
package campus

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"
)

const (
	// DefaultLibraryBaseURL 是图书馆 OPAC 的默认基地址。
	//
	// 站点是 http（非 https），且只在内网/校园网可访问；外网需要 VPN。
	DefaultLibraryBaseURL = "http://202.119.83.14:8080/uopac/opac"

	// DefaultYFFBaseURL 是江阴校区宿舍电费系统（yff）的默认基地址。
	DefaultYFFBaseURL = "https://yff.njust.edu.cn"
)

// desktopChromeUA 是访问学校系统时统一使用的桌面 Chrome UA。
//
// 学校系统会按 UA 做浏览器校验，桌面 Chrome 的 UA 冻结格式最稳妥；
// 与 App 侧 `AppUserAgent.desktop` 的基础串保持一致。
const desktopChromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
	"(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"

// libraryPageSize 是检索的每页条数：服务端实测 2~20 都正常，固定 20 与网页一致。
const libraryPageSize = 20

// libraryFieldCodes 是 CLI 字段名到 OPAC 检索字段码的映射。
//
// 注意：「任意词」的 fieldCode 是**空串**。实测传 "any" 服务端会返回空响应，
// 所以这里只接受空串，不做任何「宽松」转换。
var libraryFieldCodes = map[string]string{
	"":          "",
	"title":     "02",
	"author":    "03",
	"keyword":   "04",
	"isbn":      "05",
	"callno":    "08",
	"publisher": "09",
}

// LibraryBook 是一条书目检索结果，字段与 ajax_search_adv.php 响应 content[] 对应。
//
// 缺字段一律给零值，调用方不必判空。
type LibraryBook struct {
	Title     string `json:"title"`
	Author    string `json:"author"`
	Publisher string `json:"publisher"`
	PubYear   string `json:"pubYear"`
	ISBN      string `json:"isbn"`
	CallNo    string `json:"callNo"`
	DocType   string `json:"docType"`
	Copies    int    `json:"copies"`
	// MarcRecNo 是查馆藏用的书目记录号：原样拼进 marc_no，不要做 URL 编码。
	MarcRecNo string `json:"marcRecNo,omitempty"`
	// Degraded 标记结果是否来自降级通道（openlink.php）。本客户端遇到服务端
	// 业务错误会直接返回 error，不会自动降级，因此恒为 false；保留该字段
	// 是为了与 App 侧的输出结构保持一致。
	Degraded bool `json:"degraded,omitempty"`
}

// LibraryHolding 是一条馆藏（一本书的一个复本）。
//
// 来自 ajax_item.php 的 HTML 表格，列固定为
// 索书号 / 条码号 / 年卷期 / 校区—馆藏地 / 书刊状态。
type LibraryHolding struct {
	CallNo  string `json:"callNo"`
	Barcode string `json:"barcode"`
	// Volume 是年卷期：图书通常是 "-"，期刊才有值。
	Volume string `json:"volume"`
	// Campus 是「校区—馆藏地」里破折号前的校区，如「南京校区」。
	Campus string `json:"campus"`
	// Room 是破折号后的馆藏地，如「自科短期借阅室（703室）」。
	Room string `json:"room"`
	// Status 是书刊状态原文：可借 / 借出 / 阅览。
	Status string `json:"status"`
	// Available 表示能不能借出去：阅览室的「阅览」不算可借。
	Available bool `json:"available"`
}

// LibraryService 是图书馆 OPAC 的检索与馆藏客户端。
type LibraryService struct {
	// HTTP 可注入自定义客户端（测试或代理）；为零值时使用 http.DefaultClient。
	HTTP *http.Client
	// BaseURL 是 OPAC 基地址，末尾有无 `/` 都可以；为空时用默认地址。
	BaseURL string
}

// NewLibraryService 创建默认配置的图书馆客户端。
func NewLibraryService() *LibraryService {
	return &LibraryService{
		HTTP:    &http.Client{Timeout: 30 * time.Second},
		BaseURL: DefaultLibraryBaseURL,
	}
}

// baseURL 返回去掉末尾 `/` 的基地址；空值回退到默认地址。
func (s *LibraryService) baseURL() string {
	base := strings.TrimSpace(s.BaseURL)
	if base == "" {
		base = DefaultLibraryBaseURL
	}
	return strings.TrimRight(base, "/")
}

// httpClient 返回注入的客户端，未注入时用默认客户端。
func (s *LibraryService) httpClient() *http.Client {
	if s.HTTP != nil {
		return s.HTTP
	}
	return http.DefaultClient
}

// do 发请求并读回响应体（不含状态码判断，由各接口给出自己的错误文案）。
func (s *LibraryService) do(ctx context.Context, req *http.Request) (*http.Response, []byte, error) {
	req.Header.Set("User-Agent", desktopChromeUA)
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	if req.Header.Get("Referer") == "" {
		req.Header.Set("Referer", s.baseURL()+"/search_adv.php")
	}
	resp, err := s.httpClient().Do(req)
	if err != nil {
		return nil, nil, fmt.Errorf("请求图书馆失败：%w", err)
	}
	defer resp.Body.Close() //nolint:errcheck // 只读响应，关闭错误无意义
	body, err := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
	if err != nil {
		return nil, nil, fmt.Errorf("读取图书馆响应失败：%w", err)
	}
	return resp, body, nil
}

// Search 按关键词检索书目；field 取值 ""（任意词）/ title / author / keyword /
// isbn / callno / publisher，page 从 1 开始。返回当前页结果与命中总数。
//
// 服务端业务错误（HTTP 200 + `{"err":true,...}`，实测 2026-11-17 起检索索引
// 故障会这样）会作为 error 返回并保留服务端原文，绝不伪装成「0 条命中」。
func (s *LibraryService) Search(ctx context.Context, keyword, field string, page int) ([]LibraryBook, int, error) {
	keyword = strings.TrimSpace(keyword)
	if keyword == "" {
		return []LibraryBook{}, 0, nil
	}
	code, ok := libraryFieldCodes[strings.ToLower(strings.TrimSpace(field))]
	if !ok {
		return nil, 0, fmt.Errorf(
			"不支持的图书馆检索字段 %q（可用：空串表示任意词 / title / author / keyword / isbn / callno / publisher）",
			field,
		)
	}
	if page < 1 {
		page = 1
	}
	// 请求体字段与网页端完全一致；filters / unionFilters / limiter 必须是 []，
	// 传 null 或缺失都可能得到空响应。
	request := librarySearchRequest{
		SearchWords: []librarySearchWord{{
			FieldList: []librarySearchField{{FieldCode: code, FieldValue: keyword}},
		}},
		Filters:      []any{},
		UnionFilters: []any{},
		Limiter:      []any{},
		SortField:    "relevance",
		SortType:     "desc",
		PageSize:     libraryPageSize,
		PageCount:    page,
		Locale:       "zh_CN",
		First:        true,
	}
	payload, err := json.Marshal(request)
	if err != nil {
		return nil, 0, fmt.Errorf("构造图书馆检索请求失败：%w", err)
	}
	target := s.baseURL() + "/ajax_search_adv.php"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, bytes.NewReader(payload))
	if err != nil {
		return nil, 0, fmt.Errorf("构造图书馆检索请求失败：%w", err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Referer", s.baseURL()+"/search_adv.php")

	resp, body, err := s.do(ctx, req)
	if err != nil {
		return nil, 0, err
	}
	if resp.StatusCode != http.StatusOK {
		return nil, 0, fmt.Errorf("图书馆检索失败（HTTP %d）", resp.StatusCode)
	}
	if len(bytes.TrimSpace(body)) == 0 {
		// 服务端对不认识的参数组合就是「200 + 空响应」，不报错也不解释。
		return nil, 0, errors.New("图书馆检索没有返回内容，请稍后重试")
	}
	var result librarySearchResponse
	if err := json.Unmarshal(body, &result); err != nil {
		return nil, 0, fmt.Errorf("图书馆检索响应解析失败：%w", err)
	}
	if result.Err {
		message := strings.TrimSpace(result.ErrMsg)
		if message == "" {
			message = "服务端返回了错误"
		}
		return nil, 0, fmt.Errorf("图书馆检索失败：%s", message)
	}
	books := make([]LibraryBook, 0, len(result.Content))
	for _, rawItem := range result.Content {
		var item map[string]json.RawMessage
		if err := json.Unmarshal(rawItem, &item); err != nil {
			continue // 单条结构异常不该让整页结果消失
		}
		books = append(books, LibraryBook{
			Title:     rawJSONText(item["title"]),
			Author:    rawJSONText(item["author"]),
			Publisher: rawJSONText(item["publisher"]),
			PubYear:   rawJSONText(item["pubYear"]),
			ISBN:      rawJSONText(item["isbn"]),
			CallNo:    rawJSONText(item["callNo"]),
			DocType:   rawJSONText(item["docTypeName"]),
			Copies:    rawJSONInt(item["num"]),
			MarcRecNo: rawJSONText(item["marcRecNo"]),
		})
	}
	total := rawJSONInt(result.Total)
	if total == 0 && len(books) > 0 {
		// total 偶尔缺失/非数字；有结果时至少不能报 0 条。
		total = len(books)
	}
	return books, total, nil
}

// Holdings 查询某本书的馆藏（哪个校区、哪个阅览室、能不能借）。
//
// marcRecNo 原样拼进 query，**不做 URL 编码**：它可能含 `+`，编码成 `%2B`
// 反而会返回空表。空 marcRecNo 直接返回空结果，不发请求。
func (s *LibraryService) Holdings(ctx context.Context, marcRecNo string) ([]LibraryHolding, error) {
	marcRecNo = strings.TrimSpace(marcRecNo)
	if marcRecNo == "" {
		return []LibraryHolding{}, nil
	}
	// 注意这里用字符串拼接而不是 url.Values：marc_no 必须保持原样。
	target := s.baseURL() + "/ajax_item.php?marc_no=" + marcRecNo
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, fmt.Errorf("构造馆藏查询请求失败：%w", err)
	}
	resp, body, err := s.do(ctx, req)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("馆藏查询失败（HTTP %d）", resp.StatusCode)
	}
	holdings, err := parseLibraryHoldings(body)
	if err != nil {
		return nil, err
	}
	return holdings, nil
}

// parseLibraryHoldings 解析 ajax_item.php 返回的 HTML 表格片段。
//
// 优先取 id="item" 的表格，取不到再退第一个 table；行内 td 至少 5 个，
// 首列是「索书号」的表头行跳过。没有表格或只有表头时返回空结果。
func parseLibraryHoldings(body []byte) ([]LibraryHolding, error) {
	document, err := parseHTMLDocument(body)
	if err != nil {
		return nil, fmt.Errorf("馆藏结果解析失败：%w", err)
	}
	table := findHTMLByID(document, "item")
	if table == nil {
		table = findFirstHTMLTag(document, "table")
	}
	if table == nil {
		return []LibraryHolding{}, nil
	}
	holdings := make([]LibraryHolding, 0, 8)
	for _, row := range findHTMLTags(table, "tr") {
		cells := make([]*html.Node, 0, 8)
		for _, child := range htmlChildElements(row) {
			if child.Data == "td" || child.Data == "th" {
				cells = append(cells, child)
			}
		}
		if len(cells) < 5 {
			continue
		}
		callNo := cleanHTMLText(htmlText(cells[0]))
		// 表头行：首列是「索书号」。
		if callNo == "" || callNo == "索书号" {
			continue
		}
		location := cleanHTMLText(htmlText(cells[3]))
		campus, room := splitHoldingLocation(location)
		status := cleanHTMLText(htmlText(cells[4]))
		holdings = append(holdings, LibraryHolding{
			CallNo:    callNo,
			Barcode:   cleanHTMLText(htmlText(cells[1])),
			Volume:    cleanHTMLText(htmlText(cells[2])),
			Campus:    campus,
			Room:      room,
			Status:    status,
			Available: strings.Contains(status, "可借"),
		})
	}
	return holdings, nil
}

// splitHoldingLocation 把「南京校区—自科图书阅览室（504室）」拆成校区与馆藏地。
//
// 没有分隔符时按 App 侧规则返回空校区 + 原馆藏地。
func splitHoldingLocation(location string) (campus, room string) {
	for _, separator := range []string{"—", "–", "－"} {
		if index := strings.Index(location, separator); index > 0 {
			return strings.TrimSpace(location[:index]),
				strings.TrimSpace(location[index+len(separator):])
		}
	}
	return "", location
}

// librarySearchRequest 是 ajax_search_adv.php 的请求体（字段全部必填）。
type librarySearchRequest struct {
	SearchWords  []librarySearchWord `json:"searchWords"`
	Filters      []any               `json:"filters"`
	UnionFilters []any               `json:"unionFilters"`
	Limiter      []any               `json:"limiter"`
	SortField    string              `json:"sortField"`
	SortType     string              `json:"sortType"`
	PageSize     int                 `json:"pageSize"`
	PageCount    int                 `json:"pageCount"`
	Locale       string              `json:"locale"`
	First        bool                `json:"first"`
}

type librarySearchWord struct {
	FieldList []librarySearchField `json:"fieldList"`
}

type librarySearchField struct {
	FieldCode  string `json:"fieldCode"`
	FieldValue string `json:"fieldValue"`
}

// librarySearchResponse 是 ajax_search_adv.php 的响应。
//
// 字段用 RawMessage：服务端是 PHP，个别字段可能是数字或缺失，
// 不能因为一个 pubYear 是数字就让整页解析失败。
type librarySearchResponse struct {
	Err     bool              `json:"err"`
	ErrMsg  string            `json:"errMsg"`
	Total   json.RawMessage   `json:"total"`
	Content []json.RawMessage `json:"content"`
}

// rawJSONText 把任意 JSON 标量转成去空白后的文本；null/缺失返回空串。
func rawJSONText(raw json.RawMessage) string {
	raw = bytes.TrimSpace(raw)
	if len(raw) == 0 || bytes.Equal(raw, []byte("null")) {
		return ""
	}
	var text string
	if err := json.Unmarshal(raw, &text); err == nil {
		return strings.TrimSpace(text)
	}
	// 数字/布尔等非字符串标量：去掉外层引号后原样当文本。
	return strings.TrimSpace(strings.Trim(string(raw), `"`))
}

// rawJSONInt 把 JSON 数字或数字字符串转成 int；解析失败返回 0。
func rawJSONInt(raw json.RawMessage) int {
	text := rawJSONText(raw)
	if text == "" {
		return 0
	}
	if value, err := strconv.Atoi(text); err == nil {
		return value
	}
	if value, err := strconv.ParseFloat(text, 64); err == nil {
		return int(value)
	}
	return 0
}
