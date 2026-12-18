package campus

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// newYFFTestServer 起一个假 yff 服务，并返回 BaseURL 指向它的客户端。
func newYFFTestServer(
	t *testing.T,
	handler func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string),
) (*httptest.Server, *YFFService) {
	t.Helper()
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handler(t, w, r, server.URL)
	}))
	t.Cleanup(server.Close)
	service := NewYFFService()
	service.BaseURL = server.URL
	return server, service
}

func writeYFFJSON(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

func TestNewYFFServiceDefaults(t *testing.T) {
	service := NewYFFService()
	if service.BaseURL != DefaultYFFBaseURL {
		t.Fatalf("BaseURL = %q, want %q", service.BaseURL, DefaultYFFBaseURL)
	}
	if service.HTTP == nil {
		t.Fatal("HTTP 客户端不应为 nil")
	}
	if service.HTTP.Timeout != yffTimeout {
		t.Fatalf("HTTP 超时 = %v, want %v", service.HTTP.Timeout, yffTimeout)
	}
}

func TestYFFLoginSuccess(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		if r.Method != http.MethodPost {
			t.Errorf("method = %s, want POST", r.Method)
		}
		if r.URL.Path != "/api/Main/Login" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got := r.Header.Get("Content-Type"); got != "application/json;charset=UTF-8" {
			t.Errorf("Content-Type = %q", got)
		}
		if got := r.Header.Get("Origin"); got != baseURL {
			t.Errorf("Origin = %q, want %q", got, baseURL)
		}
		if got := r.Header.Get("Referer"); got != baseURL+"/" {
			t.Errorf("Referer = %q, want %q", got, baseURL+"/")
		}
		if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
			t.Errorf("User-Agent 应伪装成桌面 Chrome，得到 %q", r.Header.Get("User-Agent"))
		}
		var request yffLoginRequest
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
			t.Errorf("请求体不是合法 JSON：%v", err)
			return
		}
		if request.IP != baseURL {
			t.Errorf("ip = %q, want %q", request.IP, baseURL)
		}
		if request.UserName != "10103" {
			t.Errorf("userName = %q, want 10103（应去掉首尾空格）", request.UserName)
		}
		writeYFFJSON(t, w, `{"token":"jwt-token","username":"10103","expire":0}`)
	})

	token, err := service.Login(context.Background(), " 10103 ")
	if err != nil {
		t.Fatalf("Login 失败：%v", err)
	}
	if token != "jwt-token" {
		t.Fatalf("token = %q", token)
	}
}

func TestYFFLoginRoomNotFound(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		w.WriteHeader(http.StatusBadRequest)
		if _, err := w.Write([]byte("未查询到宿舍")); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, err := service.Login(context.Background(), "99999")
	if !errors.Is(err, ErrRoomNotFound) {
		t.Fatalf("err = %v, want ErrRoomNotFound", err)
	}
}

func TestYFFLoginFormatError(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusBadRequest)
		if _, err := w.Write([]byte("房号格式不正确")); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, err := service.Login(context.Background(), "abc")
	if err == nil {
		t.Fatal("err = nil, want 格式错误")
	}
	if errors.Is(err, ErrRoomNotFound) {
		t.Fatalf("格式问题不应映射成 ErrRoomNotFound：%v", err)
	}
	if !strings.Contains(err.Error(), "格式") {
		t.Fatalf("err = %v", err)
	}
}

func TestYFFLoginUnauthorized(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusUnauthorized)
	})
	_, err := service.Login(context.Background(), "10103")
	if !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("err = %v, want ErrUnauthorized", err)
	}
}

func TestYFFLoginEmptyRoomNo(t *testing.T) {
	service := NewYFFService()
	service.BaseURL = "http://127.0.0.1:1" // 不应被访问
	if _, err := service.Login(context.Background(), "   "); err == nil {
		t.Fatal("空宿舍号应报错")
	}
}

