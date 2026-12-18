package usercenter

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

type testKey struct {
	private *rsa.PrivateKey
	kid     string
}

func newTestKey(t *testing.T, kid string) testKey {
	t.Helper()
	private, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatalf("生成 RSA 密钥失败：%v", err)
	}
	return testKey{private: private, kid: kid}
}

func jwksFor(t *testing.T, keys ...testKey) []byte {
	t.Helper()
	type jwk struct {
		Kty string `json:"kty"`
		Kid string `json:"kid"`
		Use string `json:"use"`
		Alg string `json:"alg"`
		N   string `json:"n"`
		E   string `json:"e"`
	}
	document := struct {
		Keys []jwk `json:"keys"`
	}{}
	for _, key := range keys {
		exponent := big.NewInt(int64(key.private.PublicKey.E)).Bytes()
		document.Keys = append(document.Keys, jwk{
			Kty: "RSA", Kid: key.kid, Use: "sig", Alg: "RS256",
			N: base64.RawURLEncoding.EncodeToString(key.private.PublicKey.N.Bytes()),
			E: base64.RawURLEncoding.EncodeToString(exponent),
		})
	}
	raw, err := json.Marshal(document)
	if err != nil {
		t.Fatalf("序列化 JWKS 失败：%v", err)
	}
	return raw
}

func signToken(t *testing.T, key testKey, claims map[string]any) string {
	t.Helper()
	header, _ := json.Marshal(map[string]string{"alg": "RS256", "kid": key.kid, "typ": "JWT"})
	payload, err := json.Marshal(claims)
	if err != nil {
		t.Fatalf("序列化 claims 失败：%v", err)
	}
	headerPart := base64.RawURLEncoding.EncodeToString(header)
	payloadPart := base64.RawURLEncoding.EncodeToString(payload)
	digest := sha256.Sum256([]byte(headerPart + "." + payloadPart))
	signature, err := rsa.SignPKCS1v15(rand.Reader, key.private, crypto.SHA256, digest[:])
	if err != nil {
		t.Fatalf("签名失败：%v", err)
	}
	return headerPart + "." + payloadPart + "." + base64.RawURLEncoding.EncodeToString(signature)
}

func validClaims(now time.Time) map[string]any {
	return map[string]any{
		"iss": "https://auth2.example.com",
		"aud": "test-client",
		"sub": "subject-1",
		"exp": now.Add(time.Hour).Unix(),
		"tag": "verified_student",
		"properties": map[string]string{
			"student_id": "2026000001",
		},
		"displayName": "测试同学",
	}
}

func TestVerifyAcceptsVerifiedStudentJWT(t *testing.T) {
	key := newTestKey(t, "key-1")
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write(jwksFor(t, key))
	}))
	defer server.Close()
	verifier, err := New(Config{
		Issuer: "https://auth2.example.com", Audience: "test-client",
		JWKSURL: server.URL, HTTPClient: server.Client(),
		CacheTTL: time.Hour, MinRefresh: time.Nanosecond,
	})
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	token := signToken(t, key, validClaims(time.Now()))
	identity, err := verifier.Verify(context.Background(), token)
	if err != nil {
		t.Fatalf("验证失败：%v", err)
	}
	if identity.Subject != "subject-1" || identity.StudentID != "2026000001" || identity.DisplayName != "测试同学" {
		t.Fatalf("身份字段不正确：%+v", identity)
	}
}

func TestVerifyRejectsUntrustedClaims(t *testing.T) {
	key := newTestKey(t, "key-1")
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(jwksFor(t, key))
	}))
	defer server.Close()
	verifier, err := New(Config{
		Issuer: "https://auth2.example.com", Audience: "test-client",
		JWKSURL: server.URL, HTTPClient: server.Client(),
		CacheTTL: time.Hour, MinRefresh: time.Nanosecond,
	})
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	cases := []struct {
		name   string
		modify func(map[string]any)
	}{
		{"wrong audience", func(c map[string]any) { c["aud"] = "other-client" }},
		{"wrong issuer", func(c map[string]any) { c["iss"] = "https://evil.example.com" }},
		{"expired", func(c map[string]any) { c["exp"] = time.Now().Add(-time.Minute).Unix() }},
		{"unverified", func(c map[string]any) { c["tag"] = "normal" }},
		{"missing student id", func(c map[string]any) { c["properties"] = map[string]string{} }},
	}
	for _, testCase := range cases {
		t.Run(testCase.name, func(t *testing.T) {
			claims := validClaims(time.Now())
			testCase.modify(claims)
			if _, err := verifier.Verify(context.Background(), signToken(t, key, claims)); err == nil {
				t.Fatal("非法令牌未被拒绝")
			}
		})
	}
	claims := validClaims(time.Now())
	token := signToken(t, key, claims)
	tampered := token[:len(token)-2] + "xx"
	if _, err := verifier.Verify(context.Background(), tampered); err == nil {
		t.Fatal("篡改签名未被拒绝")
	}
}

func TestVerifyRefreshesJWKSForRotatedKey(t *testing.T) {
	first := newTestKey(t, "key-1")
	second := newTestKey(t, "key-2")
	current := first
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(jwksFor(t, current))
	}))
	defer server.Close()
	verifier, err := New(Config{
		Issuer: "https://auth2.example.com", Audience: "test-client",
		JWKSURL: server.URL, HTTPClient: server.Client(),
		CacheTTL: time.Hour, MinRefresh: time.Nanosecond,
	})
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	if _, err := verifier.Verify(context.Background(), signToken(t, first, validClaims(time.Now()))); err != nil {
		t.Fatalf("首次验证失败：%v", err)
	}
	current = second
	if _, err := verifier.Verify(context.Background(), signToken(t, second, validClaims(time.Now()))); err != nil {
		t.Fatalf("轮换公钥验证失败：%v", err)
	}
}
