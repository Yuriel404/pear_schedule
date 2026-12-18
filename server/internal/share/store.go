// Package share 实现本站分享码的存储与管理。
//
// 存储刻意用「一条记录一个文件」：没有数据库依赖，单文件可备份，重启即重建索引。
// 记录按需删除，过期记录由后台清理协程回收。
package share

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"sync"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/schedule"
)

var (
	// ErrNotFound 表示分享码不存在或已过期。
	ErrNotFound = errors.New("share: not found")
	// ErrGone 表示分享码已被管理员删除。
	ErrGone = errors.New("share: revoked")
	// ErrCodeExists 表示分享码已经完成创建。
	ErrCodeExists = errors.New("share: code already exists")
)

// payloadPrefix 是分享正文对象在内容存储中的键前缀。
const payloadPrefix = "payloads/"

// MaxDirectPayloadBytes 是预签名 POST 允许上传的正文大小上限。
const MaxDirectPayloadBytes = 256 << 10

// Record 是一条分享记录，直接以 JSON 落盘。
type Record struct {
	Code        string          `json:"code"`
	CreatedAt   int64           `json:"createdAt"`
	ExpiresAt   int64           `json:"expiresAt"`
	Owner       string          `json:"owner,omitempty"`
	Title       string          `json:"title,omitempty"`
	CourseCount int             `json:"courseCount"`
	Source      string          `json:"source,omitempty"`
	Views       int             `json:"views"`
	LastViewAt  int64           `json:"lastViewAt,omitempty"`
	CreatorIP   string          `json:"creatorIp,omitempty"`
	UserAgent   string          `json:"userAgent,omitempty"`
	Payload     json.RawMessage `json:"payload,omitempty"`
	PayloadKey  string          `json:"payloadKey,omitempty"`
}

// Summary 是列表视图，不含课表正文。
type Summary struct {
	Code        string `json:"code"`
	CreatedAt   int64  `json:"createdAt"`
	ExpiresAt   int64  `json:"expiresAt"`
	Owner       string `json:"owner,omitempty"`
	Title       string `json:"title,omitempty"`
	CourseCount int    `json:"courseCount"`
	Source      string `json:"source,omitempty"`
	Views       int    `json:"views"`
	Expired     bool   `json:"expired"`
}

// Stats 是管理后台概览。
type Stats struct {
	Total        int   `json:"total"`
	Active       int   `json:"active"`
	Expired      int   `json:"expired"`
	CreatedToday int   `json:"createdToday"`
	ViewsTotal   int   `json:"viewsTotal"`
	LastCreated  int64 `json:"lastCreated"`
}

// Store 是分享码存储。数据保存在对象存储后端，内存里保留索引。
type Store struct {
	backend contentstore.Backend
	mu      sync.RWMutex
	data    map[string]*Record
}

// NewStore 使用本地存储打开分享码数据，保留给测试和本地调用。
func NewStore(dir string) (*Store, error) {
	backend, err := contentstore.NewLocal("shares", dir)
	if err != nil {
		return nil, err
	}
	return NewStoreWithBackend(backend)
}

// NewStoreWithBackend 从指定后端加载全部分享记录并重建索引。
func NewStoreWithBackend(backend contentstore.Backend) (*Store, error) {
	if backend == nil {
		return nil, errors.New("share: 缺少存储后端")
	}
	store := &Store{backend: backend, data: make(map[string]*Record)}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	keys, err := backend.List(ctx, "")
	if err != nil {
		return nil, err
	}
	for _, key := range keys {
		if strings.HasPrefix(key, payloadPrefix) || !strings.HasSuffix(key, ".json") {
			continue
		}
		raw, err := backend.Get(ctx, key)
		if err != nil {
			continue
		}
		var record Record
		if err := json.Unmarshal(raw, &record); err != nil || record.Code == "" {
			continue
		}
		store.data[record.Code] = &record
	}
	return store, nil
}

// AllocateCode 生成一个当前未被占用的分享码，用于 S3 直传预分配。
func (s *Store) AllocateCode() (string, error) {
	for attempt := 0; attempt < 20; attempt++ {
		code, err := newCode()
		if err != nil {
			return "", err
		}
		s.mu.RLock()
		_, exists := s.data[code]
		s.mu.RUnlock()
		if !exists {
			return code, nil
		}
	}
	return "", errors.New("share: 分享码分配失败")
}

// PayloadObjectKey 返回某个分享码对应的最终正文对象键。
func PayloadObjectKey(code string) string { return payloadPrefix + code + ".json" }

