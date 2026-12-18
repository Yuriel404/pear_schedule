// Package share 实现本站分享码的元数据与正文存储。
//
// 元数据保存在 SQLite；课表正文仍是对象存储中的 JSON（本地目录或 S3），
// 两者通过 payload_key 关联。旧版一条一个 JSON 文件的记录会在启动时迁移。
package share

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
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

// Record 是一条分享记录。Payload 只在读取/迁移兼容场景使用，数据库记录只保存 PayloadKey。
type Record struct {
	Code           string          `json:"code"`
	CreatedAt      int64           `json:"createdAt"`
	ExpiresAt      int64           `json:"expiresAt"`
	Owner          string          `json:"owner,omitempty"`
	Title          string          `json:"title,omitempty"`
	CourseCount    int             `json:"courseCount"`
	Source         string          `json:"source,omitempty"`
	Views          int             `json:"views"`
	LastViewAt     int64           `json:"lastViewAt,omitempty"`
	CreatorIP      string          `json:"creatorIp,omitempty"`
	UserAgent      string          `json:"userAgent,omitempty"`
	Payload        json.RawMessage `json:"payload,omitempty"`
	PayloadKey     string          `json:"payloadKey,omitempty"`
	OwnerUserID    string          `json:"-"`
	OwnerStudentID string          `json:"-"`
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

// Store 是分享码存储：元数据在 SQLite，正文在 contentstore 后端。
type Store struct {
	db      *sql.DB
	mu      sync.RWMutex
	backend contentstore.Backend
}

// NewStore 打开分享码存储并迁移旧版 JSON 元数据。
func NewStore(db *sql.DB, backend contentstore.Backend) (*Store, error) {
	if db == nil || backend == nil {
		return nil, errors.New("share: 缺少数据库或存储后端")
	}
	store := &Store{db: db, backend: backend}
	if err := store.migrateLegacy(context.Background()); err != nil {
		return nil, err
	}
	return store, nil
}

func (s *Store) currentBackend() contentstore.Backend {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.backend
}

// migrateLegacy 把旧版存放在内容后端根目录的 <code>.json 元数据搬到 SQLite，
// 并把正文写入 payloads/<code>.json。新版本元数据不再写内容后端。
func (s *Store) migrateLegacy(ctx context.Context) error {
	migrated, err := database.HasMeta(s.db, "migrated_share_json_v1")
	if err != nil {
		return err
	}
	if migrated {
		return nil
	}
	backend := s.currentBackend()
	keys, err := backend.List(ctx, "")
	if err != nil {
		return err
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
		payloadKey := record.PayloadKey
		if payloadKey == "" && len(record.Payload) > 0 {
			payloadKey = PayloadObjectKey(record.Code)
			if err := backend.Put(ctx, payloadKey, record.Payload,
				"application/json; charset=utf-8"); err != nil {
				return err
			}
		}
		if payloadKey == "" {
			continue
		}
		if err := s.insertRecord(ctx, &Record{
			Code: record.Code, CreatedAt: record.CreatedAt, ExpiresAt: record.ExpiresAt,
			Owner: record.Owner, Title: record.Title, CourseCount: record.CourseCount,
			Source: record.Source, Views: record.Views, LastViewAt: record.LastViewAt,
			CreatorIP: record.CreatorIP, UserAgent: record.UserAgent, PayloadKey: payloadKey,
		}); err != nil && !errors.Is(err, ErrCodeExists) {
			return err
		}
		_ = backend.Delete(ctx, key)
	}
	return database.SetMeta(s.db, "migrated_share_json_v1", "1")
}

// AllocateCode 生成一个当前未被占用的分享码，用于直传预分配。
func (s *Store) AllocateCode() (string, error) {
	for attempt := 0; attempt < 20; attempt++ {
		code, err := newCode()
		if err != nil {
			return "", err
		}
		var one int
		err = s.db.QueryRow(`SELECT 1 FROM shares WHERE code = ?`, code).Scan(&one)
		if errors.Is(err, sql.ErrNoRows) {
			return code, nil
		}
		if err != nil {
			return "", err
		}
	}
	return "", errors.New("share: 分享码分配失败")
}

// PayloadObjectKey 返回某个分享码对应的最终正文对象键。
func PayloadObjectKey(code string) string { return payloadPrefix + code + ".json" }

// PayloadUploadKey 返回客户端预签名上传的临时对象键。
func PayloadUploadKey(code string) string { return payloadPrefix + "uploads/" + code + ".json" }

// PresignPayloadPut 返回分享正文临时对象的预签名 POST 上传地址与字段。
func (s *Store) PresignPayloadPut(ctx context.Context, code string, expires time.Duration) (string, map[string]string, error) {
	return s.currentBackend().PresignedPost(ctx, PayloadUploadKey(code),
		"application/json", MaxDirectPayloadBytes, expires)
}

// PresignPayloadGet 返回正文对象的预签名下载地址。
func (s *Store) PresignPayloadGet(ctx context.Context, key string, expires time.Duration) (string, error) {
	return s.currentBackend().PresignGet(ctx, key, expires)
}

// ReadUploadedPayload 读取客户端直传到临时对象的正文。
func (s *Store) ReadUploadedPayload(ctx context.Context, code string) ([]byte, error) {
	return s.currentBackend().Get(ctx, PayloadUploadKey(code))
}

// ReadPayload 按对象键读取正文，供没有预签名能力的后端内联回退。
func (s *Store) ReadPayload(ctx context.Context, key string) ([]byte, error) {
	return s.currentBackend().Get(ctx, key)
}

// DiscardUploadedPayload 删除未完成或校验失败的直传临时正文对象。
func (s *Store) DiscardUploadedPayload(ctx context.Context, code string) error {
	return s.currentBackend().Delete(ctx, PayloadUploadKey(code))
}

// CreateWithPayloadKey 保存服务端已校验的正文对象，并登记不含正文的分享元数据。
func (s *Store) CreateWithPayloadKey(ctx context.Context, code string, payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent string) (*Record, error) {
	return s.CreateWithPayloadKeyAs(ctx, code, payload, ttl, owner, ip, userAgent, "", "")
}

// CreateWithPayloadKeyAs 与 CreateWithPayloadKey 相同，同时记录已登录用户身份。
func (s *Store) CreateWithPayloadKeyAs(ctx context.Context, code string, payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent, userID, studentID string) (*Record, error) {
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		return nil, err
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code: code, CreatedAt: now.Unix(), ExpiresAt: now.Add(ttl).Unix(),
		Owner: truncateRunes(strings.TrimSpace(owner), 40),
		Title: truncateRunes(payload.Title, 60), CourseCount: len(payload.Courses),
		Source: payload.Source, CreatorIP: ip,
		UserAgent:      truncateRunes(userAgent, 200),
		PayloadKey:     PayloadObjectKey(code),
		OwnerUserID:    userID,
		OwnerStudentID: studentID,
	}
	if err := s.insertWithPayload(ctx, record, body); err != nil {
		return nil, err
	}
	return record, nil
}

