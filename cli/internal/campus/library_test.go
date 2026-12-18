package campus

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
)

// newLibraryTestServer 起一个假 OPAC 服务，并返回 BaseURL 指向它的客户端。
// baseURL 形如 http://127.0.0.1:PORT/uopac/opac，与真实站点路径结构一致。
func newLibraryTestServer(
	t *testing.T,
	handler func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string),
) (*httptest.Server, *LibraryService) {
	t.Helper()
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handler(t, w, r, server.URL+"/uopac/opac")
	}))
	t.Cleanup(server.Close)
	service := NewLibraryService()
	service.BaseURL = server.URL + "/uopac/opac"
	return server, service
}

func writeLibraryJSON(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

func TestNewLibraryServiceDefaults(t *testing.T) {
	service := NewLibraryService()
	if service.BaseURL != DefaultLibraryBaseURL {
		t.Fatalf("BaseURL = %q, want %q", service.BaseURL, DefaultLibraryBaseURL)
	}
	if service.HTTP == nil {
		t.Fatal("HTTP 客户端不应为 nil")
	}
	if service.HTTP.Timeout <= 0 {
		t.Fatalf("HTTP 超时应为正数，得到 %v", service.HTTP.Timeout)
	}
}

func TestLibrarySearchSuccess(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		if r.Method != http.MethodPost {
			t.Errorf("method = %s, want POST", r.Method)
		}
		if r.URL.Path != "/uopac/opac/ajax_search_adv.php" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got := r.Header.Get("Content-Type"); got != "application/json" {
			t.Errorf("Content-Type = %q", got)
		}
		if got, want := r.Header.Get("Referer"), baseURL+"/search_adv.php"; got != want {
			t.Errorf("Referer = %q, want %q", got, want)
		}
		if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
			t.Errorf("User-Agent 应伪装成桌面 Chrome，得到 %q", r.Header.Get("User-Agent"))
		}
		var request librarySearchRequest
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
			t.Errorf("请求体不是合法 JSON：%v", err)
			return
		}
		if len(request.SearchWords) != 1 || len(request.SearchWords[0].FieldList) != 1 {
			t.Errorf("searchWords 结构不对：%+v", request.SearchWords)
			return
		}
		field := request.SearchWords[0].FieldList[0]
		if field.FieldCode != "02" || field.FieldValue != "数据结构" {
			t.Errorf("检索字段 = %+v", field)
		}
		if request.SortField != "relevance" || request.SortType != "desc" {
			t.Errorf("排序 = %s/%s", request.SortField, request.SortType)
		}
		if request.PageSize != 20 || request.PageCount != 2 {
			t.Errorf("分页 = pageSize %d / pageCount %d", request.PageSize, request.PageCount)
		}
		if request.Locale != "zh_CN" || !request.First {
			t.Errorf("locale = %q, first = %v", request.Locale, request.First)
		}
		if request.Filters == nil || request.UnionFilters == nil || request.Limiter == nil {
			t.Errorf("filters/unionFilters/limiter 必须是空数组，不能是 null")
		}
		writeLibraryJSON(t, w, `{
			"total": 2781,
			"cost": 0.213,
			"content": [
				{
					"title": "数据结构导论",
					"author": "《数据结构导论》编写组组编",
					"publisher": "哈尔滨工程大学出版社",
					"pubYear": "2018",
					"isbn": "978-7-5661-2011-3",
					"callNo": "TP311.12/503",
					"docTypeName": "中文图书",
					"marcRecNo": "41516a346c5a6a6366623653716834444b2f4e626a513d3d",
					"num": 1
				},
				{
					"title": "算法导论",
					"author": "Cormen",
					"publisher": "机械工业出版社",
					"pubYear": "2013",
					"isbn": "978-7-111-40701-0",
					"callNo": "TP301.6/214",
					"docTypeName": "中文图书",
					"marcRecNo": "abc+def==",
					"num": 3
				}
			]
		}`)
	})

	books, total, err := service.Search(context.Background(), "  数据结构 ", "title", 2)
	if err != nil {
		t.Fatalf("Search 失败：%v", err)
	}
	if total != 2781 {
		t.Fatalf("total = %d, want 2781", total)
	}
	if len(books) != 2 {
		t.Fatalf("len(books) = %d, want 2", len(books))
	}
	want := LibraryBook{
		Title:     "数据结构导论",
		Author:    "《数据结构导论》编写组组编",
		Publisher: "哈尔滨工程大学出版社",
		PubYear:   "2018",
		ISBN:      "978-7-5661-2011-3",
		CallNo:    "TP311.12/503",
		DocType:   "中文图书",
		Copies:    1,
		MarcRecNo: "41516a346c5a6a6366623653716834444b2f4e626a513d3d",
	}
	if !reflect.DeepEqual(books[0], want) {
		t.Fatalf("books[0] = %+v, want %+v", books[0], want)
	}
	if books[1].Copies != 3 || books[1].MarcRecNo != "abc+def==" {
		t.Fatalf("books[1] = %+v", books[1])
	}
}

