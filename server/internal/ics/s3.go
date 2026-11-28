package ics

// S3 兼容对象存储的写入与读取。
//
// 只实现用得到的三个动作（PutObject、GetObject、DeleteObject），签名用
// AWS Signature V4，不引入 SDK。适用于 AWS S3、Cloudflare R2、MinIO、
// 阿里云 OSS 的 S3 兼容接口等。

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"
)

type s3Backend struct {
	endpoint   *url.URL
	region     string
	bucket     string
	accessKey  string
	secretKey  string
	prefix     string
	publicBase string
	redirect   bool
	forcePath  bool
	httpClient *http.Client
}

func newS3Backend(config StorageConfig) (*s3Backend, error) {
	if config.S3Endpoint == "" || config.S3Bucket == "" {
		return nil, errors.New("ics: S3 需要配置 endpoint 与 bucket")
	}
	if config.S3AccessKey == "" || config.S3SecretKey == "" {
		return nil, errors.New("ics: S3 需要配置访问密钥")
	}
	endpoint, err := url.Parse(config.S3Endpoint)
	if err != nil || endpoint.Host == "" {
		return nil, fmt.Errorf("ics: S3 endpoint 不合法：%s", config.S3Endpoint)
	}
	if endpoint.Scheme == "" {
		endpoint.Scheme = "https"
	}
	return &s3Backend{
		endpoint:   endpoint,
		region:     config.S3Region,
		bucket:     config.S3Bucket,
		accessKey:  config.S3AccessKey,
		secretKey:  config.S3SecretKey,
		prefix:     config.S3PathPrefix,
		publicBase: config.S3PublicBaseURL,
		redirect:   config.S3Redirect,
		forcePath:  config.S3ForcePathStyle,
		httpClient: &http.Client{Timeout: 20 * time.Second},
	}, nil
}

func (b *s3Backend) Name() string { return "s3" }

func (b *s3Backend) objectKey(key string) string {
	if b.prefix == "" {
		return key
	}
	return b.prefix + "/" + key
}

// urlOf 返回对象地址。路径风格把桶放进路径，虚拟主机风格把桶放进域名。
func (b *s3Backend) urlOf(key string) *url.URL {
	target := *b.endpoint
	objectKey := b.objectKey(key)
	if b.forcePath {
		target.Path = "/" + b.bucket + "/" + objectKey
	} else {
		target.Host = b.bucket + "." + b.endpoint.Host
		target.Path = "/" + objectKey
	}
	return &target
}

func (b *s3Backend) PublicURL(key string) string {
	if b.publicBase == "" {
		return ""
	}
	return b.publicBase + "/" + b.objectKey(key)
}

// RedirectEnabled 表示短链是否直接跳到对象存储。
func (b *s3Backend) RedirectEnabled() bool { return b.redirect && b.publicBase != "" }

func (b *s3Backend) do(ctx context.Context, method, key string, body []byte, contentType string) ([]byte, error) {
	target := b.urlOf(key)
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}
	request, err := http.NewRequestWithContext(ctx, method, target.String(), reader)
	if err != nil {
		return nil, err
	}
	if contentType != "" {
		request.Header.Set("Content-Type", contentType)
	}
	if err := signV4(request, body, time.Now(), b.region, "s3", b.accessKey, b.secretKey); err != nil {
		return nil, err
	}
	response, err := b.httpClient.Do(request)
	if err != nil {
		return nil, err
	}
	defer func() { _ = response.Body.Close() }()
	payload, err := io.ReadAll(io.LimitReader(response.Body, 8<<20))
	if err != nil {
		return nil, err
	}
	if response.StatusCode == http.StatusNotFound {
		return nil, ErrNotFound
	}
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return nil, fmt.Errorf("ics: S3 返回 %d：%s", response.StatusCode, truncate(string(payload), 200))
	}
	return payload, nil
}

func (b *s3Backend) Put(ctx context.Context, key string, data []byte, contentType string) error {
	if contentType == "" {
		contentType = "text/calendar; charset=utf-8"
	}
	_, err := b.do(ctx, http.MethodPut, key, data, contentType)
	return err
}

func (b *s3Backend) Get(ctx context.Context, key string) ([]byte, error) {
	return b.do(ctx, http.MethodGet, key, nil, "")
}