// insertWithPayload 在同一数据库事务内检查唯一码、写正文对象并插入元数据。
// 查询失败或唯一冲突时删除已写入的对象，避免留下接管冲突的正文。
func (s *Store) insertWithPayload(ctx context.Context, record *Record, payload []byte) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	var one int
	err = tx.QueryRowContext(ctx, `SELECT 1 FROM shares WHERE code = ?`, record.Code).Scan(&one)
	if err == nil {
		return ErrCodeExists
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return err
	}
	backend := s.currentBackend()
	if err := backend.Put(ctx, record.PayloadKey, payload, "application/json; charset=utf-8"); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO shares (code, created_at, expires_at, owner, title, course_count,
			source, views, last_view_at, creator_ip, user_agent, payload_key,
			owner_user_id, owner_student_id)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		record.Code, record.CreatedAt, record.ExpiresAt, record.Owner, record.Title,
		record.CourseCount, record.Source, record.Views, record.LastViewAt,
		record.CreatorIP, record.UserAgent, record.PayloadKey,
		record.OwnerUserID, record.OwnerStudentID); err != nil {
		_ = backend.Delete(ctx, record.PayloadKey)
		return err
	}
	if err := tx.Commit(); err != nil {
		_ = backend.Delete(ctx, record.PayloadKey)
		return err
	}
	return nil
}

