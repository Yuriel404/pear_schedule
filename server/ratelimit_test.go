package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func shareTestRequest(remoteAddr, clientID string) *http.Request {
	r := httptest.NewRequest(http.MethodPost, "/api/v1/rooms", nil)
	r.RemoteAddr = remoteAddr
	if clientID != "" {
		r.Header.Set(shareClientIDHeader, clientID)
	}
	return r
}

func TestAllowRequestSeparatesClientsBehindSameIP(t *testing.T) {
	app := &application{limiter: newLimiter()}
	first := strings.Repeat("a", 32)
	second := strings.Repeat("b", 32)

	for i := 0; i < 5; i++ {
		if !app.allowRequest(shareTestRequest("10.0.0.1:1000", first), "room-create", 5) {
			t.Fatalf("第 %d 次请求不应被限流", i+1)
		}
	}
	if app.allowRequest(shareTestRequest("10.0.0.1:1000", first), "room-create", 5) {
		t.Fatal("同一客户端超过配额后应被限流")
	}
	if !app.allowRequest(shareTestRequest("10.0.0.1:1000", second), "room-create", 5) {
		t.Fatal("同一 IP 下的另一客户端应拥有独立配额")
	}
}

func TestAllowRequestFallsBackToIPWhenClientIDMissing(t *testing.T) {
	app := &application{limiter: newLimiter()}
	for i := 0; i < 2; i++ {
		if !app.allowRequest(shareTestRequest("10.0.0.2:1000", ""), "room-get", 2) {
			t.Fatalf("第 %d 次请求不应被限流", i+1)
		}
	}
	if app.allowRequest(shareTestRequest("10.0.0.2:1000", "not-a-valid-id"), "room-get", 2) {
		t.Fatal("缺失或非法客户端标识时应回退到按 IP 限流")
	}
}
