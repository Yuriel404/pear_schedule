package campus

import (
	"context"
	"errors"
	"net/http"
	"net/http/cookiejar"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

// newLostFoundTestServer 起一个假 swzlxt 服务，并返回 BaseURL 指向它的客户端。
func newLostFoundTestServer(
	t *testing.T,
	handler func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string),
) (*httptest.Server, *LostFoundService) {
	t.Helper()
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handler(t, w, r, server.URL)
	}))
	t.Cleanup(server.Close)
	service := NewLostFoundService()
	service.BaseURL = server.URL
	return server, service
}

// writeLostFoundJSON 写一段 JSON 假响应。
func writeLostFoundJSON(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

// newTestCookieJar 创建测试用 CookieJar。
func newTestCookieJar(t *testing.T) http.CookieJar {
	t.Helper()
	jar, err := cookiejar.New(nil)
	if err != nil {
		t.Fatalf("创建 CookieJar 失败：%v", err)
	}
	return jar
}

// seedCASTGC 往 jar 里放一张统一身份认证的 CASTGC。
func seedCASTGC(t *testing.T, jar http.CookieJar, idsBase string) {
	t.Helper()
	parsed, err := url.Parse(idsBase)
	if err != nil {
		t.Fatalf("统一身份认证地址无效：%v", err)
	}
	jar.SetCookies(parsed, []*http.Cookie{{
		Name:  "CASTGC",
		Value: "TGT-test",
		Path:  parsed.Path,
	}})
}

// cookieValue 取 jar 里发给某个地址的指定 Cookie 值；没有时返回空串。
func cookieValue(jar http.CookieJar, target, name string) string {
	parsed, err := url.Parse(target)
	if err != nil {
		return ""
	}
	for _, cookie := range jar.Cookies(parsed) {
		if cookie.Name == name {
			return cookie.Value
		}
	}
	return ""
}

func TestNewLostFoundServiceDefaults(t *testing.T) {
	service := NewLostFoundService()
	if service.BaseURL != DefaultLostFoundBaseURL {
		t.Fatalf("BaseURL = %q, want %q", service.BaseURL, DefaultLostFoundBaseURL)
	}
	if service.HTTP == nil {
		t.Fatal("HTTP 客户端不应为 nil")
	}
	if service.HTTP.Timeout != lostFoundTimeout {
		t.Fatalf("HTTP 超时 = %v, want %v", service.HTTP.Timeout, lostFoundTimeout)
	}
}

func TestLostFoundListSuccess(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		if r.Method != http.MethodGet {
			t.Errorf("method = %s, want GET", r.Method)
		}
		if r.URL.Path != "/api/getLostAndFoundPagiNation.do" {
			t.Errorf("path = %s", r.URL.Path)
		}
		query := r.URL.Query()
		if got := query.Get("type"); got != "zl" {
			t.Errorf("type = %q, want zl", got)
		}
		if got := query.Get("itemType"); got != "all" {
			t.Errorf("itemType = %q, want all", got)
		}
		if got := query.Get("pageNumber"); got != "1" {
			t.Errorf("pageNumber = %q, want 1", got)
		}
		if got := query.Get("pageSize"); got != "10" {
			t.Errorf("pageSize = %q, want 10（默认值）", got)
		}
		if _, ok := query["searchText"]; !ok {
			t.Error("缺少 searchText 参数（空值也要带）")
		}
		if got := r.Header.Get("Accept"); got != "application/json, text/plain, */*" {
			t.Errorf("Accept = %q", got)
		}
		if got := r.Header.Get("X-Requested-With"); got != "XMLHttpRequest" {
			t.Errorf("X-Requested-With = %q", got)
		}
		if got, want := r.Header.Get("Referer"), baseURL+"/mobile/lostFound/index.html"; got != want {
			t.Errorf("Referer = %q, want %q", got, want)
		}
		if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
			t.Errorf("User-Agent 应伪装成桌面 Chrome，得到 %q", r.Header.Get("User-Agent"))
		}
		writeLostFoundJSON(t, w, `{"total":2,"items":[
			{"WID":"wid-1","BT":"学生证丢失","WPMS":"研究生证","FBSJ":"2026-08-25 22:55:07",
			 "WPLX":"WP_XSZ","WPLX_DISPLAY":"学生证","LXFS":"86-13900000000",
			 "LXFSLX":"LXFS_SJ","LXFSLX_DISPLAY":"手机","LQDD":"线下联系自取",
			 "ZT":"ON","DJRGH":"923101234568","WPZP":null},
			{"WID":"wid-2","BT":"寻钥匙","WPMS":"一串钥匙","FBSJ":"2026-09-01 10:00:00",
			 "WPLX":"WP_QT","LXFS":"13800000000","LXFSLX":"LXFS_SJ",
			 "LQDD":"","ZT":"on","DJRGH":"923101234567","WPZP":"image-token-2"}
		]}`)
	})

	items, total, err := service.List(context.Background(), "zl", "all", 1, 0)
	if err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if total != 2 {
		t.Fatalf("total = %d, want 2", total)
	}
	if len(items) != 2 {
		t.Fatalf("len(items) = %d, want 2", len(items))
	}
	first := items[0]
	if first.ID != "wid-1" || first.Title != "学生证丢失" || first.Description != "研究生证" {
		t.Errorf("首条记录映射不对：%+v", first)
	}
	if first.PublishTime != "2026-08-25 22:55:07" {
		t.Errorf("PublishTime = %q", first.PublishTime)
	}
	if first.Category != "学生证" {
		t.Errorf("Category = %q, want 显示名「学生证」", first.Category)
	}
	if first.Contact != "86-13900000000" || first.ContactType != "手机" {
		t.Errorf("联系方式映射不对：%+v", first)
	}
	if first.Place != "线下联系自取" || first.OwnerID != "923101234568" {
		t.Errorf("地点/发布人映射不对：%+v", first)
	}
	if first.Status != "ON" {
		t.Errorf("Status = %q", first.Status)
	}
	if first.ImageURL != "" {
		t.Errorf("WPZP 为 null 时 ImageURL 应为空，得到 %q", first.ImageURL)
	}
	second := items[1]
	if second.Category != "WP_QT" {
		t.Errorf("没有 WPLX_DISPLAY 时应退回代码，得到 Category=%q", second.Category)
	}
	if second.Status != "ON" {
		t.Errorf("ZT 应统一大写，得到 %q", second.Status)
	}
	if second.ImageURL != "image-token-2" {
		t.Errorf("ImageURL = %q, want image-token-2", second.ImageURL)
	}
}