func TestYFFLoginEmptyToken(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeYFFJSON(t, w, `{"username":"10103","expire":0}`)
	})
	_, err := service.Login(context.Background(), "10103")
	if err == nil || !strings.Contains(err.Error(), "令牌") {
		t.Fatalf("err = %v, want 缺少令牌错误", err)
	}
}

func TestYFFLoginHTTPError(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		http.Error(w, "boom", http.StatusInternalServerError)
	})
	_, err := service.Login(context.Background(), "10103")
	if err == nil || !strings.Contains(err.Error(), "HTTP 500") {
		t.Fatalf("err = %v, want HTTP 500 错误", err)
	}
}

func TestYFFHomeSuccess(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		if r.Method != http.MethodGet {
			t.Errorf("method = %s, want GET", r.Method)
		}
		if r.URL.Path != "/api/Main/GetHomeData" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got := r.URL.Query().Get("ip"); got != baseURL {
			t.Errorf("ip = %q, want %q", got, baseURL)
		}
		if got := r.Header.Get("Authorization"); got != "Bearer jwt-token" {
			t.Errorf("Authorization = %q", got)
		}
		writeYFFJSON(t, w, `{
			"ownerId": "2025082718534717504731569770498",
			"userNo": "0010009",
			"userName": "10103",
			"onlinePayStatus": 0,
			"isTogether": false,
			"roomList": [
				{
					"ownerDtsId": "2025082718534717504731570982913",
					"roomNo": "10-103",
					"meterType": 1,
					"meterSN": "825051501176",
					"status": 0,
					"statusName": "正常",
					"yestodayPowerUse": 3.5,
					"openOrClose": "合闸",
					"balance": 135.15,
					"togetherBalance": 0,
					"online": true
				}
			]
		}`)
	})

	room, err := service.Home(context.Background(), "jwt-token")
	if err != nil {
		t.Fatalf("Home 失败：%v", err)
	}
	want := DormEnergy{
		RoomNo:       "10-103",
		Balance:      135.15,
		YesterdayUse: 3.5,
		Status:       0,
		StatusName:   "正常",
		MeterSN:      "825051501176",
		Online:       true,
		OwnerDtsID:   "2025082718534717504731570982913",
	}
	if *room != want {
		t.Fatalf("room = %+v, want %+v", *room, want)
	}
}

func TestYFFHomeEmptyRoomList(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeYFFJSON(t, w, `{"userName":"10103","roomList":[]}`)
	})
	if _, err := service.Home(context.Background(), "jwt-token"); err == nil {
		t.Fatal("空 roomList 应报错")
	}
}

func TestYFFHomeUnauthorized(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusUnauthorized)
	})
	_, err := service.Home(context.Background(), "jwt-token")
	if !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("err = %v, want ErrUnauthorized", err)
	}
}

func TestYFFHomeEmptyToken(t *testing.T) {
	service := NewYFFService()
	service.BaseURL = "http://127.0.0.1:1" // 不应被访问
	if _, err := service.Home(context.Background(), ""); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("err = %v, want ErrUnauthorized", err)
	}
}

func TestYFFHomeHTTPError(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		http.Error(w, "boom", http.StatusInternalServerError)
	})
	_, err := service.Home(context.Background(), "jwt-token")
	if err == nil || !strings.Contains(err.Error(), "HTTP 500") {
		t.Fatalf("err = %v, want HTTP 500 错误", err)
	}
}

// ownerDtsID 是 Home 返回的房间主键：Energy 收到它时不应再查一次 GetHomeData。
const testOwnerDtsID = "2025082718534717504731570982913"

func assertYFFJSONRequest(t *testing.T, r *http.Request, path string) {
	t.Helper()
	if r.Method != http.MethodPost {
		t.Errorf("method = %s, want POST", r.Method)
	}
	if r.URL.Path != path {
		t.Errorf("path = %s, want %s", r.URL.Path, path)
	}
	if got := r.Header.Get("Content-Type"); got != "application/json;charset=UTF-8" {
		t.Errorf("Content-Type = %q", got)
	}
	if got := r.Header.Get("Authorization"); got != "Bearer jwt-token" {
		t.Errorf("Authorization = %q", got)
	}
	if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
		t.Errorf("User-Agent 应伪装成桌面 Chrome")
	}
}

