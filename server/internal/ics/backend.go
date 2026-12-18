package ics

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// ErrDirectUnsupported 表示当前存储后端不支持客户端直传/直下。
var ErrDirectUnsupported = errors.New("ics: 当前存储后端不支持直接传输")

// StorageConfig 描述 .ics 文件的存放方式。
//
// 两种驱动：
//   - local：写在服务端数据目录，随数据目录一起备份；
//   - s3：兼容 S3 协议的对象存储，服务端用 AWS Signature V4 上传，
//     需要具备 PutObject、GetObject、DeleteObject 权限。
type StorageConfig struct {
	Driver string `json:"driver"`
	// ContentDriver 控制分享码与房间数据的存放位置：local 或 s3。
	// s3 时复用本配置的 endpoint、bucket、region 与密钥，对象放在
	// <s3PathPrefix>/content/shares 与 <s3PathPrefix>/content/rooms 下。
	ContentDriver    string `json:"contentDriver"`
	LocalDir         string `json:"localDir"`
	S3Endpoint       string `json:"s3Endpoint"`
	S3Region         string `json:"s3Region"`
	S3Bucket         string `json:"s3Bucket"`
	S3AccessKey      string `json:"s3AccessKey"`
	S3SecretKey      string `json:"s3SecretKey"`
	S3PathPrefix     string `json:"s3PathPrefix"`
	S3PublicBaseURL  string `json:"s3PublicBaseUrl"`
	S3ForcePathStyle bool   `json:"s3ForcePathStyle"`
	S3Redirect       bool   `json:"s3Redirect"`
}

// DefaultStorageConfig 返回本地存储配置。
func DefaultStorageConfig() StorageConfig {
	return StorageConfig{
		Driver:        "local",
		ContentDriver: "local",
		LocalDir:      "ics-files",
		S3Region:      "auto",
	}
}

// StorageStore 负责存储配置的读写。
type StorageStore struct {
	path string
	mu   sync.RWMutex
	data StorageConfig
}

// OpenStorageConfig 读取配置，缺失时写入默认值。
func OpenStorageConfig(dir string) (*StorageStore, error) {
	path := filepath.Join(dir, "storage.json")
	store := &StorageStore{path: path, data: DefaultStorageConfig()}
	raw, err := os.ReadFile(path)
	if err == nil {
		var loaded StorageConfig
		if json.Unmarshal(raw, &loaded) == nil {
			store.data = mergeStorage(DefaultStorageConfig(), loaded)
		}
	} else if !os.IsNotExist(err) {
		return nil, err
	}
	store.data = sanitizeStorage(store.data)
	if err := store.save(); err != nil {
		return nil, err
	}
	return store, nil
}

func mergeStorage(defaults, loaded StorageConfig) StorageConfig {
	if loaded.Driver != "" {
		defaults.Driver = loaded.Driver
	}
	if loaded.ContentDriver != "" {
		defaults.ContentDriver = loaded.ContentDriver
	}
	if loaded.LocalDir != "" {
		defaults.LocalDir = loaded.LocalDir
	}
	if loaded.S3Endpoint != "" {
		defaults.S3Endpoint = loaded.S3Endpoint
	}
	if loaded.S3Region != "" {
		defaults.S3Region = loaded.S3Region
	}
	if loaded.S3Bucket != "" {
		defaults.S3Bucket = loaded.S3Bucket
	}
	defaults.S3AccessKey = loaded.S3AccessKey
	if loaded.S3SecretKey != "" {
		defaults.S3SecretKey = loaded.S3SecretKey
	}
	defaults.S3PathPrefix = loaded.S3PathPrefix
	defaults.S3PublicBaseURL = loaded.S3PublicBaseURL
	defaults.S3ForcePathStyle = loaded.S3ForcePathStyle
	defaults.S3Redirect = loaded.S3Redirect
	return defaults
}