func TestLostFoundListFiltersAndDefaults(t *testing.T) {
	var calls int
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		calls++
		query := r.URL.Query()
		switch calls {
		case 1:
			if got := query.Get("type"); got != "xw" {
				t.Errorf("type = %q, want xw", got)
			}
			if got := query.Get("itemType"); got != "WP_QT" {
				t.Errorf("itemType = %q, want WP_QT", got)
			}
			if got := query.Get("pageNumber"); got != "2" {
				t.Errorf("pageNumber = %q, want 2", got)
			}
			if got := query.Get("pageSize"); got != "20" {
				t.Errorf("pageSize = %q, want 20", got)
			}
		case 2:
			// 传入空白 kind/空 category/0 页时归一成默认值。
			if got := query.Get("type"); got != "zl" {
				t.Errorf("type = %q, want zl（去除首尾空格并小写）", got)
			}
			if got := query.Get("itemType"); got != "all" {
				t.Errorf("itemType = %q, want all", got)
			}
			if got := query.Get("pageNumber"); got != "1" {
				t.Errorf("pageNumber = %q, want 1", got)
			}
			if got := query.Get("pageSize"); got != "10" {
				t.Errorf("pageSize = %q, want 10", got)
			}
		default:
			t.Errorf("多余的请求：%s", r.URL)
		}
		writeLostFoundJSON(t, w, `{"total":0,"items":[]}`)
	})

	if _, _, err := service.List(context.Background(), "xw", "WP_QT", 2, 20); err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if _, _, err := service.List(context.Background(), " ZL ", "", 0, 0); err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if calls != 2 {
		t.Fatalf("请求次数 = %d, want 2", calls)
	}
}

func TestLostFoundListInvalidKind(t *testing.T) {
	var calls int
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		calls++
		writeLostFoundJSON(t, w, `{"total":0,"items":[]}`)
	})
	if _, _, err := service.List(context.Background(), "sw", "all", 1, 10); err == nil {
		t.Fatal("非法 kind 应返回错误")
	}
	if calls != 0 {
		t.Fatalf("参数校验失败时不应发请求，实际 %d 次", calls)
	}
}

func TestLostFoundListEmpty(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLostFoundJSON(t, w, `{"total":0,"items":[]}`)
	})
	items, total, err := service.List(context.Background(), "zl", "all", 1, 10)
	if err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if total != 0 || len(items) != 0 {
		t.Fatalf("空结果异常：total=%d len=%d", total, len(items))
	}
	if items == nil {
		t.Fatal("空结果应返回空切片而不是 nil，便于 JSON 输出成 []")
	}
}

