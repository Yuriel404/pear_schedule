package main

import (
	"context"
	"net/http"
	"strings"

	"njshare/internal/usercenter"
)

// userVerifier 抽象用户中心令牌校验，便于单元测试注入。
type userVerifier interface {
	Verify(ctx context.Context, token string) (usercenter.Identity, error)
}

func bearerToken(r *http.Request) string {
	header := strings.TrimSpace(r.Header.Get("Authorization"))
	if len(header) < len("Bearer ") || !strings.EqualFold(header[:7], "Bearer ") {
		return ""
	}
	return strings.TrimSpace(header[7:])
}

// requireUser 要求请求携带用户中心签发的 access_token，并把可信身份写入上下文。
func (a *application) requireUser(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !a.authRequired {
			next(w, r)
			return
		}
		if a.userCenter == nil {
			writeError(w, http.StatusServiceUnavailable, "auth_unavailable", "用户中心验签尚未配置")
			return
		}
		token := bearerToken(r)
		if token == "" {
			writeError(w, http.StatusUnauthorized, "login_required", "请先登录梨课程账号中心")
			return
		}
		identity, err := a.userCenter.Verify(r.Context(), token)
		if err != nil {
			writeError(w, http.StatusUnauthorized, "invalid_token", "登录状态已失效，请重新登录梨课程账号中心")
			return
		}
		next(w, r.WithContext(usercenter.WithIdentity(r.Context(), identity)))
	}
}

func identityOf(r *http.Request) usercenter.Identity {
	identity, _ := usercenter.FromContext(r.Context())
	return identity
}
