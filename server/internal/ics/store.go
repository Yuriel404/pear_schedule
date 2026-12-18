package ics

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"njshare/internal/schedule"
)

// ErrNotFound 表示短链不存在或已过期。
var ErrNotFound = errors.New("ics: 短链不存在或已过期")

// Record 是一条 .ics 短链的元数据。文件本体在存储后端，这里只记索引。
type Record struct {
	Code       string   `json:"code"`
	CreatedAt  int64    `json:"createdAt"`
	ExpiresAt  int64    `json:"expiresAt"`
	Owner      string   `json:"owner,omitempty"`
	Title      string   `json:"title,omitempty"`
	School     string   `json:"school,omitempty"`
	EventCount int      `json:"eventCount"`
	Bytes      int      `json:"bytes"`
	Backend    string   `json:"backend"`
	ObjectKey  string   `json:"objectKey"`
	Views      int      `json:"views"`
	LastViewAt int64    `json:"lastViewAt,omitempty"`
	CreatorIP  string   `json:"creatorIp,omitempty"`
	UserAgent  string   `json:"userAgent,omitempty"`
	Warnings   []string `json:"warnings,omitempty"`
}

// Summary 是列表视图。
type Summary struct {
	Code       string `json:"code"`
	CreatedAt  int64  `json:"createdAt"`
	ExpiresAt  int64  `json:"expiresAt"`
	Owner      string `json:"owner,omitempty"`
	Title      string `json:"title,omitempty"`
	EventCount int    `json:"eventCount"`
	Bytes      int    `json:"bytes"`
	Backend    string `json:"backend"`
	Views      int    `json:"views"`
	Expired    bool   `json:"expired"`
}

// Stats 是概览。
type Stats struct {
	Total        int `json:"total"`
	Active       int `json:"active"`
	Expired      int `json:"expired"`
	EventsTotal  int `json:"eventsTotal"`
	BytesTotal   int `json:"bytesTotal"`
	CreatedToday int `json:"createdToday"`
}

// Store 保存短链元数据，一条一个 JSON 文件。
type Store struct {
	dir  string
	mu   sync.RWMutex
	data map[string]*Record
}

// NewStore 打开（必要时创建）元数据目录并重建索引。
func NewStore(dir string) (*Store, error) {
	root := filepath.Join(dir, "ics-links")
	if err := os.MkdirAll(root, 0o750); err != nil {
		return nil, err
	}
	store := &Store{dir: root, data: make(map[string]*Record)}
	entries, err := os.ReadDir(root)
	if err != nil {
		return nil, err
	}
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(root, entry.Name()))
		if err != nil {
			continue
		}
		var record Record
		if json.Unmarshal(raw, &record) == nil && record.Code != "" {
			store.data[record.Code] = &record
		}
	}
	return store, nil
}

func (s *Store) put(record *Record) error {
	body, err := json.Marshal(record)
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.data[record.Code] = record
	s.mu.Unlock()
	final := filepath.Join(s.dir, record.Code+".json")
	temp := final + ".tmp"
	if err := os.WriteFile(temp, body, 0o640); err != nil {
		return err
	}
	return os.Rename(temp, final)
}

// Peek 读取元数据，不计次。
func (s *Store) Peek(code string) (*Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	record, ok := s.data[strings.ToLower(code)]
	if !ok {
		return nil, ErrNotFound
	}
	snapshot := *record
	return &snapshot, nil
}

// Touch 累加浏览次数。
func (s *Store) Touch(code string) {
	s.mu.Lock()
	record, ok := s.data[strings.ToLower(code)]
	if !ok {
		s.mu.Unlock()
		return
	}
	record.Views++
	record.LastViewAt = time.Now().Unix()
	snapshot := *record
	s.mu.Unlock()
	_ = s.put(&snapshot)
}

