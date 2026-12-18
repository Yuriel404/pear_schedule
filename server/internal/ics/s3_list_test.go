package ics

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"
)

func TestPresignGetAndPost(t *testing.T) {
	config := StorageConfig{
		Driver:           "s3",
		S3Endpoint:       "https://s3.example.com",
		S3Bucket:         "bucket",
		S3Region:         "auto",
		S3AccessKey:      "key",
		S3SecretKey:      "secret",
		S3PathPrefix:     "base",
		S3ForcePathStyle: true,
	}
	backend, err := newS3Backend(config)
	if err != nil {
		t.Fatalf("构造失败：%v", err)
	}
	raw, err := backend.PresignGet(context.Background(), "abc.ics", 2*time.Minute)
	if err != nil {
		t.Fatalf("GET 预签名失败：%v", err)
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		t.Fatalf("GET 地址不合法：%v", err)
	}
	query := parsed.Query()
	if query.Get("X-Amz-Algorithm") != "AWS4-HMAC-SHA256" ||
		query.Get("X-Amz-Expires") != "120" ||
		query.Get("X-Amz-SignedHeaders") != "host" ||
		query.Get("X-Amz-Signature") == "" {
		t.Fatalf("GET 签名参数不完整：%s", raw)
	}
	if !strings.Contains(parsed.Path, "/bucket/base/abc.ics") {
		t.Fatalf("GET 路径不正确：%s", parsed.Path)
	}

	postURL, fields, err := backend.PresignedPost(context.Background(),
		"payloads/a.json", "application/json", 256<<10, 2*time.Minute)
	if err != nil {
		t.Fatalf("POST 预签名失败：%v", err)
	}
	if !strings.Contains(postURL, "/bucket") {
		t.Fatalf("POST 地址不正确：%s", postURL)
	}
	if fields["key"] != "base/payloads/a.json" || fields["Content-Type"] != "application/json" ||
		fields["x-amz-signature"] == "" || fields["policy"] == "" {
		t.Fatalf("POST 表单字段不完整：%+v", fields)
	}
	policyJSON, err := base64.StdEncoding.DecodeString(fields["policy"])
	if err != nil {
		t.Fatalf("策略不是合法 base64：%v", err)
	}
	var policy struct {
		Expiration string `json:"expiration"`
		Conditions []any  `json:"conditions"`
	}
	if err := json.Unmarshal(policyJSON, &policy); err != nil {
		t.Fatalf("策略不是合法 JSON：%v", err)
	}
	policyText := string(policyJSON)
	if !strings.Contains(policyText, `"content-length-range",1,262144`) ||
		!strings.Contains(policyText, `"$Content-Type","application/json"`) {
		t.Fatalf("策略缺少大小或类型约束：%s", policyText)
	}

	publicConfig := config
	publicConfig.S3PublicBaseURL = "https://cdn.example.com"
	publicBackend, _ := newS3Backend(publicConfig)
	direct, err := publicBackend.DirectGetURL(context.Background(), "abc.ics", time.Minute)
	if err != nil || direct != "https://cdn.example.com/base/abc.ics" {
		t.Fatalf("公开直链不正确：%s err=%v", direct, err)
	}
}

func TestS3ListPagination(t *testing.T) {
	var requests int
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests++
		if r.URL.Path != "/bucket" {
			t.Errorf("路径不正确：%s", r.URL.Path)
		}
		query := r.URL.Query()
		if query.Get("list-type") != "2" {
			t.Errorf("缺少 list-type：%s", r.URL.RawQuery)
		}
		if query.Get("prefix") != "base/content/shares/" {
			t.Errorf("前缀不正确：%s", query.Get("prefix"))
		}
		if r.Header.Get("Authorization") == "" {
			t.Error("缺少签名头")
		}
		w.Header().Set("Content-Type", "application/xml")
		if query.Get("continuation-token") == "" {
			fmt.Fprint(w, `<ListBucketResult><IsTruncated>true</IsTruncated>`+
				`<NextContinuationToken>next</NextContinuationToken>`+
				`<Contents><Key>base/content/shares/a.json</Key></Contents>`+
				`<Contents><Key>base/content/shares/b.json</Key></Contents></ListBucketResult>`)
			return
		}
		if query.Get("continuation-token") != "next" {
			t.Errorf("翻页令牌不正确：%s", query.Get("continuation-token"))
		}
		fmt.Fprint(w, `<ListBucketResult><IsTruncated>false</IsTruncated>`+
			`<Contents><Key>base/content/shares/c.json</Key></Contents></ListBucketResult>`)
	}))
	defer server.Close()

	backend, err := newS3Backend(StorageConfig{
		Driver:           "s3",
		S3Endpoint:       server.URL,
		S3Bucket:         "bucket",
		S3Region:         "auto",
		S3AccessKey:      "key",
		S3SecretKey:      "secret",
		S3PathPrefix:     "base/content/shares",
		S3ForcePathStyle: true,
	})
	if err != nil {
		t.Fatalf("构造失败：%v", err)
	}
	keys, err := backend.List(context.Background(), "")
	if err != nil {
		t.Fatalf("列出对象失败：%v", err)
	}
	if strings.Join(keys, ",") != "a.json,b.json,c.json" {
		t.Fatalf("对象键不正确：%v", keys)
	}
	if requests != 2 {
		t.Fatalf("应请求两页，实际 %d 次", requests)
	}
}
