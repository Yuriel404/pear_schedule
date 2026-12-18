package main

import (
	"encoding/json"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"njshare/internal/adminauth"
	"njshare/internal/database"
	"njshare/internal/share"
)

func TestAdminPutSettingsAcceptsAllFields(t *testing.T) {
	dir := t.TempDir()
	settings, err := share.OpenSettings(dir)
	if err != nil {
		t.Fatalf("打开配置失败：%v", err)
	}
	audit, err := share.NewAuditLog(dir)
	if err != nil {
		t.Fatalf("打开审计日志失败：%v", err)
	}
	app := &application{settings: settings, audit: audit}

	body := `{
		"shareTtlMinutes": 45,
		"createEnabled": false,
		"wakeupImportEnabled": false,
		"createPerMinute": 7,
		"importPerMinute": 9,
		"maxCourses": 123,
		"icsEnabled": false,
		"icsTtlMinutes": 90,
		"roomsEnabled": false,
		"roomTtlMinutes": 120,
		"publicBaseUrl": "https://cxk.njust.store/files/",
		"notice": "测试公告"
	}`
	request := httptest.NewRequest("PUT", "/admin/api/settings", strings.NewReader(body))
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	app.handleAdminPutSettings(response, request)
	if response.Code != 200 {
		t.Fatalf("保存失败：status=%d body=%s", response.Code, response.Body.String())
	}
	got := settings.Snapshot()
	if got.ShareTTLMinutes != 45 || got.CreateEnabled || got.WakeupImportEnabled ||
		got.CreatePerMinute != 7 || got.ImportPerMinute != 9 || got.MaxCourses != 123 ||
		got.IcsEnabled || got.IcsTTLMinutes != 90 || got.RoomsEnabled ||
		got.RoomTTLMinutes != 120 || got.PublicBaseURL != "https://cxk.njust.store/files" ||
		got.Notice != "测试公告" {
		payload, _ := json.Marshal(got)
		t.Fatalf("设置未完整写入：%s", payload)
	}
}

func TestBaseURLOfUsesAdminPublicBaseURLImmediately(t *testing.T) {
	dir := t.TempDir()
	settings, err := share.OpenSettings(dir)
	if err != nil {
		t.Fatalf("打开配置失败：%v", err)
	}
	app := &application{settings: settings}
	request := httptest.NewRequest("POST", "http://cxk.njust.store/api/v1/ics/shares", nil)
	request.Header.Set("X-Forwarded-Proto", "https")
	if got := app.baseURLOf(request); got != "https://cxk.njust.store" {
		t.Fatalf("未配置时应按请求推断，实际 %s", got)
	}
	request.Header.Set("X-Forwarded-Prefix", "/files")
	if got := app.baseURLOf(request); got != "https://cxk.njust.store/files" {
		t.Fatalf("反向代理前缀应参与推断，实际 %s", got)
	}
	if err := settings.Update(func(value *share.Settings) {
		value.PublicBaseURL = "https://files.njust.store/"
	}); err != nil {
		t.Fatalf("保存配置失败：%v", err)
	}
	if got := app.baseURLOf(request); got != "https://files.njust.store" {
		t.Fatalf("后台配置应优先并实时生效，实际 %s", got)
	}
}

func TestAdminLoginSetsSecureCookieBehindHTTPSProxy(t *testing.T) {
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
	authStore := adminauth.New(db)
	if err := authStore.Bootstrap("test-admin-token"); err != nil {
		t.Fatalf("初始化管理口令失败：%v", err)
	}
	app := &application{
		settings:  settings,
		adminAuth: authStore,
		audit:     audit,
		sessions:  newSessionStore(12 * 60 * 60 * 1_000_000_000),
	}
	token, _ := json.Marshal(map[string]string{"token": "test-admin-token"})
	request := httptest.NewRequest("POST", "/admin/api/login", strings.NewReader(string(token)))
	request.Header.Set("Content-Type", "application/json")
	request.Header.Set("X-Forwarded-Proto", "https")
	request.Header.Set("X-Forwarded-Prefix", "/files")
	response := httptest.NewRecorder()
	app.handleAdminLogin(response, request)
	if response.Code != 200 {
		t.Fatalf("登录失败：status=%d body=%s", response.Code, response.Body.String())
	}
	cookies := response.Result().Cookies()
	if len(cookies) == 0 || !cookies[0].Secure {
		t.Fatalf("HTTPS 反代登录 Cookie 应带 Secure：%+v", cookies)
	}
	if cookies[0].Path != "/files/admin" {
		t.Fatalf("子路径部署 Cookie Path 不正确：%+v", cookies[0])
	}
}