func TestYFFEnergyByOwnerDtsID(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string) {
		switch r.URL.Path {
		case "/api/Main/GetHomeData":
			t.Errorf("roomNo 已是 ownerDtsId 时不应再请求 GetHomeData")
			w.WriteHeader(http.StatusInternalServerError)
		case "/api/Main/GetEnergyData":
			assertYFFJSONRequest(t, r, "/api/Main/GetEnergyData")
			var request yffEnergyRequest
			if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
				t.Errorf("请求体不是合法 JSON：%v", err)
				return
			}
			if request.IP != baseURL {
				t.Errorf("ip = %q, want %q", request.IP, baseURL)
			}
			if request.Type != 1 || request.EnergyDate != "2026-11" {
				t.Errorf("type/energyDate = %d/%q", request.Type, request.EnergyDate)
			}
			if request.OwnerDtsID != testOwnerDtsID {
				t.Errorf("ownerDtsId = %q", request.OwnerDtsID)
			}
			writeYFFJSON(t, w, `{
				"roomNo": "10-103",
				"energyDate": "2026年11月",
				"totalPower": 108.74,
				"energyList": [
					{"time": "01", "powerUse": 6.31},
					{"time": "02", "powerUse": 4.21}
				]
			}`)
		default:
			t.Errorf("意外的路径 %s", r.URL.Path)
		}
	})

	points, total, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 1)
	if err != nil {
		t.Fatalf("Energy 失败：%v", err)
	}
	if len(points) != 2 {
		t.Fatalf("len(points) = %d", len(points))
	}
	if points[0] != (EnergyPoint{Time: "01", PowerUse: 6.31}) {
		t.Fatalf("points[0] = %+v", points[0])
	}
	if total != 109 {
		t.Fatalf("total = %d, want 109（totalPower 四舍五入）", total)
	}
}

func TestYFFEnergyNormalizesDayMonth(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		var request yffEnergyRequest
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
			t.Errorf("请求体不是合法 JSON：%v", err)
			return
		}
		// 日曲线传 yyyy-MM-dd 会排除当天，必须截成 yyyy-MM。
		if request.EnergyDate != "2026-11" {
			t.Errorf("energyDate = %q, want 2026-11", request.EnergyDate)
		}
		writeYFFJSON(t, w, `{"totalPower":2.4,"energyList":[{"time":"05","powerUse":2.4}]}`)
	})
	points, total, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11-03", 1)
	if err != nil {
		t.Fatalf("Energy 失败：%v", err)
	}
	if len(points) != 1 || total != 2 {
		t.Fatalf("points = %+v, total = %d", points, total)
	}
}

func TestYFFEnergyMonthlyTakesYear(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		var request yffEnergyRequest
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
			t.Errorf("请求体不是合法 JSON：%v", err)
			return
		}
		if request.Type != 2 || request.EnergyDate != "2026" {
			t.Errorf("type/energyDate = %d/%q, want 2/2026", request.Type, request.EnergyDate)
		}
		// 月曲线空列表是合法结果（开户前/未来年份）。
		writeYFFJSON(t, w, `{"roomNo":"10-103","energyDate":"2026年","totalPower":0,"energyList":[]}`)
	})
	points, total, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 2)
	if err != nil {
		t.Fatalf("Energy 失败：%v", err)
	}
	if len(points) != 0 || total != 0 {
		t.Fatalf("points = %+v, total = %d", points, total)
	}
	if points == nil {
		t.Fatal("空列表应为非 nil 切片，便于 JSON 输出 []")
	}
}

