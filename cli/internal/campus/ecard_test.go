package campus

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
)

// newEcardTestServer 起一个假一卡通服务，并返回 BaseURL 指向它的客户端。
func newEcardTestServer(
	t *testing.T,
	handler func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string),
) (*httptest.Server, *EcardService) {
	t.Helper()
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handler(t, w, r, server.URL)
	}))
	t.Cleanup(server.Close)
	service := NewEcardService()
	service.BaseURL = server.URL + "/charge"
	return server, service
}

// writeEcardJSON 写一段 JSON 假响应。
func writeEcardJSON(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

// ecardTestScene 是一份「我的房间」sceneinfo（27 舍 1307-C 房间）。
const ecardTestScene = "campus:0&南京理工大学#南京理工大学;building:270&27舍 孝陵卫校区#27舍 孝陵卫校区;floor:013&第13层#第13层;room:3173&1307-C房间#1307-C房间"

// newEcardChargeAPI 生成一套完整的四电平费树 + 电费读数假接口。
//
// 它会按 level=0..3（select）与 level=4（IEC）的顺序校验请求参数，
// 这样能确认客户端确实逐级带上了上一级的完整 value。
func newEcardChargeAPI(t *testing.T, scene, reading, expectedFeeitem string) func(*testing.T, http.ResponseWriter, *http.Request, string) {
	t.Helper()
	want := map[string]string{
		"campus":   "0&南京理工大学",
		"building": "270&27舍 孝陵卫校区",
		"floor":    "013&第13层",
		"room":     "3173&1307-C房间",
	}
	expectedLevel := 0
	jsonString := func(text string) string {
		raw, err := json.Marshal(text)
		if err != nil {
			t.Fatalf("编码 JSON 字符串失败：%v", err)
		}
		return string(raw)
	}
	checkLevel := func(r *http.Request) string {
		t.Helper()
		if err := r.ParseForm(); err != nil {
			t.Errorf("解析表单失败：%v", err)
			return ""
		}
		got := r.PostForm.Get("level")
		if got != strconv.Itoa(expectedLevel) {
			t.Errorf("level = %q, want %d（必须逐级查询）", got, expectedLevel)
		}
		if got := r.PostForm.Get("feeitemid"); got != expectedFeeitem {
			t.Errorf("feeitemid = %q, want %q", got, expectedFeeitem)
		}
		return strconv.Itoa(expectedLevel)
	}
	checkPrevious := func(r *http.Request, keys ...string) {
		t.Helper()
		for _, key := range keys {
			if got := r.PostForm.Get(key); got != want[key] {
				t.Errorf("%s = %q, want %q", key, got, want[key])
			}
		}
	}
	return func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/charge/feeitem/singleFeeitem":
			if got := r.URL.Query().Get("feeitemid"); got != expectedFeeitem {
				t.Errorf("singleFeeitem feeitemid = %q, want %q", got, expectedFeeitem)
			}
			if got := r.Header.Get("synjones-auth"); got != "bearer JWT-test" {
				t.Errorf("synjones-auth = %q", got)
			}
			if got := r.Header.Get("Authorization"); got != "Basic "+ecardBasicAuth {
				t.Errorf("Authorization = %q", got)
			}
			if got := r.Header.Get("Referer"); got != ecardChargeReferer {
				t.Errorf("Referer = %q", got)
			}
			if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
				t.Errorf("User-Agent 应伪装成桌面 Chrome，得到 %q", r.Header.Get("User-Agent"))
			}
			writeEcardJSON(t, w, `{"code":200,"view":"choose","sceneinfo":`+jsonString(scene)+`}`)
		case r.Method == http.MethodPost && r.URL.Path == "/charge/feeitem/getThirdData":
			level := checkLevel(r)
			if got := r.Header.Get("Content-Type"); !strings.Contains(got, "x-www-form-urlencoded") {
				t.Errorf("Content-Type = %q", got)
			}
			switch level {
			case "0":
				if got := r.PostForm.Get("type"); got != "select" {
					t.Errorf("level=0 type = %q, want select", got)
				}
				writeEcardJSON(t, w, `{"code":200,"map":{"data":[{"name":"南京理工大学","value":"0&南京理工大学"}]}}`)
			case "1":
				checkPrevious(r, "campus")
				writeEcardJSON(t, w, `{"code":200,"map":{"data":[
					{"name":"1舍","value":"100&1舍"},
					{"name":"27舍 孝陵卫校区","value":"270&27舍 孝陵卫校区"}]}}`)
			case "2":
				checkPrevious(r, "campus", "building")
				writeEcardJSON(t, w, `{"code":200,"map":{"data":[{"name":"第13层","value":"013&第13层"}]}}`)
			case "3":
				checkPrevious(r, "campus", "building", "floor")
				writeEcardJSON(t, w, `{"code":200,"map":{"data":[
					{"name":"1307-A房间","value":"3172&1307-A房间"},
					{"name":"1307-C房间","value":"3173&1307-C房间"}]}}`)
			case "4":
				if got := r.PostForm.Get("type"); got != "IEC" {
					t.Errorf("level=4 type = %q, want IEC", got)
				}
				checkPrevious(r, "campus", "building", "floor", "room")
				writeEcardJSON(t, w, fmt.Sprintf(
					`{"code":200,"map":{"total":[],"data":[],"showData":{"信息":%s}}}`,
					jsonString(reading),
				))
			default:
				t.Errorf("未预期的 level：%q", level)
			}
			expectedLevel++
		default:
			t.Errorf("未预期的请求：%s %s", r.Method, r.URL.Path)
		}
	}
}

