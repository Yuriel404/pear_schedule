package ics

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"njshare/internal/schedule"
)

// ErrNotFound 表示短链不存在或已过期。
var ErrNotFound = errors.New("ics: 短链不存在或已过期")

// Record 是一条 .ics 短链的元数据。文件本体在存储后端，这里只记索引。
type Record struct {
	Code           string   `json:"code"`
	CreatedAt      int64    `json:"createdAt"`
	ExpiresAt      int64    `json:"expiresAt"`
	Owner          string   `json:"owner,omitempty"`
	Title          string   `json:"title,omitempty"`
	School         string   `json:"school,omitempty"`
	EventCount     int      `json:"eventCount"`
	Bytes          int      `json:"bytes"`
	Backend        string   `json:"backend"`
	ObjectKey      string   `json:"objectKey"`
	Views          int      `json:"views"`
	LastViewAt     int64    `json:"lastViewAt,omitempty"`
	CreatorIP      string   `json:"creatorIp,omitempty"`
	UserAgent      string   `json:"userAgent,omitempty"`
	Warnings       []string `json:"warnings,omitempty"`
	OwnerUserID    string   `json:"-"`
	OwnerStudentID string   `json:"-"`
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

// Store 保存短链元数据；对象本体仍由存储后端保存。
type Store struct {
	db *sql.DB
}

// NewStore 打开短链元数据表，并把旧版 data/ics-links/*.json 迁移到 SQLite。
func NewStore(db *sql.DB, dataDir string) (*Store, error) {
	if db == nil {
		return nil, errors.New("ics: 缺少数据库")
	}
	store := &Store{db: db}
	if err := store.migrateLegacy(dataDir); err != nil {
		return nil, err
	}
	return store, nil
}

func (s *Store) migrateLegacy(dataDir string) error {
	root := filepath.Join(dataDir, "ics-links")
	entries, err := os.ReadDir(root)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".json") {
			continue
		}
		path := filepath.Join(root, entry.Name())
		raw, err := os.ReadFile(path)
		if err != nil {
			continue
		}
		var record Record
		if err := json.Unmarshal(raw, &record); err != nil || record.Code == "" {
			continue
		}
		if err := s.put(&record); err != nil {
			return err
		}
		_ = os.Remove(path)
	}
	return nil
}

func (s *Store) put(record *Record) error {
	warnings, err := json.Marshal(record.Warnings)
	if err != nil {
		return err
	}
	_, err = s.db.Exec(`
		INSERT INTO ics_links (code, created_at, expires_at, owner, title, school,
			event_count, bytes, backend, object_key, views, last_view_at,
			creator_ip, user_agent, warnings_json, owner_user_id, owner_student_id)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT(code) DO UPDATE SET
			expires_at = excluded.expires_at, owner = excluded.owner, title = excluded.title,
			school = excluded.school, event_count = excluded.event_count, bytes = excluded.bytes,
			backend = excluded.backend, object_key = excluded.object_key, views = excluded.views,
			last_view_at = excluded.last_view_at, creator_ip = excluded.creator_ip,
			user_agent = excluded.user_agent, warnings_json = excluded.warnings_json,
			owner_user_id = excluded.owner_user_id, owner_student_id = excluded.owner_student_id`,
		record.Code, record.CreatedAt, record.ExpiresAt, record.Owner, record.Title,
		record.School, record.EventCount, record.Bytes, record.Backend, record.ObjectKey,
		record.Views, record.LastViewAt, record.CreatorIP, record.UserAgent, string(warnings),
		record.OwnerUserID, record.OwnerStudentID)
	return err
}

const icsColumns = `code, created_at, expires_at, owner, title, school, event_count,
	bytes, backend, object_key, views, last_view_at, creator_ip, user_agent, warnings_json,
	owner_user_id, owner_student_id`

func scanICSRecord(scanner interface{ Scan(...any) error }) (*Record, error) {
	record := &Record{}
	var warnings string
	err := scanner.Scan(&record.Code, &record.CreatedAt, &record.ExpiresAt, &record.Owner,
		&record.Title, &record.School, &record.EventCount, &record.Bytes, &record.Backend,
		&record.ObjectKey, &record.Views, &record.LastViewAt, &record.CreatorIP,
		&record.UserAgent, &warnings, &record.OwnerUserID, &record.OwnerStudentID)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if warnings != "" {
		_ = json.Unmarshal([]byte(warnings), &record.Warnings)
	}
	return record, nil
}

// Peek 读取元数据，不计次。
func (s *Store) Peek(code string) (*Record, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	return scanICSRecord(s.db.QueryRow(`SELECT `+icsColumns+` FROM ics_links WHERE code = ?`, code))
}

// Touch 累加浏览次数。
func (s *Store) Touch(code string) {
	code = strings.ToLower(strings.TrimSpace(code))
	_, _ = s.db.Exec(`UPDATE ics_links SET views = views + 1, last_view_at = ? WHERE code = ?`,
		time.Now().Unix(), code)
}

// Delete 删除元数据与记录；不负责删除存储对象。
func (s *Store) Delete(code string) error {
	code = strings.ToLower(strings.TrimSpace(code))
	_, err := s.db.Exec(`DELETE FROM ics_links WHERE code = ?`, code)
	return err
}

func escapeICSLike(text string) string {
	replacer := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)
	return replacer.Replace(text)
}