// Delete 删除元数据与记录；不负责删除存储对象。
func (s *Store) Delete(code string) error {
	code = strings.ToLower(strings.TrimSpace(code))
	s.mu.Lock()
	delete(s.data, code)
	s.mu.Unlock()
	err := os.Remove(filepath.Join(s.dir, code+".json"))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

// List 返回摘要，按创建时间倒序。
func (s *Store) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	now := time.Now().Unix()
	s.mu.RLock()
	items := make([]Summary, 0, len(s.data))
	for _, record := range s.data {
		if query != "" &&
			!strings.Contains(strings.ToLower(record.Code), query) &&
			!strings.Contains(strings.ToLower(record.Owner), query) &&
			!strings.Contains(strings.ToLower(record.Title), query) {
			continue
		}
		items = append(items, Summary{
			Code:       record.Code,
			CreatedAt:  record.CreatedAt,
			ExpiresAt:  record.ExpiresAt,
			Owner:      record.Owner,
			Title:      record.Title,
			EventCount: record.EventCount,
			Bytes:      record.Bytes,
			Backend:    record.Backend,
			Views:      record.Views,
			Expired:    record.ExpiresAt <= now,
		})
	}
	s.mu.RUnlock()
	sort.Slice(items, func(i, j int) bool {
		if items[i].CreatedAt != items[j].CreatedAt {
			return items[i].CreatedAt > items[j].CreatedAt
		}
		return items[i].Code < items[j].Code
	})
	total := len(items)
	if offset >= total {
		return []Summary{}, total
	}
	end := offset + limit
	if limit <= 0 || end > total {
		end = total
	}
	return items[offset:end], total
}

// Stats 返回概览。
func (s *Store) Stats() Stats {
	s.mu.RLock()
	defer s.mu.RUnlock()
	now := time.Now()
	startOfDay := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location()).Unix()
	stats := Stats{Total: len(s.data)}
	for _, record := range s.data {
		if record.ExpiresAt <= now.Unix() {
			stats.Expired++
		} else {
			stats.Active++
		}
		if record.CreatedAt >= startOfDay {
			stats.CreatedToday++
		}
		stats.EventsTotal += record.EventCount
		stats.BytesTotal += record.Bytes
	}
	return stats
}

// Expired 返回过期超过 grace 的记录。
func (s *Store) Expired(grace time.Duration) []Record {
	cutoff := time.Now().Add(-grace).Unix()
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := make([]Record, 0)
	for _, record := range s.data {
		if record.ExpiresAt < cutoff {
			out = append(out, *record)
		}
	}
	return out
}

// Service 组合元数据、渲染与存储后端。
type Service struct {
	store   *Store
	backend Backend
	config  *StorageStore
	dataDir string
}

// NewService 构造服务；存储配置不可用时退回本地目录，保证功能不整体失效。
func NewService(dataDir string, config *StorageStore) (*Service, error) {
	store, err := NewStore(dataDir)
	if err != nil {
		return nil, err
	}
	service := &Service{store: store, config: config, dataDir: dataDir}
	backend, err := NewBackend(config.Snapshot(), dataDir)
	if err != nil {
		backend, err = NewBackend(DefaultStorageConfig(), dataDir)
		if err != nil {
			return nil, err
		}
	}
	service.backend = backend
	return service, nil
}

// Reload 在管理后台修改存储配置后重建后端。
func (s *Service) Reload() error {
	backend, err := NewBackend(s.config.Snapshot(), s.dataDir)
	if err != nil {
		return err
	}
	s.backend = backend
	return nil
}

// BackendName 返回当前后端名。
func (s *Service) BackendName() string { return s.backend.Name() }

// CreateOptions 是创建短链的参数。
type CreateOptions struct {
	Owner string
	TTL   time.Duration
	IP    string
	UA    string
	// BaseURL 用于拼出对外短链，形如 https://share.example.com。
	BaseURL string
}

// CreatedLink 是创建结果。
type CreatedLink struct {
	Code       string   `json:"code"`
	URL        string   `json:"url"`
	ExpiresAt  int64    `json:"expiresAt"`
	EventCount int      `json:"eventCount"`
	Bytes      int      `json:"bytes"`
	Warnings   []string `json:"warnings,omitempty"`
	Backend    string   `json:"backend"`
}

