// Package share 实现本站分享码的存储与管理。
//
// 存储刻意用「一条记录一个文件」：没有数据库依赖，单文件可备份，重启即重建索引。
// 记录按需删除，过期记录由后台清理协程回收。
package share

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"njshare/internal/schedule"
)

var (
	// ErrNotFound 表示分享码不存在或已过期。
	ErrNotFound = errors.New("share: not found")
	// ErrGone 表示分享码已被管理员删除。
	ErrGone = errors.New("share: revoked")
)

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
	Payload     json.RawMessage `json:"payload"`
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

// Store 是分享码存储。
type Store struct {
	dir  string
	mu   sync.RWMutex
	data map[string]*Record
}

// NewStore 打开（必要时创建）存储目录并重建索引。
func NewStore(dir string) (*Store, error) {
	sharesDir := filepath.Join(dir, "shares")
	if err := os.MkdirAll(sharesDir, 0o750); err != nil {
		return nil, err
	}
	store := &Store{dir: sharesDir, data: make(map[string]*Record)}
	entries, err := os.ReadDir(sharesDir)
	if err != nil {
		return nil, err
	}
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(sharesDir, entry.Name()))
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

// Delete 删除一条记录。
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
	final := filepath.Join(s.dir, record.Code+".json")
	temp := final + ".tmp"
	if err := os.WriteFile(temp, body, 0o640); err != nil {
		return err
	}
	if err := os.Rename(temp, final); err != nil {
		_ = os.Remove(temp)
		return err
	}
	return nil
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