// List 返回摘要，按创建时间倒序。
func (s *Store) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	where := "1=1"
	args := make([]any, 0, 3)
	if query != "" {
		pattern := "%" + escapeICSLike(query) + "%"
		where = `(LOWER(code) LIKE ? ESCAPE '\' OR LOWER(owner) LIKE ? ESCAPE '\'
			OR LOWER(title) LIKE ? ESCAPE '\')`
		args = append(args, pattern, pattern, pattern)
	}
	var total int
	if err := s.db.QueryRow(`SELECT COUNT(*) FROM ics_links WHERE `+where, args...).Scan(&total); err != nil {
		return []Summary{}, 0
	}
	if total == 0 || offset >= total {
		return []Summary{}, total
	}
	if limit <= 0 {
		limit = total
	}
	args = append(args, limit, offset)
	rows, err := s.db.Query(`SELECT code, created_at, expires_at, owner, title,
		event_count, bytes, backend, views FROM ics_links WHERE `+where+`
		ORDER BY created_at DESC, code ASC LIMIT ? OFFSET ?`, args...)
	if err != nil {
		return []Summary{}, total
	}
	defer rows.Close()
	now := time.Now().Unix()
	items := make([]Summary, 0, limit)
	for rows.Next() {
		var item Summary
		if err := rows.Scan(&item.Code, &item.CreatedAt, &item.ExpiresAt, &item.Owner,
			&item.Title, &item.EventCount, &item.Bytes, &item.Backend, &item.Views); err != nil {
			return []Summary{}, total
		}
		item.Expired = item.ExpiresAt <= now
		items = append(items, item)
	}
	return items, total
}

// Stats 返回概览。
func (s *Store) Stats() Stats {
	now := time.Now()
	startOfDay := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location()).Unix()
	stats := Stats{}
	err := s.db.QueryRow(`SELECT COUNT(*),
		COALESCE(SUM(CASE WHEN expires_at <= ? THEN 1 ELSE 0 END), 0),
		COALESCE(SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END), 0),
		COALESCE(SUM(event_count), 0), COALESCE(SUM(bytes), 0)
		FROM ics_links`, now.Unix(), startOfDay).Scan(
		&stats.Total, &stats.Expired, &stats.CreatedToday, &stats.EventsTotal, &stats.BytesTotal)
	if err != nil {
		return Stats{}
	}
	stats.Active = stats.Total - stats.Expired
	return stats
}

// Expired 返回过期超过 grace 的记录。
func (s *Store) Expired(grace time.Duration) []Record {
	cutoff := time.Now().Add(-grace).Unix()
	rows, err := s.db.Query(`SELECT `+icsColumns+` FROM ics_links WHERE expires_at < ?`, cutoff)
	if err != nil {
		return nil
	}
	defer rows.Close()
	out := make([]Record, 0)
	for rows.Next() {
		record, err := scanICSRecord(rows)
		if err != nil {
			continue
		}
		out = append(out, *record)
	}
	return out
}

// Service 组合元数据、渲染与存储后端。
type Service struct {
	store   *Store
	mu      sync.RWMutex
	backend Backend
	config  *StorageStore
	dataDir string
}

func (s *Service) currentBackend() Backend {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.backend
}

// NewService 构造服务；存储配置不可用时退回本地目录，保证功能不整体失效。
func NewService(db *sql.DB, dataDir string, config *StorageStore) (*Service, error) {
	store, err := NewStore(db, dataDir)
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
	s.mu.Lock()
	s.backend = backend
	s.mu.Unlock()
	return nil
}

// BackendName 返回当前后端名。
func (s *Service) BackendName() string { return s.currentBackend().Name() }

// CreateOptions 是创建短链的参数。
type CreateOptions struct {
	Owner string
	TTL   time.Duration
	IP    string
	UA    string
	// UserID/StudentID 是已验证的用户中心身份；匿名调用方留空。
	UserID    string
	StudentID string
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
	backend := s.currentBackend()
	if err := backend.Put(ctx, objectKey, rendered.Data, CalendarContentType,
		PutOptions{ContentDisposition: calendarDisposition}); err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code:           code,
		CreatedAt:      now.Unix(),
		ExpiresAt:      now.Add(options.TTL).Unix(),
		Owner:          truncateRunes(strings.TrimSpace(options.Owner), 40),
		Title:          truncateRunes(payload.Title, 60),
		School:         truncateRunes(payload.School, 60),
		EventCount:     rendered.Events,
		Bytes:          len(rendered.Data),
		Backend:        backend.Name(),
		ObjectKey:      objectKey,
		CreatorIP:      options.IP,
		UserAgent:      truncateRunes(options.UA, 200),
		Warnings:       rendered.Warnings,
		OwnerUserID:    options.UserID,
		OwnerStudentID: options.StudentID,
	}
	if err := s.store.put(record); err != nil {
		_ = backend.Delete(ctx, objectKey)
		return nil, err
	}
	linkURL := strings.TrimRight(options.BaseURL, "/") + "/s/" + record.Code + ".ics"
	if direct, err := backend.DirectGetURL(context.Background(), objectKey, options.TTL); err == nil && direct != "" {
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
	data, err := s.currentBackend().Get(ctx, record.ObjectKey)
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
	backend := s.currentBackend()
	record, err := s.store.Peek(code)
	if err == nil {
		if err := backend.Delete(ctx, record.ObjectKey); err != nil &&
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
	return s.currentBackend().PublicURL(code + ".ics")
}

// ShouldRedirect 表示短链是否应直接跳转到对象存储。
func (s *Service) ShouldRedirect() bool {
	if backend, ok := s.currentBackend().(*s3Backend); ok {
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
	return s.currentBackend().DirectGetURL(ctx, record.ObjectKey, ttl)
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
