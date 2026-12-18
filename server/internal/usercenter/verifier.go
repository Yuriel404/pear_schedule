// Package usercenter 校验梨课程用户中心签发的 OAuth/OIDC JWT。
//
// 只做本地 JWKS 验签与声明检查，不调用 verify.njust.store，也不使用
// /api/userinfo 作为身份核验依据。
package usercenter

import (
	"context"
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"
)

const (
	// DefaultIssuer 是梨课程用户中心（Casdoor）。
	DefaultIssuer = "https://auth2.njust.store"
	// DefaultClientID 是梨课程客户端当前使用的 Casdoor 应用。
	DefaultClientID = "c42fd7e2a1dca9af833a"
	// VerifiedTag 是已核验学生的 Tag。
	VerifiedTag = "verified_student"
)

var (
	// ErrInvalidToken 表示令牌签名、格式或声明检查失败。
	ErrInvalidToken = errors.New("usercenter: invalid token")
	// ErrWrongAudience 表示令牌不是签发给当前应用的。
	ErrWrongAudience = errors.New("usercenter: wrong audience")
	// ErrNotVerifiedStudent 表示账号尚未完成学籍核验。
	ErrNotVerifiedStudent = errors.New("usercenter: account is not a verified student")
	// ErrMissingStudentID 表示令牌缺少学号属性。
	ErrMissingStudentID = errors.New("usercenter: missing student_id")
)

// Identity 是从已验证 JWT 中得到的可信身份。
type Identity struct {
	// Subject 是用户中心稳定账号标识（JWT sub）。
	Subject string
	// StudentID 是已核验学号（properties.student_id）。
	StudentID string
	// DisplayName 是账号中心展示名，仅用于展示。
	DisplayName string
}

type contextKey struct{}

// WithIdentity 把已验证身份写入请求上下文。
func WithIdentity(ctx context.Context, identity Identity) context.Context {
	return context.WithValue(ctx, contextKey{}, identity)
}

// FromContext 读取已验证身份。
func FromContext(ctx context.Context) (Identity, bool) {
	identity, ok := ctx.Value(contextKey{}).(Identity)
	return identity, ok
}

// Config 是验签配置。
type Config struct {
	Issuer     string
	Audience   string
	JWKSURL    string
	HTTPClient *http.Client
	// JWKSAddr 可选，形如 ORIGIN_HOST:443；用于服务器无法稳定经过 CDN
	// 访问用户中心时，直接连接源站（请求 URL 与 TLS SNI 仍保持用户中心域名）。
	JWKSAddr   string
	CacheTTL   time.Duration
	MinRefresh time.Duration
}

// Verifier 缓存 JWKS 并校验 JWT。
type Verifier struct {
	issuer     string
	audience   string
	jwksURL    string
	client     *http.Client
	cacheTTL   time.Duration
	minRefresh time.Duration

	mu          sync.RWMutex
	keys        map[string]*rsa.PublicKey
	fetchedAt   time.Time
	lastAttempt time.Time
}

// New 创建校验器。
func New(cfg Config) (*Verifier, error) {
	issuer := strings.TrimRight(strings.TrimSpace(cfg.Issuer), "/")
	if issuer == "" {
		issuer = DefaultIssuer
	}
	audience := strings.TrimSpace(cfg.Audience)
	if audience == "" {
		audience = DefaultClientID
	}
	jwksURL := strings.TrimSpace(cfg.JWKSURL)
	if jwksURL == "" {
		jwksURL = issuer + "/.well-known/jwks"
	}
	client := cfg.HTTPClient
	if client == nil {
		transport := http.DefaultTransport.(*http.Transport).Clone()
		if addr := strings.TrimSpace(cfg.JWKSAddr); addr != "" {
			dialer := &net.Dialer{Timeout: 5 * time.Second, KeepAlive: 30 * time.Second}
			transport.DialContext = func(ctx context.Context, network, _ string) (net.Conn, error) {
				return dialer.DialContext(ctx, network, addr)
			}
		}
		client = &http.Client{Timeout: 10 * time.Second, Transport: transport}
	}
	cacheTTL := cfg.CacheTTL
	if cacheTTL <= 0 {
		cacheTTL = time.Hour
	}
	minRefresh := cfg.MinRefresh
	if minRefresh <= 0 {
		minRefresh = 30 * time.Second
	}
	return &Verifier{
		issuer: issuer, audience: audience, jwksURL: jwksURL,
		client: client, cacheTTL: cacheTTL, minRefresh: minRefresh,
		keys: make(map[string]*rsa.PublicKey),
	}, nil
}