func TestYFFEnergyResolvesLoginRoomNo(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		switch r.URL.Path {
		case "/api/Main/GetHomeData":
			writeYFFJSON(t, w, `{"roomList":[
				{"ownerDtsId":"id-103","roomNo":"10-103"},
				{"ownerDtsId":"id-104","roomNo":"10-104"}
			]}`)
		case "/api/Main/GetEnergyData":
			var request yffEnergyRequest
			if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
				t.Errorf("请求体不是合法 JSON：%v", err)
				return
			}
			if request.OwnerDtsID != "id-104" {
				t.Errorf("ownerDtsId = %q, want id-104（10104 应匹配 10-104）", request.OwnerDtsID)
			}
			writeYFFJSON(t, w, `{"totalPower":2.4,"energyList":[{"time":"05","powerUse":2.4}]}`)
		default:
			t.Errorf("意外的路径 %s", r.URL.Path)
		}
	})
	points, _, err := service.Energy(context.Background(), "jwt-token", "10104", "2026-11", 1)
	if err != nil {
		t.Fatalf("Energy 失败：%v", err)
	}
	if len(points) != 1 {
		t.Fatalf("points = %+v", points)
	}
}

func TestYFFEnergyRoomNotFound(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		switch r.URL.Path {
		case "/api/Main/GetHomeData":
			writeYFFJSON(t, w, `{"roomList":[{"ownerDtsId":"id-103","roomNo":"10-103"}]}`)
		default:
			t.Errorf("找不到房号时不应再请求 %s", r.URL.Path)
			w.WriteHeader(http.StatusInternalServerError)
		}
	})
	_, _, err := service.Energy(context.Background(), "jwt-token", "99999", "2026-11", 1)
	if err == nil || !strings.Contains(err.Error(), "没有找到宿舍") {
		t.Fatalf("err = %v, want 房号不存在错误", err)
	}
}

func TestYFFEnergyTotalFallbackToSum(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		// totalPower 缺失时用逐项和兜底。
		writeYFFJSON(t, w, `{"energyList":[{"time":"01","powerUse":3.5},{"time":"02","powerUse":1.5}]}`)
	})
	points, total, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 1)
	if err != nil {
		t.Fatalf("Energy 失败：%v", err)
	}
	if len(points) != 2 || total != 5 {
		t.Fatalf("points = %+v, total = %d, want total 5", points, total)
	}
}

func TestYFFEnergyInvalidArguments(t *testing.T) {
	service := NewYFFService()
	service.BaseURL = "http://127.0.0.1:1" // 参数校验失败时不应发请求

	if _, _, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 3); err == nil {
		t.Fatal("kind=3 应报错")
	}
	if _, _, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "", 1); err == nil {
		t.Fatal("空日期应报错")
	}
	if _, _, err := service.Energy(context.Background(), "", testOwnerDtsID, "2026-11", 1); !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("空令牌 err = %v, want ErrUnauthorized", err)
	}
}

func TestYFFEnergyUnauthorized(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.WriteHeader(http.StatusUnauthorized)
	})
	_, _, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 1)
	if !errors.Is(err, ErrUnauthorized) {
		t.Fatalf("err = %v, want ErrUnauthorized", err)
	}
}

func TestYFFEnergyBadRequestProblemJSON(t *testing.T) {
	_, service := newYFFTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		w.Header().Set("Content-Type", "application/problem+json")
		w.WriteHeader(http.StatusBadRequest)
		if _, err := w.Write([]byte(`{"title":"请求错误","detail":"房间不存在","status":500}`)); err != nil {
			t.Errorf("写入假响应失败：%v", err)
		}
	})
	_, _, err := service.Energy(context.Background(), "jwt-token", testOwnerDtsID, "2026-11", 1)
	if err == nil || !strings.Contains(err.Error(), "HTTP 400") || !strings.Contains(err.Error(), "房间不存在") {
		t.Fatalf("err = %v, want 带服务端文案的 400 错误", err)
	}
}