func TestNewEcardServiceDefaults(t *testing.T) {
	service := NewEcardService()
	if service.BaseURL != DefaultEcardBaseURL {
		t.Fatalf("BaseURL = %q, want %q", service.BaseURL, DefaultEcardBaseURL)
	}
	if service.HTTP == nil {
		t.Fatal("HTTP 客户端不应为 nil")
	}
	if service.HTTP.Timeout != ecardTimeout {
		t.Fatalf("HTTP 超时 = %v, want %v", service.HTTP.Timeout, ecardTimeout)
	}
	if service.Token() != "" {
		t.Fatalf("初始票据应为空，得到 %q", service.Token())
	}
}

func TestEcardAutoLoginSuccess(t *testing.T) {
	server, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver":
			if cookie := cookieValueFromRequest(r, "CASTGC"); cookie != "TGT-test" {
				t.Errorf("换票请求没带 CASTGC，得到 %q", cookie)
			}
			if got := r.URL.Query().Get("service"); got != ecardBerserkerService {
				t.Errorf("service = %q, want %q（必须原样传，含内层 targetUrl）", got, ecardBerserkerService)
			}
			http.Redirect(w, r, base+"/berserker-auth/cas/login/wisedu?ticket=ST-1", http.StatusFound)
		case "/berserker-auth/cas/login/wisedu":
			if got := r.URL.Query().Get("ticket"); got != "ST-1" {
				t.Errorf("ticket = %q", got)
			}
			http.Redirect(w, r, base+"/plat-pc/serviceclassification?name=loginTransit&synjones-auth=JWT-test", http.StatusFound)
		case "/plat-pc/serviceclassification":
			http.Redirect(w, r, base+"/plat-pc?name=loginTransit&synjones-auth=JWT-test", http.StatusMovedPermanently)
		case "/plat-pc":
			writeEcardJSON(t, w, `{"code":200}`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	if err := service.AutoLogin(context.Background(), jar); err != nil {
		t.Fatalf("AutoLogin 失败：%v", err)
	}
	if got := service.Token(); got != "JWT-test" {
		t.Fatalf("Token() = %q, want JWT-test", got)
	}
}

func TestEcardAutoLoginWithoutCastgc(t *testing.T) {
	var calls int
	server, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		calls++
	})
	service.idsBaseURL = server.URL + "/authserver"
	err := service.AutoLogin(context.Background(), newTestCookieJar(t))
	if !errors.Is(err, ErrEcardSessionExpired) {
		t.Fatalf("err = %v, want ErrEcardSessionExpired", err)
	}
	if calls != 0 {
		t.Fatalf("缺少 CASTGC 时不应发请求，实际 %d 次", calls)
	}
}