func TestLostFoundListLoginRedirect(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		http.Redirect(w, r, "https://ids.njust.edu.cn/authserver/login?service=x", http.StatusFound)
	})
	_, _, err := service.List(context.Background(), "zl", "all", 1, 10)
	if !errors.Is(err, ErrEhallSessionExpired) {
		t.Fatalf("err = %v, want ErrEhallSessionExpired", err)
	}
}

func TestLostFoundListLoginPage(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		if _, err := w.Write([]byte(`<!DOCTYPE html><html><body><form action="/authserver/login">请先登录</form></body></html>`)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, _, err := service.List(context.Background(), "xw", "all", 1, 10)
	if !errors.Is(err, ErrEhallSessionExpired) {
		t.Fatalf("err = %v, want ErrEhallSessionExpired", err)
	}
}

func TestLostFoundListHTTPError(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusInternalServerError)
		if _, err := w.Write([]byte("upstream boom")); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, _, err := service.List(context.Background(), "zl", "all", 1, 10)
	if err == nil {
		t.Fatal("HTTP 500 应返回错误")
	}
	if errors.Is(err, ErrEhallSessionExpired) {
		t.Fatalf("HTTP 500 不应被误判成登录失效：%v", err)
	}
	if !strings.Contains(err.Error(), "HTTP 500") {
		t.Fatalf("错误信息应带状态码：%v", err)
	}
}

func TestLostFoundListBusinessFailure(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLostFoundJSON(t, w, `{"success":false,"msg":"参数错误"}`)
	})
	_, _, err := service.List(context.Background(), "zl", "all", 1, 10)
	if err == nil || !strings.Contains(err.Error(), "参数错误") {
		t.Fatalf("业务失败应返回服务端文案，得到 %v", err)
	}
}

func TestLostFoundDetailSuccess(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		if r.URL.Path != "/api/getItemDetailById.do" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got := r.URL.Query().Get("WID"); got != "wid-1" {
			t.Errorf("WID = %q", got)
		}
		if got := r.URL.Query().Get("type"); got != "zl" {
			t.Errorf("type = %q", got)
		}
		writeLostFoundJSON(t, w, `{"WID":"wid-1","BT":"学生证丢失","WPMS":"研究生证丢了",
			"FBSJ":"2026-08-25 22:55:07.172","WPLX":"WP_XSZ","WPLX_DISPLAY":"学生证",
			"LXRXM":"于同学","LXFS":"86-13900000000","LXFSLX":"LXFS_SJ",
			"LXFSLX_DISPLAY":"手机","LQDD":"线下联系自取","WPZP":"image-token-1",
			"ZT":"ON","DJRGH":"923101234568"}`)
	})

	item, err := service.Detail(context.Background(), " wid-1 ", "ZL")
	if err != nil {
		t.Fatalf("Detail 失败：%v", err)
	}
	if item.ID != "wid-1" || item.Title != "学生证丢失" {
		t.Fatalf("详情映射不对：%+v", item)
	}
	if item.Contact != "86-13900000000" || item.ContactType != "手机" {
		t.Errorf("联系方式映射不对：%+v", item)
	}
	if item.Place != "线下联系自取" || item.OwnerID != "923101234568" || item.Status != "ON" {
		t.Errorf("详情字段映射不对：%+v", item)
	}
	if item.ImageURL != "image-token-1" {
		t.Errorf("ImageURL = %q", item.ImageURL)
	}
}

func TestLostFoundDetailWrappedData(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLostFoundJSON(t, w, `{"success":true,"data":{"WID":"wid-2","BT":"寻钥匙","WPMS":"一串钥匙",
			"WPLX":"WP_QT","LXFS":"13800000000","LXFSLX":"LXFS_SJ","ZT":"OFF","DJRGH":"923101234567"}}`)
	})
	item, err := service.Detail(context.Background(), "wid-2", "xw")
	if err != nil {
		t.Fatalf("Detail 失败：%v", err)
	}
	if item.ID != "wid-2" || item.Status != "OFF" {
		t.Fatalf("详情映射不对：%+v", item)
	}
	if item.Category != "WP_QT" || item.ContactType != "LXFS_SJ" {
		t.Errorf("缺少 *_DISPLAY 时应退回代码：%+v", item)
	}
	if item.ImageURL != "" {
		t.Errorf("无图时 ImageURL 应为空，得到 %q", item.ImageURL)
	}
}

func TestLostFoundDetailNotFound(t *testing.T) {
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeLostFoundJSON(t, w, `{"data":null}`)
	})
	if _, err := service.Detail(context.Background(), "wid-404", "zl"); err == nil {
		t.Fatal("记录不存在时应返回错误")
	}
}