func TestLibrarySearchFieldCodes(t *testing.T) {
	cases := map[string]string{
		"":          "",
		"title":     "02",
		"author":    "03",
		"keyword":   "04",
		"isbn":      "05",
		"callno":    "08",
		"publisher": "09",
	}
	for field, wantCode := range cases {
		t.Run("field="+field, func(t *testing.T) {
			_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
				var request librarySearchRequest
				if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
					t.Errorf("请求体不是合法 JSON：%v", err)
					return
				}
				got := request.SearchWords[0].FieldList[0].FieldCode
				if got != wantCode {
					t.Errorf("fieldCode = %q, want %q", got, wantCode)
				}
				writeLibraryJSON(t, w, `{"total":0,"content":[]}`)
			})
			if _, _, err := service.Search(context.Background(), "数据结构", field, 1); err != nil {
				t.Fatalf("Search 失败：%v", err)
			}
		})
	}
}

func TestLibrarySearchUnknownField(t *testing.T) {
	// BaseURL 指向不可用地址：字段校验失败时不应发请求，否则会因网络错误误判。
	service := NewLibraryService()
	service.BaseURL = "http://127.0.0.1:1/uopac/opac"
	_, _, err := service.Search(context.Background(), "数据结构", "subject", 1)
	if err == nil || !strings.Contains(err.Error(), "不支持的图书馆检索字段") {
		t.Fatalf("err = %v, want 不支持的字段错误", err)
	}
}

func TestLibrarySearchEmptyKeyword(t *testing.T) {
	service := NewLibraryService()
	service.BaseURL = "http://127.0.0.1:1/uopac/opac" // 不应被访问
	books, total, err := service.Search(context.Background(), "   ", "", 1)
	if err != nil {
		t.Fatalf("空关键词不应报错：%v", err)
	}
	if total != 0 || len(books) != 0 {
		t.Fatalf("total = %d, len(books) = %d", total, len(books))
	}
	if books == nil {
		t.Fatal("空结果应为非 nil 切片，便于 JSON 输出 []")
	}
}

func TestLibrarySearchBusinessError(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		// 实测故障：HTTP 仍是 200，错误只在 JSON 里。
		writeLibraryJSON(t, w, `{"err":true,"errMsg":"检索失败，this IndexWriter is closed"}`)
	})
	_, _, err := service.Search(context.Background(), "数据结构", "", 1)
	if err == nil {
		t.Fatal("err = nil, want 业务错误")
	}
	if !strings.Contains(err.Error(), "this IndexWriter is closed") {
		t.Fatalf("错误应保留服务端原文，得到：%v", err)
	}
	if !strings.Contains(err.Error(), "图书馆检索失败") {
		t.Fatalf("错误应带上下文前缀，得到：%v", err)
	}
}

func TestLibrarySearchEmptyBody(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusOK)
	})
	_, _, err := service.Search(context.Background(), "数据结构", "", 1)
	if err == nil || !strings.Contains(err.Error(), "没有返回内容") {
		t.Fatalf("err = %v, want 空响应错误", err)
	}
}

func TestLibrarySearchHTTPError(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		http.Error(w, "boom", http.StatusBadGateway)
	})
	_, _, err := service.Search(context.Background(), "数据结构", "", 1)
	if err == nil || !strings.Contains(err.Error(), "HTTP 502") {
		t.Fatalf("err = %v, want HTTP 502 错误", err)
	}
}

func TestLibrarySearchMalformedJSON(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLibraryJSON(t, w, `{oops`)
	})
	_, _, err := service.Search(context.Background(), "数据结构", "", 1)
	if err == nil || !strings.Contains(err.Error(), "解析失败") {
		t.Fatalf("err = %v, want 解析失败错误", err)
	}
}

func TestLibrarySearchEmptyResult(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLibraryJSON(t, w, `{"total":0,"content":[]}`)
	})
	books, total, err := service.Search(context.Background(), "不存在的书", "", 1)
	if err != nil {
		t.Fatalf("Search 失败：%v", err)
	}
	if total != 0 || len(books) != 0 {
		t.Fatalf("total = %d, len(books) = %d", total, len(books))
	}
	encoded, err := json.Marshal(books)
	if err != nil {
		t.Fatalf("序列化失败：%v", err)
	}
	if string(encoded) != "[]" {
		t.Fatalf("空结果应序列化为 []，得到 %s", encoded)
	}
}

func TestLibrarySearchFlexibleJSONScalars(t *testing.T) {
	// 服务端是 PHP：total / num 可能是字符串，pubYear 可能是数字。
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLibraryJSON(t, w, `{
			"total": "3000",
			"content": [
				{"title":"测试书","pubYear":2018,"num":"2","marcRecNo":12345}
			]
		}`)
	})
	books, total, err := service.Search(context.Background(), "测试", "", 1)
	if err != nil {
		t.Fatalf("Search 失败：%v", err)
	}
	if total != 3000 {
		t.Fatalf("total = %d, want 3000", total)
	}
	if len(books) != 1 {
		t.Fatalf("len(books) = %d", len(books))
	}
	book := books[0]
	if book.PubYear != "2018" || book.Copies != 2 || book.MarcRecNo != "12345" {
		t.Fatalf("book = %+v", book)
	}
}