func TestEcardAutoLoginNoToken(t *testing.T) {
	server, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver":
			http.Redirect(w, r, base+"/berserker-auth/cas/login/wisedu?ticket=ST-1", http.StatusFound)
		case "/berserker-auth/cas/login/wisedu":
			// 落地页没有带 synjones-auth，属于换票失败。
			writeEcardJSON(t, w, `{"code":200}`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	err := service.AutoLogin(context.Background(), jar)
	if !errors.Is(err, ErrEcardSessionExpired) {
		t.Fatalf("err = %v, want ErrEcardSessionExpired", err)
	}
}

func TestEcardAutoLoginNilJar(t *testing.T) {
	service := NewEcardService()
	if err := service.AutoLogin(context.Background(), nil); err == nil {
		t.Fatal("jar 为 nil 时应返回错误")
	}
}

func TestRewriteEcardHTTPS(t *testing.T) {
	cases := []struct {
		in         string
		wantScheme string
	}{
		{"https://ecard.njust.edu.cn/berserker-auth/cas/login/wisedu?ticket=ST-1", "http"},
		{"https://ECARD.njust.edu.cn/plat-pc", "http"},
		{"https://ids.njust.edu.cn/authserver/login", "https"},
		{"http://ecard.njust.edu.cn/charge", "http"},
	}
	for _, testCase := range cases {
		target, err := url.Parse(testCase.in)
		if err != nil {
			t.Fatalf("解析测试地址失败：%v", err)
		}
		got := rewriteEcardHTTPS(target)
		if got.Scheme != testCase.wantScheme {
			t.Errorf("rewriteEcardHTTPS(%q).Scheme = %q, want %q", testCase.in, got.Scheme, testCase.wantScheme)
		}
		if got.Host != target.Host {
			t.Errorf("rewriteEcardHTTPS(%q).Host = %q, want %q", testCase.in, got.Host, target.Host)
		}
	}
	if rewriteEcardHTTPS(nil) != nil {
		t.Error("nil 地址应返回 nil")
	}
}

func TestEcardBalanceSuccess(t *testing.T) {
	reading := "当前房间剩余电量为447.12度,抄表时间2026-11-24 14:10:44"
	_, service := newEcardTestServer(t, newEcardChargeAPI(t, ecardTestScene, reading, "181"))

	balance, err := service.Balance(context.Background(), "JWT-test", ecardDefaultFeeItemID)
	if err != nil {
		t.Fatalf("Balance 失败：%v", err)
	}
	if balance.Balance != 447.12 {
		t.Errorf("Balance = %v, want 447.12", balance.Balance)
	}
	if balance.ReadAt != "2026-11-24 14:10:44" {
		t.Errorf("ReadAt = %q", balance.ReadAt)
	}
	if want := "27舍 孝陵卫校区 1307-C房间"; balance.Room != want {
		t.Errorf("Room = %q, want %q", balance.Room, want)
	}
}

func TestEcardBalanceUsesStoredTokenAndDefaultFeeitem(t *testing.T) {
	reading := "当前房间剩余电量为0度,抄表时间2026-12-01 14:00:06"
	_, service := newEcardTestServer(t, newEcardChargeAPI(t, ecardTestScene, reading, "181"))
	// AutoLogin 的产物；这里直接注入，验证 token 为空时回退到实例内票据、feeitemID 回退到 181。
	service.token = "JWT-test"

	balance, err := service.Balance(context.Background(), "  ", 0)
	if err != nil {
		t.Fatalf("Balance 失败：%v", err)
	}
	if balance.Balance != 0 {
		t.Errorf("Balance = %v, want 0（0 度是合法读数）", balance.Balance)
	}
	if balance.ReadAt != "2026-12-01 14:00:06" {
		t.Errorf("ReadAt = %q", balance.ReadAt)
	}
}

func TestEcardBalanceWithoutToken(t *testing.T) {
	service := NewEcardService()
	_, err := service.Balance(context.Background(), "", 0)
	if err == nil || !strings.Contains(err.Error(), "AutoLogin") {
		t.Fatalf("没有票据时应提示先 AutoLogin，得到 %v", err)
	}
}

func TestEcardBalanceUnboundRoom(t *testing.T) {
	var calls int
	_, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		calls++
		if r.URL.Path != "/charge/feeitem/singleFeeitem" {
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
		writeEcardJSON(t, w, `{"code":200,"sceneinfo":null}`)
	})
	_, err := service.Balance(context.Background(), "JWT-test", 181)
	if err == nil || !strings.Contains(err.Error(), "绑定") {
		t.Fatalf("未绑定房间应返回明确错误，得到 %v", err)
	}
	if calls != 1 {
		t.Fatalf("未绑定时应只查一次电费项，实际 %d 次", calls)
	}
}

func TestEcardBalanceSessionExpired(t *testing.T) {
	_, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeEcardJSON(t, w, `{"code":401,"message":"已经在其他设备登录"}`)
	})
	_, err := service.Balance(context.Background(), "JWT-test", 181)
	if !errors.Is(err, ErrEcardSessionExpired) {
		t.Fatalf("err = %v, want ErrEcardSessionExpired", err)
	}
}

func TestEcardBalanceBusinessError(t *testing.T) {
	_, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeEcardJSON(t, w, `{"code":500,"msg":"未知异常，请联系管理员"}`)
	})
	_, err := service.Balance(context.Background(), "JWT-test", 181)
	if err == nil || !strings.Contains(err.Error(), "未知异常") {
		t.Fatalf("业务错误应返回服务端文案，得到 %v", err)
	}
}

func TestEcardBalanceHTTPError(t *testing.T) {
	_, service := newEcardTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusBadGateway)
		if _, err := w.Write([]byte("bad gateway")); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, err := service.Balance(context.Background(), "JWT-test", 181)
	if err == nil || !strings.Contains(err.Error(), "HTTP 502") {
		t.Fatalf("HTTP 错误应带状态码，得到 %v", err)
	}
}

func TestEcardBalanceUnparsableReading(t *testing.T) {
	_, service := newEcardTestServer(t, newEcardChargeAPI(t, ecardTestScene, "电量数据异常", "181"))
	_, err := service.Balance(context.Background(), "JWT-test", 181)
	if err == nil || !strings.Contains(err.Error(), "无法从服务端返回中解析剩余电量") {
		t.Fatalf("读数无法解析时应返回明确错误，得到 %v", err)
	}
}
