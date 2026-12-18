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
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strconv"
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

// DirectGetURL 优先返回公开域名地址；没有公开域名时退回预签名 GET 地址。
func (b *s3Backend) DirectGetURL(ctx context.Context, key string, expires time.Duration) (string, error) {
	if b.publicBase != "" {
		return b.PublicURL(key), nil
	}
	return b.PresignGet(ctx, key, expires)
}

// PresignGet 生成 SigV4 预签名 GET 地址。
func (b *s3Backend) PresignGet(ctx context.Context, key string, expires time.Duration) (string, error) {
	return b.presign(http.MethodGet, key, expires)
}

// PresignedPost 生成带大小与 Content-Type 策略的预签名 POST 上传凭证。
// 存储端会在接收上传时直接拒绝超限或类型不符的内容。
func (b *s3Backend) PresignedPost(ctx context.Context, key, contentType string, maxBytes int64, expires time.Duration) (string, map[string]string, error) {
	if expires <= 0 {
		return "", nil, errors.New("ics: 预签名有效期必须大于 0")
	}
	if maxBytes < 1 {
		return "", nil, errors.New("ics: 上传大小上限必须大于 0")
	}
	if strings.TrimSpace(contentType) == "" {
		return "", nil, errors.New("ics: 上传类型不能为空")
	}
	now := time.Now().UTC()
	policy := map[string]any{
		"expiration": now.Add(expires).Format("2006-01-02T15:04:05Z"),
		"conditions": []any{
			map[string]string{"bucket": b.bucket},
			map[string]string{"key": b.objectKey(key)},
			[]any{"content-length-range", 1, maxBytes},
			[]any{"eq", "$Content-Type", contentType},
		},
	}
	policyJSON, err := json.Marshal(policy)
	if err != nil {
		return "", nil, err
	}
	policyBase64 := base64.StdEncoding.EncodeToString(policyJSON)
	amzDate := now.Format("20060102T150405Z")
	dateStamp := now.Format("20060102")
	scope := dateStamp + "/" + b.region + "/s3/aws4_request"
	signingKey := hmacSHA256([]byte("AWS4"+b.secretKey), dateStamp)
	signingKey = hmacSHA256(signingKey, b.region)
	signingKey = hmacSHA256(signingKey, "s3")
	signingKey = hmacSHA256(signingKey, "aws4_request")
	signature := hex.EncodeToString(hmacSHA256(signingKey, policyBase64))
	fields := map[string]string{
		"key":              b.objectKey(key),
		"Content-Type":     contentType,
		"policy":           policyBase64,
		"x-amz-algorithm":  "AWS4-HMAC-SHA256",
		"x-amz-credential": b.accessKey + "/" + scope,
		"x-amz-date":       amzDate,
		"x-amz-signature":  signature,
	}
	return b.bucketURL().String(), fields, nil
}

func (b *s3Backend) presign(method, key string, expires time.Duration) (string, error) {
	if expires <= 0 {
		return "", errors.New("ics: 预签名有效期必须大于 0")
	}
	if expires > 7*24*time.Hour {
		expires = 7 * 24 * time.Hour
	}
	seconds := int64(expires / time.Second)
	if seconds < 1 {
		seconds = 1
	}
	target := b.urlOf(key)
	now := time.Now().UTC()
	amzDate := now.Format("20060102T150405Z")
	dateStamp := now.Format("20060102")
	scope := dateStamp + "/" + b.region + "/s3/aws4_request"

	query := target.Query()
	query.Set("X-Amz-Algorithm", "AWS4-HMAC-SHA256")
	query.Set("X-Amz-Credential", b.accessKey+"/"+scope)
	query.Set("X-Amz-Date", amzDate)
	query.Set("X-Amz-Expires", strconv.FormatInt(seconds, 10))
	query.Set("X-Amz-SignedHeaders", "host")
	target.RawQuery = canonicalValues(query)

	canonicalRequest := strings.Join([]string{
		method,
		target.EscapedPath(),
		target.RawQuery,
		"host:" + target.Host + "\n",
		"host",
		"UNSIGNED-PAYLOAD",
	}, "\n")
	stringToSign := "AWS4-HMAC-SHA256\n" + amzDate + "\n" + scope + "\n" +
		hexSHA256([]byte(canonicalRequest))
	signingKey := hmacSHA256([]byte("AWS4"+b.secretKey), dateStamp)
	signingKey = hmacSHA256(signingKey, b.region)
	signingKey = hmacSHA256(signingKey, "s3")
	signingKey = hmacSHA256(signingKey, "aws4_request")
	signature := hex.EncodeToString(hmacSHA256(signingKey, stringToSign))
	query.Set("X-Amz-Signature", signature)
	target.RawQuery = canonicalValues(query)
	return target.String(), nil
}