func (s *Store) insertRecord(ctx context.Context, record *Record) error {
	_, err := s.db.ExecContext(ctx, `
		INSERT INTO shares (code, created_at, expires_at, owner, title, course_count,
			source, views, last_view_at, creator_ip, user_agent, payload_key,
			owner_user_id, owner_student_id)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		record.Code, record.CreatedAt, record.ExpiresAt, record.Owner, record.Title,
		record.CourseCount, record.Source, record.Views, record.LastViewAt,
		record.CreatorIP, record.UserAgent, record.PayloadKey,
		record.OwnerUserID, record.OwnerStudentID)
	if isUniqueConstraint(err) {
		return ErrCodeExists
	}
	return err
}

func isUniqueConstraint(err error) bool {
	return err != nil && strings.Contains(strings.ToUpper(err.Error()), "UNIQUE CONSTRAINT")
}

// BackendName 返回当前存储驱动名。
func (s *Store) BackendName() string { return s.currentBackend().Name() }

// SwitchBackend 把数据库引用的全部正文对象复制到新后端，再切换读写目标。
func (s *Store) SwitchBackend(ctx context.Context, next contentstore.Backend) error {
	if next == nil {
		return errors.New("share: 缺少新的存储后端")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	rows, err := s.db.QueryContext(ctx, `SELECT DISTINCT payload_key FROM shares WHERE payload_key <> ''`)
	if err != nil {
		return err
	}
	keys := make([]string, 0)
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			_ = rows.Close()
			return err
		}
		keys = append(keys, key)
	}
	if err := rows.Err(); err != nil {
		_ = rows.Close()
		return err
	}
	_ = rows.Close()
	for _, key := range keys {
		payload, err := s.backend.Get(ctx, key)
		if err != nil {
			if errors.Is(err, contentstore.ErrNotFound) {
				continue
			}
			return err
		}
		if err := next.Put(ctx, key, payload, "application/json; charset=utf-8"); err != nil {
			return err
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

// Create 保存一次分享，返回记录（正文写入对象存储）。
func (s *Store) Create(payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent string) (*Record, error) {
	return s.CreateAs(payload, ttl, owner, ip, userAgent, "", "")
}

// CreateAs 保存一次带可信身份的分享；owner 仍是客户端可选的展示名。
func (s *Store) CreateAs(payload *schedule.Payload, ttl time.Duration, owner, ip, userAgent, userID, studentID string) (*Record, error) {
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		return nil, err
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}
	code, err := s.AllocateCode()
	if err != nil {
		return nil, err
	}
	now := time.Now()
	record := &Record{
		Code: code, CreatedAt: now.Unix(), ExpiresAt: now.Add(ttl).Unix(),
		Owner: truncateRunes(strings.TrimSpace(owner), 40),
		Title: truncateRunes(payload.Title, 60), CourseCount: len(payload.Courses),
		Source: payload.Source, CreatorIP: ip,
		UserAgent:      truncateRunes(userAgent, 200),
		PayloadKey:     PayloadObjectKey(code),
		OwnerUserID:    userID,
		OwnerStudentID: studentID,
	}
	if err := s.insertWithPayload(context.Background(), record, body); err != nil {
		return nil, err
	}
	return record, nil
}

func scanRecord(scanner interface{ Scan(...any) error }) (*Record, error) {
	record := &Record{}
	err := scanner.Scan(
		&record.Code, &record.CreatedAt, &record.ExpiresAt, &record.Owner,
		&record.Title, &record.CourseCount, &record.Source, &record.Views,
		&record.LastViewAt, &record.CreatorIP, &record.UserAgent, &record.PayloadKey,
		&record.OwnerUserID, &record.OwnerStudentID,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	return record, nil
}

const shareColumns = `code, created_at, expires_at, owner, title, course_count, source,
	views, last_view_at, creator_ip, user_agent, payload_key, owner_user_id, owner_student_id`

// Get 读取一条记录并原子累加浏览次数。
func (s *Store) Get(code string) (*Record, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	now := time.Now().Unix()
	tx, err := s.db.Begin()
	if err != nil {
		return nil, err
	}
	defer func() { _ = tx.Rollback() }()
	result, err := tx.Exec(`UPDATE shares SET views = views + 1, last_view_at = ?
		WHERE code = ? AND expires_at > ?`, now, code, now)
	if err != nil {
		return nil, err
	}
	affected, err := result.RowsAffected()
	if err != nil {
		return nil, err
	}
	if affected == 0 {
		_ = tx.Rollback()
		var expires int64
		err := s.db.QueryRow(`SELECT expires_at FROM shares WHERE code = ?`, code).Scan(&expires)
		if err == nil && expires <= now {
			_ = s.Delete(code)
		}
		return nil, ErrNotFound
	}
	record, err := scanRecord(tx.QueryRow(`SELECT `+shareColumns+` FROM shares WHERE code = ?`, code))
	if err != nil {
		return nil, err
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	return record, nil
}

// Peek 读取记录但不计次，供管理后台与完成登记检查。
func (s *Store) Peek(code string) (*Record, error) {
	code = strings.ToLower(strings.TrimSpace(code))
	return scanRecord(s.db.QueryRow(`SELECT `+shareColumns+` FROM shares WHERE code = ?`, code))
}

// Delete 删除一条记录；先删数据库行，再清理正文对象。
func (s *Store) Delete(code string) error {
	code = strings.ToLower(strings.TrimSpace(code))
	var payloadKey string
	err := s.db.QueryRow(`SELECT payload_key FROM shares WHERE code = ?`, code).Scan(&payloadKey)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if _, err := s.db.Exec(`DELETE FROM shares WHERE code = ?`, code); err != nil {
		return err
	}
	if payloadKey != "" {
		if err := s.currentBackend().Delete(context.Background(), payloadKey); err != nil &&
			!errors.Is(err, contentstore.ErrNotFound) {
			return err
		}
	}
	return nil
}

func escapeLike(text string) string {
	replacer := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)
	return replacer.Replace(text)
}

// List 按创建时间倒序返回摘要，可按关键字过滤（分享码、昵称、课表名）。
func (s *Store) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	where := "1=1"
	args := make([]any, 0, 4)
	if query != "" {
		pattern := "%" + escapeLike(query) + "%"
		where = `(LOWER(code) LIKE ? ESCAPE '\' OR LOWER(owner) LIKE ? ESCAPE '\'
			OR LOWER(title) LIKE ? ESCAPE '\')`
		args = append(args, pattern, pattern, pattern)
	}
	var total int
	if err := s.db.QueryRow(`SELECT COUNT(*) FROM shares WHERE `+where, args...).Scan(&total); err != nil {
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
		course_count, source, views FROM shares WHERE `+where+`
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
			&item.Title, &item.CourseCount, &item.Source, &item.Views); err != nil {
			return []Summary{}, total
		}
		item.Expired = item.ExpiresAt <= now
		items = append(items, item)
	}
	return items, total
}