// PayloadUploadKey 返回客户端预签名上传的临时对象键。
// 完成校验后服务端会把正文规范化写入 PayloadObjectKey，避免预签名上传
// 在有效期内再次改写已经审核过的正文。
func PayloadUploadKey(code string) string { return payloadPrefix + "uploads/" + code + ".json" }

// PresignPayloadPut 返回分享正文临时对象的预签名 POST 上传地址与字段。
// 存储端会强制拒绝超过 MaxDirectPayloadBytes 或非 application/json 的内容。
func (s *Store) PresignPayloadPut(ctx context.Context, code string, expires time.Duration) (string, map[string]string, error) {
	return s.backend.PresignedPost(ctx, PayloadUploadKey(code),
		"application/json", MaxDirectPayloadBytes, expires)
}

// PresignPayloadGet 返回正文对象的预签名下载地址。
func (s *Store) PresignPayloadGet(ctx context.Context, key string, expires time.Duration) (string, error) {
	return s.backend.PresignGet(ctx, key, expires)
}

// ReadUploadedPayload 读取客户端直传到临时对象的正文。
func (s *Store) ReadUploadedPayload(ctx context.Context, code string) ([]byte, error) {
	return s.backend.Get(ctx, PayloadUploadKey(code))
}

// ReadPayload 按对象键读取正文，供没有预签名能力的后端内联回退。
func (s *Store) ReadPayload(ctx context.Context, key string) ([]byte, error) {
	return s.backend.Get(ctx, key)
}

// DiscardUploadedPayload 删除未完成或校验失败的直传临时正文对象。
func (s *Store) DiscardUploadedPayload(ctx context.Context, code string) error {
	return s.backend.Delete(ctx, PayloadUploadKey(code))
}

// CreateWithPayloadKey 保存服务端已校验的正文对象，并登记不含正文的分享元数据。
func (s *Store) CreateWithPayloadKey(ctx context.Context, code string, payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent string) (*Record, error) {
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		return nil, err
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	s.mu.RLock()
	_, exists := s.data[code]
	s.mu.RUnlock()
	if exists {
		return nil, ErrCodeExists
	}
	payloadKey := PayloadObjectKey(code)
	if err := s.backend.Put(ctx, payloadKey, body, "application/json; charset=utf-8"); err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code:        code,
		CreatedAt:   now.Unix(),
		ExpiresAt:   now.Add(ttl).Unix(),
		Owner:       truncateRunes(strings.TrimSpace(owner), 40),
		Title:       truncateRunes(payload.Title, 60),
		CourseCount: len(payload.Courses),
		Source:      payload.Source,
		CreatorIP:   ip,
		UserAgent:   truncateRunes(userAgent, 200),
		PayloadKey:  payloadKey,
	}
	s.mu.Lock()
	if _, exists := s.data[code]; exists {
		s.mu.Unlock()
		return nil, ErrCodeExists
	}
	s.data[code] = record
	s.mu.Unlock()
	if err := s.persist(record); err != nil {
		s.mu.Lock()
		delete(s.data, code)
		s.mu.Unlock()
		_ = s.backend.Delete(ctx, payloadKey)
		return nil, err
	}
	return record, nil
}

// BackendName 返回当前存储驱动名。
func (s *Store) BackendName() string { return s.backend.Name() }

// SwitchBackend 把当前内存中的全部记录复制到新后端，再切换写入目标。
// 复制过程中任一对象失败则保持旧后端不变；旧后端的数据保留作为回滚余量。
func (s *Store) SwitchBackend(ctx context.Context, next contentstore.Backend) error {
	if next == nil {
		return errors.New("share: 缺少新的存储后端")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, record := range s.data {
		body, err := json.Marshal(record)
		if err != nil {
			return err
		}
		if err := next.Put(ctx, record.Code+".json", body, "application/json; charset=utf-8"); err != nil {
			return err
		}
		if record.PayloadKey != "" {
			payload, err := s.backend.Get(ctx, record.PayloadKey)
			if err != nil {
				return err
			}
			if err := next.Put(ctx, record.PayloadKey, payload, "application/json; charset=utf-8"); err != nil {
				return err
			}
		}
	}
	s.backend = next
	return nil
}

func newCode() (string, error) {
	buffer := make([]byte, 16)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	return hex.EncodeToString(buffer), nil
}

// Create 保存一次分享，返回记录。
func (s *Store) Create(payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent string) (*Record, error) {
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		return nil, err
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	code, err := newCode()
	if err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code:        code,
		CreatedAt:   now.Unix(),
		ExpiresAt:   now.Add(ttl).Unix(),
		Owner:       truncateRunes(strings.TrimSpace(owner), 40),
		Title:       truncateRunes(payload.Title, 60),
		CourseCount: len(payload.Courses),
		Source:      payload.Source,
		CreatorIP:   ip,
		UserAgent:   truncateRunes(userAgent, 200),
		Payload:     body,
	}
	s.mu.Lock()
	s.data[code] = record
	s.mu.Unlock()
	if err := s.persist(record); err != nil {
		s.mu.Lock()
		delete(s.data, code)
		s.mu.Unlock()
		return nil, err
	}
	return record, nil
}