// Create 渲染 .ics、写入存储并登记短链。
func (s *Service) Create(ctx context.Context, payload *schedule.Payload, options CreateOptions) (*CreatedLink, error) {
	if options.TTL <= 0 {
		options.TTL = 60 * time.Minute
	}
	startDate, err := time.ParseInLocation("2006-01-02", payload.SemesterStart, cst)
	if err != nil {
		return nil, errors.New("ics: 课表缺少有效的开学日期")
	}
	code, err := newCode()
	if err != nil {
		return nil, err
	}
	rendered, err := Render(payload, RenderOptions{
		Code:      code,
		Title:     payload.Title,
		StartDate: startDate,
		UIDDomain: hostOf(options.BaseURL),
	})
	if err != nil {
		return nil, err
	}
	objectKey := code + ".ics"
	if err := s.backend.Put(ctx, objectKey, rendered.Data, CalendarContentType,
		PutOptions{ContentDisposition: calendarDisposition}); err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code:       code,
		CreatedAt:  now.Unix(),
		ExpiresAt:  now.Add(options.TTL).Unix(),
		Owner:      truncateRunes(strings.TrimSpace(options.Owner), 40),
		Title:      truncateRunes(payload.Title, 60),
		School:     truncateRunes(payload.School, 60),
		EventCount: rendered.Events,
		Bytes:      len(rendered.Data),
		Backend:    s.backend.Name(),
		ObjectKey:  objectKey,
		CreatorIP:  options.IP,
		UserAgent:  truncateRunes(options.UA, 200),
		Warnings:   rendered.Warnings,
	}
	if err := s.store.put(record); err != nil {
		_ = s.backend.Delete(ctx, objectKey)
		return nil, err
	}
	linkURL := strings.TrimRight(options.BaseURL, "/") + "/s/" + record.Code + ".ics"
	if direct, err := s.backend.DirectGetURL(context.Background(), objectKey, options.TTL); err == nil && direct != "" {
		linkURL = direct
	}
	return &CreatedLink{
		Code:       record.Code,
		URL:        linkURL,
		ExpiresAt:  record.ExpiresAt,
		EventCount: record.EventCount,
		Bytes:      record.Bytes,
		Warnings:   record.Warnings,
		Backend:    record.Backend,
	}, nil
}

// Read 读取短链内容，不校验过期时间（调用方负责）。
func (s *Service) Read(ctx context.Context, code string) ([]byte, *Record, error) {
	record, err := s.store.Peek(code)
	if err != nil {
		return nil, nil, err
	}
	if record.ExpiresAt <= time.Now().Unix() {
		_ = s.Delete(ctx, code)
		return nil, nil, ErrNotFound
	}
	data, err := s.backend.Get(ctx, record.ObjectKey)
	if err != nil {
		if errors.Is(err, ErrNotFound) {
			_ = s.Delete(ctx, code)
			return nil, nil, ErrNotFound
		}
		return nil, nil, err
	}
	s.store.Touch(code)
	return data, record, nil
}

// Delete 删除短链与对象。
func (s *Service) Delete(ctx context.Context, code string) error {
	record, err := s.store.Peek(code)
	if err == nil {
		if err := s.backend.Delete(ctx, record.ObjectKey); err != nil &&
			!errors.Is(err, ErrNotFound) {
			return err
		}
	}
	return s.store.Delete(code)
}

// Purge 清理过期超过 grace 的记录。
func (s *Service) Purge(ctx context.Context, grace time.Duration) int {
	records := s.store.Expired(grace)
	removed := 0
	for _, record := range records {
		if err := s.Delete(ctx, record.Code); err == nil {
			removed++
		}
	}
	return removed
}

// Store 暴露元数据存储，供管理后台读取。
func (s *Service) Store() *Store { return s.store }

// PublicURL 返回对象直连地址；空串表示必须经本站代理。
func (s *Service) PublicURL(code string) string {
	return s.backend.PublicURL(code + ".ics")
}

// ShouldRedirect 表示短链是否应直接跳转到对象存储。
func (s *Service) ShouldRedirect() bool {
	if backend, ok := s.backend.(*s3Backend); ok {
		return backend.RedirectEnabled()
	}
	return false
}

// DirectURL 返回对象存储直连地址；本地后端返回 ErrDirectUnsupported。
func (s *Service) DirectURL(ctx context.Context, code string) (string, error) {
	record, err := s.store.Peek(code)
	if err != nil {
		return "", err
	}
	ttl := time.Until(time.Unix(record.ExpiresAt, 0))
	if ttl <= 0 {
		return "", ErrNotFound
	}
	return s.backend.DirectGetURL(ctx, record.ObjectKey, ttl)
}

func newCode() (string, error) {
	buffer := make([]byte, 16)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	return hex.EncodeToString(buffer), nil
}

func hostOf(baseURL string) string {
	trimmed := strings.TrimSpace(baseURL)
	trimmed = strings.TrimPrefix(trimmed, "https://")
	trimmed = strings.TrimPrefix(trimmed, "http://")
	if index := strings.IndexByte(trimmed, '/'); index >= 0 {
		trimmed = trimmed[:index]
	}
	if trimmed == "" {
		return "pear-schedule"
	}
	return trimmed
}

func truncateRunes(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return string(runes[:limit])
}