func TestLibraryHoldingsSuccess(t *testing.T) {
	// marcRecNo 原样拼进 query（含 `+`），不能编码成 %2B。
	const marcRecNo = "41516a346c5a6a6366623653716834444b2f4e626a5+3d3d"
	html := `<table width="100%" class="table" id="item">
		<tr class="greytext1">
			<td>索书号</td><td>条码号</td><td>年卷期</td><td>校区—馆藏地</td><td>书刊状态</td>
		</tr>
		<tr class="whitetext">
			<td>TP301.6/214</td><td>1659660</td><td>&nbsp;-</td>
			<td>南京校区—自科短期借阅室（703室）</td><td>可借</td>
		</tr>
		<tr class="whitetext">
			<td>TP301.6/215</td><td>1659661</td><td>2026,no.1</td>
			<td>江阴校区—图书阅览室（101室）</td><td>阅览</td>
		</tr>
	</table>`
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		if r.Method != http.MethodGet {
			t.Errorf("method = %s, want GET", r.Method)
		}
		if r.URL.Path != "/uopac/opac/ajax_item.php" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got, want := r.URL.RawQuery, "marc_no="+marcRecNo; got != want {
			t.Errorf("RawQuery = %q, want %q（marc_no 必须原样拼接）", got, want)
		}
		if got, want := r.Header.Get("Referer"), baseURL+"/search_adv.php"; got != want {
			t.Errorf("Referer = %q, want %q", got, want)
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		if _, err := w.Write([]byte(html)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})

	holdings, err := service.Holdings(context.Background(), marcRecNo)
	if err != nil {
		t.Fatalf("Holdings 失败：%v", err)
	}
	want := []LibraryHolding{
		{
			CallNo:    "TP301.6/214",
			Barcode:   "1659660",
			Volume:    "-",
			Campus:    "南京校区",
			Room:      "自科短期借阅室（703室）",
			Status:    "可借",
			Available: true,
		},
		{
			CallNo:    "TP301.6/215",
			Barcode:   "1659661",
			Volume:    "2026,no.1",
			Campus:    "江阴校区",
			Room:      "图书阅览室（101室）",
			Status:    "阅览",
			Available: false,
		},
	}
	if !reflect.DeepEqual(holdings, want) {
		t.Fatalf("holdings = %+v, want %+v", holdings, want)
	}
}

func TestLibraryHoldingsFirstTableFallback(t *testing.T) {
	html := `<html><body><table>
		<tr><td>索书号</td><td>条码号</td><td>年卷期</td><td>校区—馆藏地</td><td>书刊状态</td></tr>
		<tr><td>I247.5/1</td><td>9001</td><td>-</td><td>南京校区—借阅室</td><td>借出</td></tr>
	</table></body></html>`
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		if _, err := w.Write([]byte(html)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	holdings, err := service.Holdings(context.Background(), "abc")
	if err != nil {
		t.Fatalf("Holdings 失败：%v", err)
	}
	if len(holdings) != 1 || holdings[0].Status != "借出" || holdings[0].Available {
		t.Fatalf("holdings = %+v", holdings)
	}
}

func TestLibraryHoldingsHeaderOnly(t *testing.T) {
	html := `<table id="item">
		<tr><td>索书号</td><td>条码号</td><td>年卷期</td><td>校区—馆藏地</td><td>书刊状态</td></tr>
	</table>`
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		if _, err := w.Write([]byte(html)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	holdings, err := service.Holdings(context.Background(), "abc")
	if err != nil {
		t.Fatalf("Holdings 失败：%v", err)
	}
	if len(holdings) != 0 {
		t.Fatalf("只有表头时应返回空馆藏，得到 %+v", holdings)
	}
	if holdings == nil {
		t.Fatal("空馆藏应为非 nil 切片")
	}
}

func TestLibraryHoldingsNoTable(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		if _, err := w.Write([]byte(`<html><body>没有馆藏</body></html>`)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	holdings, err := service.Holdings(context.Background(), "abc")
	if err != nil {
		t.Fatalf("Holdings 失败：%v", err)
	}
	if len(holdings) != 0 {
		t.Fatalf("holdings = %+v", holdings)
	}
}

func TestLibraryHoldingsHTTPError(t *testing.T) {
	_, service := newLibraryTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		http.Error(w, "boom", http.StatusInternalServerError)
	})
	_, err := service.Holdings(context.Background(), "abc")
	if err == nil || !strings.Contains(err.Error(), "HTTP 500") {
		t.Fatalf("err = %v, want HTTP 500 错误", err)
	}
}

func TestLibraryHoldingsEmptyMarcNo(t *testing.T) {
	service := NewLibraryService()
	service.BaseURL = "http://127.0.0.1:1/uopac/opac" // 不应被访问
	holdings, err := service.Holdings(context.Background(), "  ")
	if err != nil {
		t.Fatalf("空 marcRecNo 不应报错：%v", err)
	}
	if len(holdings) != 0 {
		t.Fatalf("holdings = %+v", holdings)
	}
}