// Get 读取一条记录并累加浏览次数。
func (s *Store) Get(code string) (*Record, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	s.mu.Lock()
	record, ok := s.data[code]
	if !ok {
		s.mu.Unlock()
		return nil, ErrNotFound
	}
	if record.ExpiresAt <= time.Now().Unix() {
		s.mu.Unlock()
		s.Delete(code)
		return nil, ErrNotFound
	}
	record.Views++
	record.LastViewAt = time.Now().Unix()
	snapshot := *record
	s.mu.Unlock()
	_ = s.persist(&snapshot)
	return &snapshot, nil
}

// Peek 读取记录但不计次，供管理后台查看。
func (s *Store) Peek(code string) (*Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	record, ok := s.data[strings.ToLower(strings.TrimSpace(code))]
	if !ok {
		return nil, ErrNotFound
	}
	snapshot := *record
	return &snapshot, nil
}

// Delete 删除一条记录；如果正文单独存放，一并删除正文对象。
func (s *Store) Delete(code string) error {
	code = strings.ToLower(strings.TrimSpace(code))
	s.mu.Lock()
	defer s.mu.Unlock()
	record, exists := s.data[code]
	if !exists {
		return nil
	}
	if record.PayloadKey != "" {
		if err := s.backend.Delete(context.Background(), record.PayloadKey); err != nil {
			return err
		}
	}
	if err := s.backend.Delete(context.Background(), code+".json"); err != nil {
		return err
	}
	delete(s.data, code)
	return nil
}

// List 按创建时间倒序返回摘要，可按关键字过滤（分享码、昵称、课表名）。
func (s *Store) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	s.mu.RLock()
	items := make([]Summary, 0, len(s.data))
	now := time.Now().Unix()
	for _, record := range s.data {
		if query != "" &&
			!strings.Contains(strings.ToLower(record.Code), query) &&
			!strings.Contains(strings.ToLower(record.Owner), query) &&
			!strings.Contains(strings.ToLower(record.Title), query) {
			continue
		}
		items = append(items, Summary{
			Code:        record.Code,
			CreatedAt:   record.CreatedAt,
			ExpiresAt:   record.ExpiresAt,
			Owner:       record.Owner,
			Title:       record.Title,
			CourseCount: record.CourseCount,
			Source:      record.Source,
			Views:       record.Views,
			Expired:     record.ExpiresAt <= now,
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

// Stats 返回概览数据。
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
		stats.ViewsTotal += record.Views
		if record.CreatedAt > stats.LastCreated {
			stats.LastCreated = record.CreatedAt
		}
	}
	return stats
}

// PurgeExpired 删除过期记录，返回删除条数。
func (s *Store) PurgeExpired(grace time.Duration) int {
	now := time.Now().Unix() - int64(grace.Seconds())
	s.mu.RLock()
	codes := make([]string, 0)
	for code, record := range s.data {
		if record.ExpiresAt < now {
			codes = append(codes, code)
		}
	}
	s.mu.RUnlock()
	for _, code := range codes {
		_ = s.Delete(code)
	}
	return len(codes)
}

func (s *Store) persist(record *Record) error {
	body, err := json.Marshal(record)
	if err != nil {
		return err
	}
	return s.backend.Put(context.Background(), record.Code+".json", body,
		"application/json; charset=utf-8")
}

func truncateRunes(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return string(runes[:limit])
}

// Preview 生成一行课程摘要，供后台列表展示。
func Preview(payload json.RawMessage) string {
	var value schedule.Payload
	if err := json.Unmarshal(payload, &value); err != nil {
		return ""
	}
	titles := make([]string, 0, 5)
	seen := make(map[string]struct{}, len(value.Courses))
	for _, course := range value.Courses {
		if _, ok := seen[course.Title]; ok {
			continue
		}
		seen[course.Title] = struct{}{}
		titles = append(titles, course.Title)
		if len(titles) == 5 {
			break
		}
	}
	if len(titles) == 0 {
		return ""
	}
	return fmt.Sprintf("%d 门课：%s", len(seen), strings.Join(titles, "、"))
}