func sanitizeStorage(value StorageConfig) StorageConfig {
	value.Driver = strings.ToLower(strings.TrimSpace(value.Driver))
	if value.Driver != "s3" {
		value.Driver = "local"
	}
	value.ContentDriver = strings.ToLower(strings.TrimSpace(value.ContentDriver))
	if value.ContentDriver != "s3" {
		value.ContentDriver = "local"
	}
	value.LocalDir = strings.Trim(strings.TrimSpace(value.LocalDir), "/")
	if value.LocalDir == "" {
		value.LocalDir = "ics-files"
	}
	if value.Driver == "s3" {
		value.S3Endpoint = strings.TrimRight(strings.TrimSpace(value.S3Endpoint), "/")
		value.S3PathPrefix = strings.Trim(strings.TrimSpace(value.S3PathPrefix), "/")
		value.S3PublicBaseURL = strings.TrimRight(strings.TrimSpace(value.S3PublicBaseURL), "/")
		if value.S3Region == "" {
			value.S3Region = "auto"
		}
	}
	return value
}

// Snapshot 返回当前配置。
func (s *StorageStore) Snapshot() StorageConfig {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.data
}

// Masked 返回可下发给管理后台的配置：密钥只保留末四位。
func (s *StorageStore) Masked() StorageConfig {
	snapshot := s.Snapshot()
	if snapshot.S3SecretKey != "" {
		snapshot.S3SecretKey = "****" + tail(snapshot.S3SecretKey, 4)
	}
	if snapshot.S3AccessKey != "" {
		snapshot.S3AccessKey = "****" + tail(snapshot.S3AccessKey, 4)
	}
	return snapshot
}

// Preview 在副本上应用修改并做归一化，不落盘。用于保存前校验：
// 配置写错时不应该先保存再报错，否则服务会在错误配置上运行到下次重启。
func (s *StorageStore) Preview(mutate func(*StorageConfig)) StorageConfig {
	s.mu.RLock()
	next := s.data
	s.mu.RUnlock()
	mutate(&next)
	if next.S3SecretKey == "" {
		next.S3SecretKey = s.data.S3SecretKey
	}
	if next.S3AccessKey == "" {
		next.S3AccessKey = s.data.S3AccessKey
	}
	return sanitizeStorage(next)
}

// Commit 保存已经校验过的配置。
func (s *StorageStore) Commit(next StorageConfig) error {
	s.mu.Lock()
	s.data = sanitizeStorage(next)
	s.mu.Unlock()
	return s.save()
}

// Update 修改配置并落盘。空串表示保持原密钥不变。
func (s *StorageStore) Update(mutate func(*StorageConfig)) error {
	s.mu.Lock()
	next := s.data
	mutate(&next)
	if next.S3SecretKey == "" {
		next.S3SecretKey = s.data.S3SecretKey
	}
	if next.S3AccessKey == "" {
		next.S3AccessKey = s.data.S3AccessKey
	}
	next = sanitizeStorage(next)
	s.data = next
	s.mu.Unlock()
	return s.save()
}

func (s *StorageStore) save() error {
	s.mu.RLock()
	body, err := json.MarshalIndent(s.data, "", "  ")
	s.mu.RUnlock()
	if err != nil {
		return err
	}
	temp := s.path + ".tmp"
	if err := os.WriteFile(temp, body, 0o600); err != nil {
		return err
	}
	return os.Rename(temp, s.path)
}

func tail(text string, count int) string {
	runes := []rune(text)
	if len(runes) <= count {
		return text
	}
	return string(runes[len(runes)-count:])
}

// PutOptions 是写入对象时可选的响应头。
type PutOptions struct {
	ContentDisposition string
}