// Stats 返回概览数据。
func (s *Store) Stats() Stats {
	now := time.Now()
	startOfDay := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location()).Unix()
	stats := Stats{}
	err := s.db.QueryRow(`SELECT COUNT(*),
		COALESCE(SUM(CASE WHEN expires_at <= ? THEN 1 ELSE 0 END), 0),
		COALESCE(SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END), 0),
		COALESCE(SUM(views), 0), COALESCE(MAX(created_at), 0)
		FROM shares`, now.Unix(), startOfDay).Scan(
		&stats.Total, &stats.Expired, &stats.CreatedToday, &stats.ViewsTotal, &stats.LastCreated)
	if err != nil {
		return Stats{}
	}
	stats.Active = stats.Total - stats.Expired
	return stats
}

// PurgeExpired 删除过期记录，返回删除条数。
func (s *Store) PurgeExpired(grace time.Duration) int {
	cutoff := time.Now().Unix() - int64(grace.Seconds())
	rows, err := s.db.Query(`SELECT code FROM shares WHERE expires_at < ?`, cutoff)
	if err != nil {
		return 0
	}
	codes := make([]string, 0)
	for rows.Next() {
		var code string
		if rows.Scan(&code) == nil {
			codes = append(codes, code)
		}
	}
	_ = rows.Close()
	for _, code := range codes {
		_ = s.Delete(code)
	}
	return len(codes)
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