func (b *s3Backend) Delete(ctx context.Context, key string) error {
	_, err := b.do(ctx, http.MethodDelete, key, nil, "")
	return err
}

// signV4 计算 AWS Signature V4 并写入 Authorization 头。
//
// 参与签名的头固定为 host、content-type、range 与全部 x-amz-*，这与官方
// 示例的签名集合一致，改动会影响所有已部署环境的签名结果。
func signV4(request *http.Request, body []byte, signTime time.Time, region, service, accessKey, secretKey string) error {
	amzDate := signTime.UTC().Format("20060102T150405Z")
	dateStamp := signTime.UTC().Format("20060102")
	payloadHash := hexSHA256(body)
	request.Header.Set("x-amz-date", amzDate)
	request.Header.Set("x-amz-content-sha256", payloadHash)

	names := make([]string, 0, 4)
	names = append(names, "host")
	for name := range request.Header {
		lower := strings.ToLower(name)
		if lower == "content-type" || lower == "range" || strings.HasPrefix(lower, "x-amz-") {
			names = append(names, lower)
		}
	}
	sort.Strings(names)
	names = dedupeStrings(names)

	var canonicalHeaders strings.Builder
	for _, name := range names {
		value := ""
		if name == "host" {
			value = request.Host
			if value == "" {
				value = request.URL.Host
			}
		} else {
			value = strings.TrimSpace(request.Header.Get(name))
		}
		canonicalHeaders.WriteString(name)
		canonicalHeaders.WriteByte(':')
		canonicalHeaders.WriteString(value)
		canonicalHeaders.WriteByte('\n')
	}
	signedHeaders := strings.Join(names, ";")

	canonicalURI := request.URL.EscapedPath()
	if canonicalURI == "" {
		canonicalURI = "/"
	}
	canonicalRequest := strings.Join([]string{
		request.Method,
		canonicalURI,
		canonicalQuery(request.URL),
		canonicalHeaders.String(),
		signedHeaders,
		payloadHash,
	}, "\n")

	scope := dateStamp + "/" + region + "/" + service + "/aws4_request"
	stringToSign := "AWS4-HMAC-SHA256\n" + amzDate + "\n" + scope + "\n" + hexSHA256([]byte(canonicalRequest))

	key := hmacSHA256([]byte("AWS4"+secretKey), dateStamp)
	key = hmacSHA256(key, region)
	key = hmacSHA256(key, service)
	key = hmacSHA256(key, "aws4_request")
	signature := hex.EncodeToString(hmacSHA256(key, stringToSign))

	request.Header.Set("Authorization", fmt.Sprintf(
		"AWS4-HMAC-SHA256 Credential=%s/%s, SignedHeaders=%s, Signature=%s",
		accessKey, scope, signedHeaders, signature))
	return nil
}

// canonicalQuery 按 S3 要求对查询参数排序并转义。本服务不使用查询参数，
// 保留实现是为了让签名函数可以独立测试。
func canonicalQuery(target *url.URL) string {
	values := target.Query()
	if len(values) == 0 {
		return ""
	}
	keys := make([]string, 0, len(values))
	for key := range values {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	var builder strings.Builder
	for _, key := range keys {
		items := values[key]
		sort.Strings(items)
		for _, item := range items {
			if builder.Len() > 0 {
				builder.WriteByte('&')
			}
			builder.WriteString(awsEscape(key))
			builder.WriteByte('=')
			builder.WriteString(awsEscape(item))
		}
	}
	return builder.String()
}

func awsEscape(text string) string {
	escaped := url.QueryEscape(text)
	escaped = strings.ReplaceAll(escaped, "+", "%20")
	escaped = strings.ReplaceAll(escaped, "%7E", "~")
	return escaped
}

func hexSHA256(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

func hmacSHA256(key []byte, data string) []byte {
	mac := hmac.New(sha256.New, key)
	mac.Write([]byte(data))
	return mac.Sum(nil)
}

func dedupeStrings(values []string) []string {
	out := values[:0]
	var previous string
	for index, value := range values {
		if index > 0 && value == previous {
			continue
		}
		out = append(out, value)
		previous = value
	}
	return out
}

func truncate(text string, limit int) string {
	if len(text) <= limit {
		return text
	}
	return text[:limit] + "..."
}