// Backend 是对象内容的存储抽象。
type Backend interface {
	// Name 返回驱动名，用于记录与排查。
	Name() string
	// Put 写入对象，key 形如 <code>.ics。
	Put(ctx context.Context, key string, data []byte, contentType string, options ...PutOptions) error
	// Get 读取对象。
	Get(ctx context.Context, key string) ([]byte, error)
	// Delete 删除对象；对象不存在时返回 nil。
	Delete(ctx context.Context, key string) error
	// List 列出以 prefix 开头的对象键（返回相对该后端根前缀的键）。
	List(ctx context.Context, prefix string) ([]string, error)
	// PublicURL 返回可直连的地址；空串表示只能经本站代理访问。
	PublicURL(key string) string
	// PresignedPost 返回客户端可直接上传的预签名 POST 地址与表单字段，
	// 并由存储端强制校验 Content-Type 与 content-length-range。
	PresignedPost(ctx context.Context, key, contentType string, maxBytes int64, expires time.Duration) (string, map[string]string, error)
	// PresignGet 返回客户端可直接 GET 下载的预签名地址。
	PresignGet(ctx context.Context, key string, expires time.Duration) (string, error)
	// DirectGetURL 返回尽量优先的直连下载地址：公开域名或预签名地址。
	DirectGetURL(ctx context.Context, key string, expires time.Duration) (string, error)
}

// NewBackend 按配置构造存储后端。
func NewBackend(config StorageConfig, dataDir string) (Backend, error) {
	if config.Driver == "s3" {
		return newS3Backend(config)
	}
	root := filepath.Join(dataDir, config.LocalDir)
	if err := os.MkdirAll(root, 0o750); err != nil {
		return nil, err
	}
	return &localBackend{root: root}, nil
}

// localBackend 把文件写在数据目录下。
type localBackend struct {
	root string
}

func (b *localBackend) Name() string { return "local" }

func (b *localBackend) pathOf(key string) (string, error) {
	if key == "" || strings.ContainsRune(key, 0) {
		return "", fmt.Errorf("ics: 非法的对象键")
	}
	cleaned := path.Clean("/" + strings.ReplaceAll(key, "\\", "/"))
	rel := strings.TrimPrefix(cleaned, "/")
	if rel == "" || rel == "." || rel == ".." || strings.HasPrefix(rel, "../") {
		return "", fmt.Errorf("ics: 非法的对象键")
	}
	target := filepath.Join(b.root, filepath.FromSlash(rel))
	relToRoot, err := filepath.Rel(b.root, target)
	if err != nil || relToRoot == ".." || strings.HasPrefix(relToRoot, ".."+string(filepath.Separator)) {
		return "", fmt.Errorf("ics: 非法的对象键")
	}
	return target, nil
}

func (b *localBackend) Put(ctx context.Context, key string, data []byte, contentType string, options ...PutOptions) error {
	path, err := b.pathOf(key)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o750); err != nil {
		return err
	}
	temp := path + ".tmp"
	if err := os.WriteFile(temp, data, 0o640); err != nil {
		return err
	}
	return os.Rename(temp, path)
}

func (b *localBackend) Get(ctx context.Context, key string) ([]byte, error) {
	path, err := b.pathOf(key)
	if err != nil {
		return nil, err
	}
	return os.ReadFile(path)
}

func (b *localBackend) Delete(ctx context.Context, key string) error {
	path, err := b.pathOf(key)
	if err != nil {
		return err
	}
	err = os.Remove(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

func (b *localBackend) PublicURL(key string) string { return "" }

func (b *localBackend) PresignedPost(ctx context.Context, key, contentType string, maxBytes int64, expires time.Duration) (string, map[string]string, error) {
	return "", nil, ErrDirectUnsupported
}

func (b *localBackend) PresignGet(ctx context.Context, key string, expires time.Duration) (string, error) {
	return "", ErrDirectUnsupported
}

func (b *localBackend) DirectGetURL(ctx context.Context, key string, expires time.Duration) (string, error) {
	return "", ErrDirectUnsupported
}

func (b *localBackend) List(ctx context.Context, prefix string) ([]string, error) {
	entries, err := os.ReadDir(b.root)
	if err != nil {
		return nil, err
	}
	keys := make([]string, 0, len(entries))
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		name := entry.Name()
		if prefix != "" && !strings.HasPrefix(name, prefix) {
			continue
		}
		keys = append(keys, name)
	}
	return keys, nil
}

// DescribeBackend 返回后端状态，供管理后台展示。
func DescribeBackend(config StorageConfig) string {
	if config.Driver == "s3" {
		return fmt.Sprintf("S3 %s/%s", config.S3Endpoint, config.S3Bucket)
	}
	return "本地目录 " + config.LocalDir
}