func TestLostFoundDetailInvalidArguments(t *testing.T) {
	var calls int
	_, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		calls++
		writeLostFoundJSON(t, w, `{}`)
	})
	if _, err := service.Detail(context.Background(), "  ", "zl"); err == nil {
		t.Fatal("空 WID 应返回错误")
	}
	if _, err := service.Detail(context.Background(), "wid-1", "sw"); err == nil {
		t.Fatal("非法 type 应返回错误")
	}
	if calls != 0 {
		t.Fatalf("参数校验失败时不应发请求，实际 %d 次", calls)
	}
}

func TestLostFoundAutoLoginSuccess(t *testing.T) {
	baseURL := ""
	server, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver/login":
			if cookie := cookieValueFromRequest(r, "CASTGC"); cookie != "TGT-test" {
				t.Errorf("换票请求没带 CASTGC，得到 %q", cookie)
			}
			serviceParam := r.URL.Query().Get("service")
			if !strings.Contains(serviceParam, "getRouteConfig.do") {
				t.Errorf("service = %q，应指向 ehall 初始化接口 getRouteConfig.do", serviceParam)
			}
			http.Redirect(w, r, base+"/publicappnew/sys/zxzxapp/configSet/noraml/getRouteConfig.do?ticket=ST-1", http.StatusFound)
		case "/publicappnew/sys/zxzxapp/configSet/noraml/getRouteConfig.do":
			if got := r.URL.Query().Get("ticket"); got != "ST-1" {
				t.Errorf("ticket = %q", got)
			}
			http.SetCookie(w, &http.Cookie{Name: "MOD_AUTH_CAS", Value: "MOD_AUTH_ST-1", Path: "/"})
			http.SetCookie(w, &http.Cookie{Name: "_WEU", Value: "weu-1", Path: "/publicappnew"})
			writeLostFoundJSON(t, w, `{"err":false,"route":[]}`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	baseURL = server.URL
	service.idsBaseURL = server.URL + "/authserver"
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	if err := service.AutoLogin(context.Background(), jar, "923101234567"); err != nil {
		t.Fatalf("AutoLogin 失败：%v", err)
	}
	if got := cookieValue(jar, baseURL+"/api/getLostAndFoundPagiNation.do?type=zl", "MOD_AUTH_CAS"); got != "MOD_AUTH_ST-1" {
		t.Fatalf("ehall MOD_AUTH_CAS = %q", got)
	}
	publicURL := baseURL + "/publicappnew/sys/swzlxt/api/getLostAndFoundPagiNation.do"
	if got := cookieValue(jar, publicURL, "_WEU"); got != "weu-1" {
		t.Fatalf("ehall _WEU = %q", got)
	}
}

func TestLostFoundAutoLoginWithoutCastgc(t *testing.T) {
	var calls int
	server, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		calls++
		writeLostFoundJSON(t, w, `{"total":0,"items":[]}`)
	})
	service.idsBaseURL = server.URL + "/authserver"
	err := service.AutoLogin(context.Background(), newTestCookieJar(t), "923101234567")
	if !errors.Is(err, ErrEhallSessionExpired) {
		t.Fatalf("err = %v, want ErrEhallSessionExpired", err)
	}
	if calls != 0 {
		t.Fatalf("缺少 CASTGC 时不应发请求，实际 %d 次", calls)
	}
}

func TestLostFoundAutoLoginLoginPage(t *testing.T) {
	server, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		if r.URL.Path != "/authserver/login" {
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		if _, err := w.Write([]byte(`<html><head><title>统一身份认证</title></head><body><form action="/authserver/login"></form></body></html>`)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)
	err := service.AutoLogin(context.Background(), jar, "")
	if !errors.Is(err, ErrEhallSessionExpired) {
		t.Fatalf("err = %v, want ErrEhallSessionExpired", err)
	}
}

func TestLostFoundAutoLoginTooManyHops(t *testing.T) {
	server, service := newLostFoundTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		http.Redirect(w, r, "/authserver/login?loop=1", http.StatusFound)
	})
	service.idsBaseURL = server.URL + "/authserver"
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)
	err := service.AutoLogin(context.Background(), jar, "")
	if err == nil || !strings.Contains(err.Error(), "跳转超过") {
		t.Fatalf("跳转死循环应返回明确错误，得到 %v", err)
	}
}

func TestLostFoundAutoLoginNilJar(t *testing.T) {
	service := NewLostFoundService()
	if err := service.AutoLogin(context.Background(), nil, ""); err == nil {
		t.Fatal("jar 为 nil 时应返回错误")
	}
}

// cookieValueFromRequest 取请求里指定名字的 Cookie 值。
func cookieValueFromRequest(r *http.Request, name string) string {
	cookie, err := r.Cookie(name)
	if err != nil {
		return ""
	}
	return cookie.Value
}