// bucketURL 返回桶根地址；路径风格把桶放进路径，虚拟主机风格把桶放进域名。
func (b *s3Backend) bucketURL() *url.URL {
	target := *b.endpoint
	if b.forcePath {
		target.Path = "/" + b.bucket
	} else {
		target.Host = b.bucket + "." + b.endpoint.Host
		target.Path = "/"
	}
	return &target
}

func (b *s3Backend) do(ctx context.Context, method, key string, body []byte, contentType string) ([]byte, error) {
	return b.doURL(ctx, method, b.urlOf(key), body, contentType)
}

func (b *s3Backend) doURL(ctx context.Context, method string, target *url.URL, body []byte, contentType string, extraHeaders ...map[string]string) ([]byte, error) {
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
	for _, headers := range extraHeaders {
		for name, value := range headers {
			if strings.TrimSpace(value) != "" {
				request.Header.Set(name, value)
			}
		}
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

func (b *s3Backend) Put(ctx context.Context, key string, data []byte, contentType string, options ...PutOptions) error {
	if contentType == "" {
		contentType = "text/calendar; charset=utf-8"
	}
	headers := make(map[string]string)
	for _, option := range options {
		if option.ContentDisposition != "" {
			headers["Content-Disposition"] = option.ContentDisposition
		}
	}
	_, err := b.doURL(ctx, http.MethodPut, b.urlOf(key), data, contentType, headers)
	return err
}

func (b *s3Backend) Get(ctx context.Context, key string) ([]byte, error) {
	return b.do(ctx, http.MethodGet, key, nil, "")
}

func (b *s3Backend) Delete(ctx context.Context, key string) error {
	_, err := b.do(ctx, http.MethodDelete, key, nil, "")
	return err
}

// List 使用 ListObjectsV2 列出对象，按 NextContinuationToken 翻页。
func (b *s3Backend) List(ctx context.Context, prefix string) ([]string, error) {
	var keys []string
	token := ""
	for {
		target := b.bucketURL()
		query := target.Query()
		query.Set("list-type", "2")
		if fullPrefix := b.objectKey(prefix); fullPrefix != "" {
			query.Set("prefix", fullPrefix)
		}
		if token != "" {
			query.Set("continuation-token", token)
		}
		target.RawQuery = query.Encode()

		payload, err := b.doURL(ctx, http.MethodGet, target, nil, "")
		if err != nil {
			return nil, err
		}
		var result struct {
			IsTruncated           bool   `xml:"IsTruncated"`
			NextContinuationToken string `xml:"NextContinuationToken"`
			Contents              []struct {
				Key string `xml:"Key"`
			} `xml:"Contents"`
		}
		if err := xml.Unmarshal(payload, &result); err != nil {
			return nil, fmt.Errorf("ics: 解析 S3 对象列表失败：%w", err)
		}
		for _, item := range result.Contents {
			key := item.Key
			if b.prefix != "" {
				prefixWithSlash := b.prefix + "/"
				if !strings.HasPrefix(key, prefixWithSlash) {
					continue
				}
				key = strings.TrimPrefix(key, prefixWithSlash)
			}
			keys = append(keys, key)
			if len(keys) > 100000 {
				return nil, errors.New("ics: S3 对象数量超过上限")
			}
		}
		if !result.IsTruncated || result.NextContinuationToken == "" {
			break
		}
		token = result.NextContinuationToken
	}
	return keys, nil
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
	return canonicalValues(target.Query())
}

func canonicalValues(values url.Values) string {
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
