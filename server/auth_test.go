package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"njshare/internal/usercenter"
)

func TestRequireUserDisabledPassesAnonymous(t *testing.T) {
	app := &application{authRequired: false}
	called := false
	handler := app.requireUser(func(w http.ResponseWriter, r *http.Request) {
		called = true
		if _, ok := usercenter.FromContext(r.Context()); ok {
			t.Fatal("匿名模式不应写入已验证身份")
		}
		w.WriteHeader(http.StatusOK)
	})
	request := httptest.NewRequest(http.MethodPost, "/api/v1/shares", nil)
	response := httptest.NewRecorder()
	handler(response, request)
	if !called || response.Code != http.StatusOK {
		t.Fatalf("匿名模式请求应放行：called=%v status=%d", called, response.Code)
	}
}

func TestRequireUserEnabledRejectsMissingAndAcceptsValidToken(t *testing.T) {
	app := &application{authRequired: true, userCenter: directTestVerifier{}}
	handler := app.requireUser(func(w http.ResponseWriter, r *http.Request) {
		identity, ok := usercenter.FromContext(r.Context())
		if !ok || identity.StudentID != "2026000001" {
			t.Fatal("已验证身份未写入上下文")
		}
		w.WriteHeader(http.StatusOK)
	})

	missing := httptest.NewRequest(http.MethodPost, "/api/v1/shares", nil)
	missingResponse := httptest.NewRecorder()
	handler(missingResponse, missing)
	if missingResponse.Code != http.StatusUnauthorized {
		t.Fatalf("缺少令牌应返回 401：%d", missingResponse.Code)
	}

	valid := httptest.NewRequest(http.MethodPost, "/api/v1/shares", nil)
	valid.Header.Set("Authorization", "Bearer test-token")
	validResponse := httptest.NewRecorder()
	handler(validResponse, valid)
	if validResponse.Code != http.StatusOK {
		t.Fatalf("有效令牌应通过：%d", validResponse.Code)
	}
}
