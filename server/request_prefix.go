package main

import (
	"net/http"
	"strings"
)

// forwardedPrefix 返回受信反向代理通过 X-Forwarded-Prefix 传入的挂载前缀，
// 例如 "/files"。只接受受限字符集并拒绝 ".."，空前缀返回 ""。
func forwardedPrefix(r *http.Request) string {
	raw := r.Header.Get("X-Forwarded-Prefix")
	if index := strings.IndexByte(raw, ','); index >= 0 {
		raw = raw[:index]
	}
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	if !strings.HasPrefix(raw, "/") {
		raw = "/" + raw
	}
	raw = strings.TrimRight(raw, "/")
	if raw == "" || strings.Contains(raw, "..") {
		return ""
	}
	for index := 0; index < len(raw); index++ {
		char := raw[index]
		allowed := (char >= 'a' && char <= 'z') ||
			(char >= 'A' && char <= 'Z') ||
			(char >= '0' && char <= '9') ||
			char == '/' || char == '-' || char == '_' || char == '.' || char == '~'
		if !allowed {
			return ""
		}
	}
	return raw
}

// adminCookiePath 让管理会话 Cookie 在子路径部署时仍能随 /files/admin 请求发送。
func adminCookiePath(r *http.Request) string {
	return forwardedPrefix(r) + "/admin"
}