type jwtHeader struct {
	Alg string `json:"alg"`
	Kid string `json:"kid"`
	Typ string `json:"typ"`
}

type audience []string

func (a *audience) UnmarshalJSON(data []byte) error {
	var single string
	if err := json.Unmarshal(data, &single); err == nil {
		*a = []string{single}
		return nil
	}
	var multiple []string
	if err := json.Unmarshal(data, &multiple); err != nil {
		return err
	}
	*a = multiple
	return nil
}

func (a audience) contains(value string) bool {
	for _, item := range a {
		if item == value {
			return true
		}
	}
	return false
}

type tokenClaims struct {
	Iss         string            `json:"iss"`
	Sub         string            `json:"sub"`
	Aud         audience          `json:"aud"`
	Exp         int64             `json:"exp"`
	Nbf         int64             `json:"nbf,omitempty"`
	Tag         string            `json:"tag"`
	Properties  map[string]string `json:"properties"`
	Name        string            `json:"name"`
	DisplayName string            `json:"displayName"`
	Preferred   string            `json:"preferred_username"`
}

type jwk struct {
	Kty string `json:"kty"`
	Kid string `json:"kid"`
	Use string `json:"use"`
	Alg string `json:"alg"`
	N   string `json:"n"`
	E   string `json:"e"`
}

type jwksDocument struct {
	Keys []jwk `json:"keys"`
}

// Warm 预取 JWKS，供启动时确认用户中心连通性。
func (v *Verifier) Warm(ctx context.Context) error {
	if err := v.refresh(ctx, true); err != nil {
		return err
	}
	v.mu.RLock()
	defer v.mu.RUnlock()
	if len(v.keys) == 0 {
		return errors.New("usercenter: JWKS 中没有可用公钥")
	}
	return nil
}

// Verify 校验 JWT 并返回可信身份。
func (v *Verifier) Verify(ctx context.Context, token string) (Identity, error) {
	token = strings.TrimSpace(token)
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return Identity{}, ErrInvalidToken
	}
	headerBytes, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return Identity{}, ErrInvalidToken
	}
	var header jwtHeader
	if err := json.Unmarshal(headerBytes, &header); err != nil || header.Alg != "RS256" {
		return Identity{}, ErrInvalidToken
	}
	payloadBytes, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return Identity{}, ErrInvalidToken
	}
	var claims tokenClaims
	if err := json.Unmarshal(payloadBytes, &claims); err != nil {
		return Identity{}, ErrInvalidToken
	}
	now := time.Now().Unix()
	if claims.Iss != v.issuer {
		return Identity{}, ErrInvalidToken
	}
	if !claims.Aud.contains(v.audience) {
		return Identity{}, ErrWrongAudience
	}
	if claims.Exp == 0 || now > claims.Exp+30 {
		return Identity{}, ErrInvalidToken
	}
	if claims.Nbf != 0 && now+30 < claims.Nbf {
		return Identity{}, ErrInvalidToken
	}
	if claims.Tag != VerifiedTag {
		return Identity{}, ErrNotVerifiedStudent
	}
	studentID := strings.TrimSpace(claims.Properties["student_id"])
	if !validStudentID(studentID) {
		return Identity{}, ErrMissingStudentID
	}
	key, err := v.publicKey(ctx, header.Kid)
	if err != nil {
		return Identity{}, err
	}
	signature, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil {
		return Identity{}, ErrInvalidToken
	}
	digest := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if err := rsa.VerifyPKCS1v15(key, crypto.SHA256, digest[:], signature); err != nil {
		return Identity{}, ErrInvalidToken
	}
	subject := strings.TrimSpace(claims.Sub)
	if subject == "" {
		subject = studentID
	}
	displayName := strings.TrimSpace(claims.DisplayName)
	if displayName == "" {
		displayName = strings.TrimSpace(claims.Name)
	}
	if displayName == "" {
		displayName = strings.TrimSpace(claims.Preferred)
	}
	return Identity{Subject: subject, StudentID: studentID, DisplayName: displayName}, nil
}

