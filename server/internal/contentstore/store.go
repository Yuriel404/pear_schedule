// Package contentstore 为分享码与房间数据选择本地或兼容 S3 的对象存储后端。
//
// 本地模式沿用旧目录 data/shares 与 data/rooms；S3 模式复用 storage.json 中的
// endpoint、bucket、region 和密钥，对象键分别落在
// <s3PathPrefix>/content/shares/ 与 <s3PathPrefix>/content/rooms/ 下。
package contentstore

import (
	"context"
	"fmt"
	"strings"
	"time"

	"njshare/internal/ics"
)

// Backend 与 ics.Backend 是同一接口，别名避免调用方依赖 ics 包名。
type Backend = ics.Backend

// ErrNotFound 表示对象不存在。
var ErrNotFound = ics.ErrNotFound

// New 按配置创建某一类内容的后端。kind 为 shares 或 rooms。
func New(kind string, config ics.StorageConfig, dataDir string) (Backend, error) {
	if kind != "shares" && kind != "rooms" {
		return nil, fmt.Errorf("contentstore: 未知内容类型 %q", kind)
	}
	if strings.EqualFold(config.ContentDriver, "s3") {
		next := config
		next.Driver = "s3"
		next.S3PathPrefix = joinPrefix(config.S3PathPrefix, "content", kind)
		next.S3PublicBaseURL = ""
		next.S3Redirect = false
		return ics.NewBackend(next, dataDir)
	}
	next := config
	next.Driver = "local"
	next.LocalDir = kind
	return ics.NewBackend(next, dataDir)
}

// NewLocal 创建本地后端，供不带存储配置的测试与本地构造使用。
func NewLocal(kind, dataDir string) (Backend, error) {
	return New(kind, ics.DefaultStorageConfig(), dataDir)
}

// Describe 返回当前内容后端的可读描述，供管理后台展示。
func Describe(kind string, config ics.StorageConfig) string {
	if strings.EqualFold(config.ContentDriver, "s3") {
		return fmt.Sprintf("S3 %s/%s (content/%s)", config.S3Endpoint, config.S3Bucket, kind)
	}
	return "本地目录 " + kind
}

// Probe 写入并删除一个临时对象，用于在保存配置前验证连通性与写权限。
func Probe(ctx context.Context, backend Backend) error {
	key := fmt.Sprintf(".njshare-probe-%d", time.Now().UnixNano())
	if err := backend.Put(ctx, key, []byte("ok"), "text/plain; charset=utf-8"); err != nil {
		return err
	}
	if err := backend.Delete(ctx, key); err != nil {
		return err
	}
	return nil
}

func joinPrefix(parts ...string) string {
	cleaned := make([]string, 0, len(parts))
	for _, part := range parts {
		part = strings.Trim(strings.TrimSpace(part), "/")
		if part != "" {
			cleaned = append(cleaned, part)
		}
	}
	return strings.Join(cleaned, "/")
}
