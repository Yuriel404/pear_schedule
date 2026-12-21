package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
	"njshare/internal/room"
	"njshare/internal/share"
)

func newRoomAPITestHandler(t *testing.T) http.Handler {
	t.Helper()
	dir := t.TempDir()
	settings, err := share.OpenSettings(dir)
	if err != nil {
		t.Fatalf("打开配置失败：%v", err)
	}
	audit, err := share.NewAuditLog(dir)
	if err != nil {
		t.Fatalf("打开审计日志失败：%v", err)
	}
	db, err := database.Open(filepath.Join(dir, "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	backend, err := contentstore.NewLocal("rooms", dir)
	if err != nil {
		t.Fatalf("创建房间后端失败：%v", err)
	}
	rooms, err := room.NewService(db, func() time.Duration {
		return time.Hour
	}, backend)
	if err != nil {
		t.Fatalf("创建房间服务失败：%v", err)
	}
	app := &application{
		settings:     settings,
		audit:        audit,
		rooms:        rooms,
		authRequired: true,
		userCenter:   directTestVerifier{},
		// 这里验证永久配额，不受创建频率限制影响。
		limiter: nil,
	}
	return app.routes()
}

func TestRoomAPICreateAcceptsLifetimeAndEnforcesPermanentQuota(t *testing.T) {
	handler := newRoomAPITestHandler(t)
	requestID := 0
	create := func(ttl *int) (int, map[string]any) {
		t.Helper()
		requestID++
		body := roomSnapshotRequest{
			Nickname:   "我",
			Password:   "1234",
			TTLMinutes: ttl,
			Snapshot: room.Snapshot{
				Owner:   "我",
				Created: time.Now().UnixMilli(),
				Courses: []room.SnapshotCourse{
					{Title: "电机学", Day: 0, Start: 0, Count: 2, Weeks: []int{1}},
				},
			},
		}
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatalf("编码请求失败：%v", err)
		}
		request := httptest.NewRequest(http.MethodPost, "/api/v1/rooms", bytes.NewReader(raw))
		request.Header.Set("Content-Type", "application/json")
		request.Header.Set("Authorization", "Bearer test-token")
		request.Header.Set(shareClientIDHeader, fmt.Sprintf("%032x", requestID))
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, request)
		var decoded map[string]any
		if response.Body.Len() > 0 {
			_ = json.Unmarshal(response.Body.Bytes(), &decoded)
		}
		return response.Code, decoded
	}

	invalid := 5
	if status, body := create(&invalid); status != http.StatusBadRequest {
		t.Fatalf("非法有效期应返回 400，实际 %d：%+v", status, body)
	} else if errorBody, _ := body["error"].(map[string]any); errorBody["code"] != "invalid_ttl" {
		t.Fatalf("非法有效期错误码不正确：%+v", body)
	}

	now := time.Now().Unix()
	if status, body := create(nil); status != http.StatusOK {
		t.Fatalf("默认有效期创建失败：%d %+v", status, body)
	} else if expires, _ := body["expiresAt"].(float64); int64(expires) <= now {
		t.Fatalf("默认有效期应晚于当前时间：%+v", body)
	}

	permanent := room.LifetimePermanent
	for index := 0; index < room.MaxPermanentPerUser; index++ {
		status, body := create(&permanent)
		if status != http.StatusOK {
			t.Fatalf("第 %d 个永久房间创建失败：%d %+v", index+1, status, body)
		}
		if expires, ok := body["expiresAt"].(float64); !ok || expires != 0 {
			t.Fatalf("永久房间 expiresAt 应为 0：%+v", body)
		}
	}
	status, body := create(&permanent)
	if status != http.StatusConflict {
		t.Fatalf("超出永久房间上限应返回 409，实际 %d：%+v", status, body)
	}
	if errorBody, _ := body["error"].(map[string]any); errorBody["code"] != "permanent_limit" {
		t.Fatalf("永久房间上限错误码不正确：%+v", body)
	}
}