func validStudentID(value string) bool {
	if len(value) < 4 || len(value) > 32 {
		return false
	}
	for index := 0; index < len(value); index++ {
		c := value[index]
		if (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
			continue
		}
		return false
	}
	return true
}

// publicKey 返回 kid 对应的 RSA 公钥；未知 kid 时在冷却时间外刷新一次 JWKS。
func (v *Verifier) publicKey(ctx context.Context, kid string) (*rsa.PublicKey, error) {
	if key := v.cachedKey(kid); key != nil {
		return key, nil
	}
	if err := v.refresh(ctx, false); err != nil {
		return nil, err
	}
	if key := v.cachedKey(kid); key != nil {
		return key, nil
	}
	// 新 kid 可能来自刚轮换的公钥；冷却期后可强制刷新一次。
	if err := v.refresh(ctx, true); err != nil {
		return nil, err
	}
	if key := v.cachedKey(kid); key != nil {
		return key, nil
	}
	return nil, ErrInvalidToken
}

func (v *Verifier) cachedKey(kid string) *rsa.PublicKey {
	v.mu.RLock()
	defer v.mu.RUnlock()
	if kid != "" {
		return v.keys[kid]
	}
	for _, key := range v.keys {
		return key
	}
	return nil
}

func (v *Verifier) refresh(ctx context.Context, force bool) error {
	now := time.Now()
	v.mu.Lock()
	defer v.mu.Unlock()
	if !v.fetchedAt.IsZero() && now.Sub(v.fetchedAt) < v.cacheTTL && !force {
		return nil
	}
	if !v.lastAttempt.IsZero() && now.Sub(v.lastAttempt) < v.minRefresh {
		return nil
	}
	v.lastAttempt = now
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, v.jwksURL, nil)
	if err != nil {
		return err
	}
	request.Header.Set("Accept", "application/json")
	response, err := v.client.Do(request)
	if err != nil {
		return fmt.Errorf("usercenter: 获取 JWKS 失败：%w", err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("usercenter: JWKS 返回 HTTP %d", response.StatusCode)
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil {
		return err
	}
	var document jwksDocument
	if err := json.Unmarshal(raw, &document); err != nil {
		return fmt.Errorf("usercenter: 解析 JWKS 失败：%w", err)
	}
	keys := make(map[string]*rsa.PublicKey, len(document.Keys))
	for _, item := range document.Keys {
		if item.Kty != "RSA" || (item.Use != "" && item.Use != "sig") {
			continue
		}
		if item.Alg != "" && item.Alg != "RS256" {
			continue
		}
		publicKey, err := parseRSAKey(item)
		if err != nil {
			continue
		}
		kid := item.Kid
		if kid == "" {
			kid = fmt.Sprintf("key-%d", len(keys))
		}
		keys[kid] = publicKey
	}
	if len(keys) == 0 {
		return errors.New("usercenter: JWKS 中没有可用的 RSA 公钥")
	}
	v.keys = keys
	v.fetchedAt = now
	return nil
}

func parseRSAKey(item jwk) (*rsa.PublicKey, error) {
	modulusBytes, err := base64.RawURLEncoding.DecodeString(item.N)
	if err != nil {
		return nil, err
	}
	exponentBytes, err := base64.RawURLEncoding.DecodeString(item.E)
	if err != nil {
		return nil, err
	}
	exponent := new(big.Int).SetBytes(exponentBytes)
	if !exponent.IsInt64() {
		return nil, errors.New("usercenter: RSA 指数过大")
	}
	value := exponent.Int64()
	if value < 3 || value > 1<<31-1 {
		return nil, errors.New("usercenter: RSA 指数不合法")
	}
	modulus := new(big.Int).SetBytes(modulusBytes)
	if modulus.BitLen() < 2048 {
		return nil, errors.New("usercenter: RSA 公钥位数不足")
	}
	return &rsa.PublicKey{N: modulus, E: int(value)}, nil
}
