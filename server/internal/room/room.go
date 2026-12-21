// Package room 实现「一起找时间」的房间：多人用 8 位数字房间号和 4 位 PIN 加入，
// 各自上传课表快照，任一成员拉取全量后在本地计算共同空闲。
//
// 房间与成员元数据保存在 SQLite；课表快照仍是对象存储中的 JSON，通过 snapshot_key 关联。
package room

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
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

	"golang.org/x/crypto/bcrypt"
)

// 房间容量与有效期上限。
const (
	MaxMembers       = 12
	MaxSnapshotBytes = 256 << 10
	MaxCourses       = 500
	snapshotPrefix   = "snapshots/"

	// LifetimeDefault 表示不指定有效期，沿用服务端默认的 RoomTTLMinutes。
	LifetimeDefault = -1
	// LifetimePermanent 表示永久有效，落库为 expires_at = 0。
	LifetimePermanent  = 0
	MinLifetimeMinutes = 15
	MaxLifetimeMinutes = 30 * 24 * 60
	// MaxPermanentPerUser 限制同一账号最多保留的永久房间数。
	// 匿名模式下没有可信账号标识，由接口限流兜底。
	MaxPermanentPerUser = 3
)

var (
	// ErrNotFound 表示房间不存在或已过期。
	ErrNotFound = errors.New("room: 房间不存在或已过期")
	// ErrFull 表示房间人数已满。
	ErrFull = errors.New("room: 房间人数已满")
	// ErrNicknameTaken 表示昵称重复。
	ErrNicknameTaken = errors.New("room: 昵称已被占用，换一个再试")
	// ErrForbidden 表示令牌或房主权限不匹配。
	ErrForbidden = errors.New("room: 没有权限执行该操作")
	// ErrAlreadyJoined 表示同一已验证账号已经占用了一个成员席位。
	ErrAlreadyJoined = errors.New("room: 你已经在这个房间中")
	// ErrInvalidPIN 表示房间访问密码不是 4 位数字。
	ErrInvalidPIN = errors.New("room: 访问密码需为 4 位数字")
	// ErrWrongPIN 表示房间访问密码错误。
	ErrWrongPIN = errors.New("room: 房间号或密码不正确")
	// ErrInvalidLifetime 表示房间有效期不在服务端允许的范围内。
	ErrInvalidLifetime = errors.New("room: 房间有效期不合法")
	// ErrPermanentLimit 表示同一账号的永久房间数量已达上限。
	ErrPermanentLimit = errors.New("room: 永久房间数量已达上限")
)

// Snapshot 是成员上传的课表快照，结构由客户端定义，服务端只做浅校验。
type Snapshot struct {
	Owner   string           `json:"n"`
	Created int64            `json:"a"`
	Courses []SnapshotCourse `json:"c"`
}

// SnapshotCourse 是快照里的一门课。
type SnapshotCourse struct {
	Title string `json:"t"`
	Day   int    `json:"d"`
	Start int    `json:"s"`
	Count int    `json:"c"`
	Weeks []int  `json:"w"`
}

// Member 是房间成员。TokenHash 不下发给任何接口。
type Member struct {
	ID          string   `json:"id"`
	Nickname    string   `json:"nickname"`
	JoinedAt    int64    `json:"joinedAt"`
	UpdatedAt   int64    `json:"updatedAt"`
	TokenHash   string   `json:"tokenHash"`
	Snapshot    Snapshot `json:"snapshot"`
	SnapshotKey string   `json:"snapshotKey,omitempty"`
	UserID      string   `json:"-"`
	StudentID   string   `json:"-"`
}

// Room 是一个房间。
type Room struct {
	Code         string   `json:"code"`
	CreatedAt    int64    `json:"createdAt"`
	ExpiresAt    int64    `json:"expiresAt"`
	OwnerID      string   `json:"ownerId"`
	PasswordHash string   `json:"-"`
	Members      []Member `json:"members"`
}

// PublicMember 是下发给客户端的成员视图，不含令牌。
type PublicMember struct {
	ID          string   `json:"id"`
	Nickname    string   `json:"nickname"`
	JoinedAt    int64    `json:"joinedAt"`
	UpdatedAt   int64    `json:"updatedAt"`
	Owner       bool     `json:"owner"`
	Snapshot    Snapshot `json:"snapshot"`
	SnapshotKey string   `json:"-"`
	SnapshotURL string   `json:"snapshotUrl,omitempty"`
}

// PublicRoom 是下发给客户端的房间视图。
type PublicRoom struct {
	Code        string         `json:"code"`
	CreatedAt   int64          `json:"createdAt"`
	ExpiresAt   int64          `json:"expiresAt"`
	OwnerID     string         `json:"ownerId"`
	HasPassword bool           `json:"hasPassword"`
	Members     []PublicMember `json:"members"`
}

// View 返回脱敏后的房间。
func (r *Room) View() PublicRoom {
	view := PublicRoom{
		Code: r.Code, CreatedAt: r.CreatedAt, ExpiresAt: r.ExpiresAt, OwnerID: r.OwnerID,
		HasPassword: r.PasswordHash != "",
		Members:     make([]PublicMember, 0, len(r.Members)),
	}
	for _, member := range r.Members {
		view.Members = append(view.Members, PublicMember{
			ID: member.ID, Nickname: member.Nickname, JoinedAt: member.JoinedAt,
			UpdatedAt: member.UpdatedAt, Owner: member.ID == r.OwnerID,
			Snapshot: member.Snapshot, SnapshotKey: member.SnapshotKey,
		})
	}
	return view
}

// Store 保存房间元数据（SQLite）并访问快照对象后端。
type Store struct {
	db      *sql.DB
	mu      sync.RWMutex
	backend contentstore.Backend
}

// NewStore 打开房间存储并迁移旧版 JSON 房间文件。
func NewStore(db *sql.DB, backend contentstore.Backend) (*Store, error) {
	if db == nil || backend == nil {
		return nil, errors.New("room: 缺少数据库或存储后端")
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

// BackendName 返回当前存储驱动名。
func (s *Store) BackendName() string { return s.currentBackend().Name() }

func snapshotObjectKey(uploadID string) string {
	return snapshotPrefix + uploadID + ".json"
}

// snapshotUploadKey 是客户端预签名 POST 的临时对象键。校验通过后服务端
// 会把内容复制到 snapshotObjectKey，避免预签名地址再次改写已校验快照。
func snapshotUploadKey(uploadID string) string {
	return snapshotPrefix + "uploads/" + uploadID + ".json"
}

// SnapshotUploadURL 为一份待上传的课表快照签发带大小与类型约束的预签名 POST 凭证。
func (s *Store) SnapshotUploadURL(ctx context.Context, uploadID string, expires time.Duration) (string, map[string]string, error) {
	return s.currentBackend().PresignedPost(ctx, snapshotUploadKey(uploadID),
		"application/json", MaxSnapshotBytes, expires)
}

// SnapshotGetURL 为一份已保存的快照签发预签名 GET 地址。
func (s *Store) SnapshotGetURL(ctx context.Context, key string, expires time.Duration) (string, error) {
	return s.currentBackend().PresignGet(ctx, key, expires)
}

// ReadSnapshot 按对象键读取快照内容，供没有直传能力的后端回退。
func (s *Store) ReadSnapshot(ctx context.Context, key string) ([]byte, error) {
	return s.currentBackend().Get(ctx, key)
}

func (s *Store) deleteSnapshot(ctx context.Context, key string) {
	if key == "" {
		return
	}
	err := s.currentBackend().Delete(ctx, key)
	if err != nil && !errors.Is(err, contentstore.ErrNotFound) {
		// 快照清理失败不阻断过期清理或退出；对象保留，后续人工/生命周期回收。
		_ = err
	}
}

// SwitchBackend 把数据库引用的全部快照对象复制到新后端，再切换读写目标。
func (s *Store) SwitchBackend(ctx context.Context, next contentstore.Backend) error {
	if next == nil {
		return errors.New("room: 缺少新的存储后端")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	rows, err := s.db.QueryContext(ctx,
		`SELECT DISTINCT snapshot_key FROM room_members WHERE snapshot_key <> ''`)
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
		data, err := s.backend.Get(ctx, key)
		if err != nil {
			if errors.Is(err, contentstore.ErrNotFound) {
				continue
			}
			return err
		}
		if err := next.Put(ctx, key, data, "application/json; charset=utf-8"); err != nil {
			return err
		}
	}
	s.backend = next
	return nil
}

// migrateLegacy 把旧版房间 JSON 文件迁移为 rooms/room_members 行。
func (s *Store) migrateLegacy(ctx context.Context) error {
	migrated, err := database.HasMeta(s.db, "migrated_room_json_v1")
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
		if strings.HasPrefix(key, snapshotPrefix) || !strings.HasSuffix(key, ".json") {
			continue
		}
		raw, err := backend.Get(ctx, key)
		if err != nil {
			continue
		}
		var value Room
		if err := json.Unmarshal(raw, &value); err != nil || value.Code == "" {
			continue
		}
		tx, err := s.db.BeginTx(ctx, nil)
		if err != nil {
			return err
		}
		var one int
		err = tx.QueryRowContext(ctx, `SELECT 1 FROM rooms WHERE code = ?`, value.Code).Scan(&one)
		if err == nil {
			_ = tx.Rollback()
			_ = backend.Delete(ctx, key)
			continue
		}
		if !errors.Is(err, sql.ErrNoRows) {
			_ = tx.Rollback()
			return err
		}
		if _, err := tx.ExecContext(ctx,
			`INSERT INTO rooms (code, created_at, expires_at, owner_id) VALUES (?, ?, ?, ?)`,
			value.Code, value.CreatedAt, value.ExpiresAt, value.OwnerID); err != nil {
			_ = tx.Rollback()
			return err
		}
		for _, member := range value.Members {
			snapshotKey := member.SnapshotKey
			if snapshotKey == "" && len(member.Snapshot.Courses) > 0 {
				body, err := json.Marshal(member.Snapshot)
				if err != nil {
					_ = tx.Rollback()
					return err
				}
				id, err := randomHex(16)
				if err != nil {
					_ = tx.Rollback()
					return err
				}
				snapshotKey = snapshotObjectKey(id)
				if err := backend.Put(ctx, snapshotKey, body, "application/json; charset=utf-8"); err != nil {
					_ = tx.Rollback()
					return err
				}
			}
			if _, err := tx.ExecContext(ctx, `
				INSERT INTO room_members (room_code, id, nickname, joined_at, updated_at,
					token_hash, snapshot_key) VALUES (?, ?, ?, ?, ?, ?, ?)`,
				value.Code, member.ID, member.Nickname, member.JoinedAt, member.UpdatedAt,
				member.TokenHash, snapshotKey); err != nil {
				_ = tx.Rollback()
				return err
			}
		}
		if err := tx.Commit(); err != nil {
			return err
		}
		_ = backend.Delete(ctx, key)
	}
	return database.SetMeta(s.db, "migrated_room_json_v1", "1")
}

func randomHex(size int) (string, error) {
	buffer := make([]byte, size)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	return hex.EncodeToString(buffer), nil
}

func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

func tokenMatches(hash, token string) bool {
	return subtle.ConstantTimeCompare([]byte(hash), []byte(hashToken(token))) == 1
}

// Service 提供房间的创建、加入、更新与退出。
type Service struct {
	store *Store
	ttl   func() time.Duration
}

// NewService 使用共享 SQLite 连接与快照对象后端构造房间服务。
func NewService(db *sql.DB, ttl func() time.Duration, backend contentstore.Backend) (*Service, error) {
	store, err := NewStore(db, backend)
	if err != nil {
		return nil, err
	}
	return &Service{store: store, ttl: ttl}, nil
}

// BackendName 返回当前房间内容存储驱动名。
func (s *Service) BackendName() string { return s.store.BackendName() }

// SwitchBackend 把现有快照复制到新后端后切换。
func (s *Service) SwitchBackend(ctx context.Context, next contentstore.Backend) error {
	return s.store.SwitchBackend(ctx, next)
}

// Created 是创建或加入房间的结果。
type Created struct {
	Code      string     `json:"code"`
	MemberID  string     `json:"memberId"`
	Token     string     `json:"token"`
	ExpiresAt int64      `json:"expiresAt"`
	Room      PublicRoom `json:"room"`
}

// UploadSnapshotURL 预分配快照上传标识并签发预签名 POST 凭证。
func (s *Service) UploadSnapshotURL(ctx context.Context, expires time.Duration) (string, string, map[string]string, error) {
	uploadID, err := randomHex(16)
	if err != nil {
		return "", "", nil, err
	}
	url, fields, err := s.store.SnapshotUploadURL(ctx, uploadID, expires)
	if err != nil {
		return "", "", nil, err
	}
	return uploadID, url, fields, nil
}

// SnapshotGetURL 返回快照对象的预签名下载地址。
func (s *Service) SnapshotGetURL(ctx context.Context, key string, expires time.Duration) (string, error) {
	return s.store.SnapshotGetURL(ctx, key, expires)
}

// ReadSnapshot 按对象键读取快照，供没有直传能力的后端回退。
func (s *Service) ReadSnapshot(ctx context.Context, key string) ([]byte, error) {
	return s.store.ReadSnapshot(ctx, key)
}

func (s *Service) loadUploadedSnapshot(ctx context.Context, uploadID string) (Snapshot, string, error) {
	uploadID = strings.ToLower(strings.TrimSpace(uploadID))
	if len(uploadID) != 32 || !isHexID(uploadID) {
		return Snapshot{}, "", errors.New("room: 上传标识不合法")
	}
	uploadKey := snapshotUploadKey(uploadID)
	raw, err := s.store.currentBackend().Get(ctx, uploadKey)
	if err != nil {
		return Snapshot{}, "", errors.New("room: 上传的课表不存在或已过期")
	}
	if len(raw) > MaxSnapshotBytes {
		s.store.deleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照过大")
	}
	var snapshot Snapshot
	if err := json.Unmarshal(raw, &snapshot); err != nil {
		s.store.deleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照格式不正确")
	}
	if err := validateSnapshot(snapshot); err != nil {
		s.store.deleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", err
	}
	normalized, err := json.Marshal(snapshot)
	if err != nil {
		s.store.deleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照格式不正确")
	}
	finalKey := snapshotObjectKey(uploadID)
	if err := s.store.currentBackend().Put(ctx, finalKey, normalized,
		"application/json; charset=utf-8"); err != nil {
		return Snapshot{}, "", errors.New("room: 保存课表快照失败")
	}
	s.store.deleteSnapshot(ctx, uploadKey)
	return snapshot, finalKey, nil
}

func (s *Service) saveInlineSnapshot(snapshot Snapshot) (string, error) {
	body, err := json.Marshal(snapshot)
	if err != nil {
		return "", err
	}
	id, err := randomHex(16)
	if err != nil {
		return "", err
	}
	key := snapshotObjectKey(id)
	if err := s.store.currentBackend().Put(context.Background(), key, body,
		"application/json; charset=utf-8"); err != nil {
		return "", err
	}
	return key, nil
}

func isHexID(text string) bool {
	for i := 0; i < len(text); i++ {
		c := text[i]
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

func isUniqueViolation(err error) bool {
	return err != nil && strings.Contains(strings.ToUpper(err.Error()), "UNIQUE CONSTRAINT")
}

// isExpired 判断房间是否已过期；expires_at = 0 表示永久有效。
func isExpired(expiresAt, now int64) bool {
	return expiresAt > 0 && expiresAt <= now
}

// ValidateLifetimeMinutes 校验客户端指定的房间有效期。
// 0 表示永久有效，正数范围为 15 分钟到 30 天。
func ValidateLifetimeMinutes(minutes int) error {
	if minutes == LifetimePermanent {
		return nil
	}
	if minutes < MinLifetimeMinutes || minutes > MaxLifetimeMinutes {
		return ErrInvalidLifetime
	}
	return nil
}

func randomRoomCode() (string, error) {
	buffer := make([]byte, 4)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	number := (uint32(buffer[0])<<24 | uint32(buffer[1])<<16 |
		uint32(buffer[2])<<8 | uint32(buffer[3])) % 100000000
	return fmt.Sprintf("%08d", number), nil
}

// ValidPIN 判断访问密码是否为 4 位数字。
func ValidPIN(pin string) bool {
	if len(pin) != 4 {
		return false
	}
	for index := 0; index < len(pin); index++ {
		if pin[index] < '0' || pin[index] > '9' {
			return false
		}
	}
	return true
}

func hashPIN(pin string) (string, error) {
	hashed, err := bcrypt.GenerateFromPassword([]byte(pin), bcrypt.DefaultCost)
	if err != nil {
		return "", err
	}
	return string(hashed), nil
}

func (s *Service) loadPublicRoom(ctx context.Context, code string) (*PublicRoom, error) {
	var createdAt, expiresAt int64
	var ownerID, passwordHash string
	err := s.store.db.QueryRowContext(ctx,
		`SELECT created_at, expires_at, owner_id, password_hash FROM rooms WHERE code = ?`, code).
		Scan(&createdAt, &expiresAt, &ownerID, &passwordHash)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	rows, err := s.store.db.QueryContext(ctx, `
		SELECT id, nickname, joined_at, updated_at, token_hash, snapshot_key, user_id, student_id
		FROM room_members WHERE room_code = ? ORDER BY joined_at ASC, rowid ASC`, code)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	value := &Room{Code: code, CreatedAt: createdAt, ExpiresAt: expiresAt, OwnerID: ownerID, PasswordHash: passwordHash}
	for rows.Next() {
		var member Member
		if err := rows.Scan(&member.ID, &member.Nickname, &member.JoinedAt,
			&member.UpdatedAt, &member.TokenHash, &member.SnapshotKey,
			&member.UserID, &member.StudentID); err != nil {
			return nil, err
		}
		value.Members = append(value.Members, member)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	view := value.View()
	return &view, nil
}

// Create 新建不设 PIN 的房间，保留给内部测试与旧调用。
func (s *Service) Create(nickname string, snapshot Snapshot) (*Created, error) {
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if err := validateSnapshot(snapshot); err != nil {
		return nil, err
	}
	snapshotKey, err := s.saveInlineSnapshot(snapshot)
	if err != nil {
		return nil, err
	}
	created, err := s.create(context.Background(), nickname, snapshotKey, "", "", "", LifetimeDefault)
	if err != nil {
		s.store.deleteSnapshot(context.Background(), snapshotKey)
		return nil, err
	}
	return created, nil
}

// CreateAs 新建带 4 位访问密码的房间，并记录已验证的创建者身份。
func (s *Service) CreateAs(nickname string, snapshot Snapshot, userID, studentID, pin string) (*Created, error) {
	return s.CreateAsWithLifetime(nickname, snapshot, userID, studentID, pin, LifetimeDefault)
}

// CreateAsWithLifetime 创建带访问密码的房间，并按 lifetimeMinutes 设置有效期：
// LifetimeDefault 使用服务端默认值，0 表示永久有效，正数为分钟数。
func (s *Service) CreateAsWithLifetime(nickname string, snapshot Snapshot, userID, studentID, pin string, lifetimeMinutes int) (*Created, error) {
	if !ValidPIN(pin) {
		return nil, ErrInvalidPIN
	}
	if lifetimeMinutes != LifetimeDefault {
		if err := ValidateLifetimeMinutes(lifetimeMinutes); err != nil {
			return nil, err
		}
	}
	passwordHash, err := hashPIN(pin)
	if err != nil {
		return nil, err
	}
	nickname, err = normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if err := validateSnapshot(snapshot); err != nil {
		return nil, err
	}
	snapshotKey, err := s.saveInlineSnapshot(snapshot)
	if err != nil {
		return nil, err
	}
	created, err := s.create(context.Background(), nickname, snapshotKey, userID, studentID, passwordHash, lifetimeMinutes)
	if err != nil {
		s.store.deleteSnapshot(context.Background(), snapshotKey)
		return nil, err
	}
	return created, nil
}

// CreateFromUpload 使用客户端直接上传到对象存储的快照创建不设 PIN 的房间。
func (s *Service) CreateFromUpload(ctx context.Context, nickname, uploadID string) (*Created, error) {
	_, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.create(ctx, nickname, key, "", "", "", LifetimeDefault)
	if err != nil {
		s.store.deleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

// CreateFromUploadAs 与 CreateFromUpload 相同，同时保存 PIN 哈希和已验证的创建者身份。
func (s *Service) CreateFromUploadAs(ctx context.Context, nickname, uploadID, userID, studentID, pin string) (*Created, error) {
	return s.CreateFromUploadAsWithLifetime(ctx, nickname, uploadID, userID, studentID, pin, LifetimeDefault)
}

// CreateFromUploadAsWithLifetime 使用直传快照创建带 PIN 的房间，并指定有效期。
func (s *Service) CreateFromUploadAsWithLifetime(ctx context.Context, nickname, uploadID, userID, studentID, pin string, lifetimeMinutes int) (*Created, error) {
	if !ValidPIN(pin) {
		return nil, ErrInvalidPIN
	}
	if lifetimeMinutes != LifetimeDefault {
		if err := ValidateLifetimeMinutes(lifetimeMinutes); err != nil {
			return nil, err
		}
	}
	passwordHash, err := hashPIN(pin)
	if err != nil {
		return nil, err
	}
	_, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.create(ctx, nickname, key, userID, studentID, passwordHash, lifetimeMinutes)
	if err != nil {
		s.store.deleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

func (s *Service) create(ctx context.Context, nickname, snapshotKey, userID, studentID, passwordHash string, lifetimeMinutes int) (*Created, error) {
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	token, err := randomHex(24)
	if err != nil {
		return nil, err
	}
	memberID, err := randomHex(8)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	expiresAt := int64(0)
	switch {
	case lifetimeMinutes == LifetimeDefault:
		expiresAt = now.Add(s.ttl()).Unix()
	case lifetimeMinutes > 0:
		expiresAt = now.Add(time.Duration(lifetimeMinutes) * time.Minute).Unix()
	}
	for attempt := 0; attempt < 40; attempt++ {
		code, err := randomRoomCode()
		if err != nil {
			return nil, err
		}
		tx, err := s.store.db.BeginTx(ctx, nil)
		if err != nil {
			return nil, err
		}
		// 永久房间不自动清理，只对已验证账号按账号限制数量；匿名模式由接口限流兜底。
		if expiresAt == 0 && userID != "" {
			var permanent int
			if err := tx.QueryRowContext(ctx,
				`SELECT COUNT(*) FROM rooms WHERE owner_user_id = ? AND expires_at = 0`,
				userID).Scan(&permanent); err != nil {
				_ = tx.Rollback()
				return nil, err
			}
			if permanent >= MaxPermanentPerUser {
				_ = tx.Rollback()
				return nil, ErrPermanentLimit
			}
		}
		_, err = tx.ExecContext(ctx,
			`INSERT INTO rooms (code, created_at, expires_at, owner_id, owner_user_id, owner_student_id, password_hash)
			VALUES (?, ?, ?, ?, ?, ?, ?)`,
			code, now.Unix(), expiresAt, memberID, userID, studentID, passwordHash)
		if isUniqueViolation(err) {
			_ = tx.Rollback()
			continue
		}
		if err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		if _, err := tx.ExecContext(ctx, `
			INSERT INTO room_members (room_code, id, nickname, joined_at, updated_at,
				token_hash, snapshot_key, user_id, student_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
			code, memberID, nickname, now.Unix(), now.Unix(), hashToken(token), snapshotKey,
			userID, studentID); err != nil {
			_ = tx.Rollback()
			return nil, err
		}
		if err := tx.Commit(); err != nil {
			return nil, err
		}
		view, err := s.loadPublicRoom(ctx, code)
		if err != nil {
			return nil, err
		}
		return &Created{Code: code, MemberID: memberID, Token: token, ExpiresAt: expiresAt, Room: *view}, nil
	}
	return nil, errors.New("room: 房间号生成失败，请稍后重试")
}

// Join 加入不设 PIN 的旧房间，保留给内部测试与兼容调用。
func (s *Service) Join(code, nickname string, snapshot Snapshot) (*Created, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if err := validateSnapshot(snapshot); err != nil {
		return nil, err
	}
	snapshotKey, err := s.saveInlineSnapshot(snapshot)
	if err != nil {
		return nil, err
	}
	created, err := s.join(context.Background(), code, nickname, snapshotKey, "", "", "")
	if err != nil {
		s.store.deleteSnapshot(context.Background(), snapshotKey)
		return nil, err
	}
	return created, nil
}

// JoinAs 加入带 4 位访问密码的房间，并记录已验证的成员身份。
func (s *Service) JoinAs(code, nickname string, snapshot Snapshot, userID, studentID, pin string) (*Created, error) {
	if !ValidPIN(pin) {
		return nil, ErrInvalidPIN
	}
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if err := validateSnapshot(snapshot); err != nil {
		return nil, err
	}
	snapshotKey, err := s.saveInlineSnapshot(snapshot)
	if err != nil {
		return nil, err
	}
	created, err := s.join(context.Background(), code, nickname, snapshotKey, userID, studentID, pin)
	if err != nil {
		s.store.deleteSnapshot(context.Background(), snapshotKey)
		return nil, err
	}
	return created, nil
}

// JoinFromUpload 使用客户端直接上传到对象存储的快照加入不设 PIN 的旧房间。
func (s *Service) JoinFromUpload(ctx context.Context, code, nickname, uploadID string) (*Created, error) {
	_, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.join(ctx, code, nickname, key, "", "", "")
	if err != nil {
		s.store.deleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

// JoinFromUploadAs 与 JoinFromUpload 相同，同时校验 PIN 并记录已验证的成员身份。
func (s *Service) JoinFromUploadAs(ctx context.Context, code, nickname, uploadID, userID, studentID, pin string) (*Created, error) {
	if !ValidPIN(pin) {
		return nil, ErrInvalidPIN
	}
	_, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.join(ctx, code, nickname, key, userID, studentID, pin)
	if err != nil {
		s.store.deleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

func (s *Service) join(ctx context.Context, code, nickname, snapshotKey, userID, studentID, pin string) (*Created, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	token, err := randomHex(24)
	if err != nil {
		return nil, err
	}
	memberID, err := randomHex(8)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	var expiresAt int64
	var passwordHash string
	err = tx.QueryRowContext(ctx,
		`SELECT expires_at, password_hash FROM rooms WHERE code = ?`, code).
		Scan(&expiresAt, &passwordHash)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil, ErrNotFound
	}
	if err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if isExpired(expiresAt, now.Unix()) {
		_ = tx.Rollback()
		_ = s.removeRoom(ctx, code)
		return nil, ErrNotFound
	}
	if passwordHash != "" && bcrypt.CompareHashAndPassword([]byte(passwordHash), []byte(pin)) != nil {
		_ = tx.Rollback()
		return nil, ErrWrongPIN
	}
	var count int
	if err := tx.QueryRowContext(ctx,
		`SELECT COUNT(*) FROM room_members WHERE room_code = ?`, code).Scan(&count); err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if count >= MaxMembers {
		_ = tx.Rollback()
		return nil, ErrFull
	}
	var one int
	err = tx.QueryRowContext(ctx,
		`SELECT 1 FROM room_members WHERE room_code = ? AND nickname = ?`, code, nickname).Scan(&one)
	if err == nil {
		_ = tx.Rollback()
		return nil, ErrNicknameTaken
	}
	if !errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil, err
	}
	if userID != "" {
		err = tx.QueryRowContext(ctx,
			`SELECT 1 FROM room_members WHERE room_code = ? AND user_id = ?`, code, userID).Scan(&one)
		if err == nil {
			_ = tx.Rollback()
			return nil, ErrAlreadyJoined
		}
		if !errors.Is(err, sql.ErrNoRows) {
			_ = tx.Rollback()
			return nil, err
		}
	}
	_, err = tx.ExecContext(ctx, `
		INSERT INTO room_members (room_code, id, nickname, joined_at, updated_at,
			token_hash, snapshot_key, user_id, student_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		code, memberID, nickname, now.Unix(), now.Unix(), hashToken(token), snapshotKey,
		userID, studentID)
	if isUniqueViolation(err) {
		_ = tx.Rollback()
		if strings.Contains(strings.ToLower(err.Error()), "user_id") {
			return nil, ErrAlreadyJoined
		}
		return nil, ErrNicknameTaken
	}
	if err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	view, err := s.loadPublicRoom(ctx, code)
	if err != nil {
		return nil, err
	}
	return &Created{Code: code, MemberID: memberID, Token: token, ExpiresAt: expiresAt, Room: *view}, nil
}

// Get 读取房间。过期房间按不存在处理。
func (s *Service) Get(code string) (*PublicRoom, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	var expiresAt int64
	err := s.store.db.QueryRow(`SELECT expires_at FROM rooms WHERE code = ?`, code).Scan(&expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if isExpired(expiresAt, time.Now().Unix()) {
		_ = s.removeRoom(context.Background(), code)
		return nil, ErrNotFound
	}
	return s.loadPublicRoom(context.Background(), code)
}

// GetForMember 读取房间并要求成员令牌；用于房间 API，防止只凭房间号枚举。
func (s *Service) GetForMember(code, memberID, token string) (*PublicRoom, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	var expiresAt int64
	err := s.store.db.QueryRow(`SELECT expires_at FROM rooms WHERE code = ?`, code).Scan(&expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if isExpired(expiresAt, time.Now().Unix()) {
		_ = s.removeRoom(context.Background(), code)
		return nil, ErrNotFound
	}
	memberID = strings.TrimSpace(memberID)
	token = strings.TrimSpace(token)
	if memberID == "" || token == "" {
		return nil, ErrForbidden
	}
	var tokenHash string
	err = s.store.db.QueryRow(`
		SELECT token_hash FROM room_members WHERE room_code = ? AND id = ?`,
		code, memberID).Scan(&tokenHash)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrForbidden
	}
	if err != nil {
		return nil, err
	}
	if !tokenMatches(tokenHash, token) {
		return nil, ErrForbidden
	}
	return s.loadPublicRoom(context.Background(), code)
}

// Update 更新自己的昵称或课表快照。
func (s *Service) Update(code, memberID, token string, nickname *string, snapshot *Snapshot) (*PublicRoom, error) {
	newKey := ""
	if snapshot != nil {
		if err := validateSnapshot(*snapshot); err != nil {
			return nil, err
		}
		key, err := s.saveInlineSnapshot(*snapshot)
		if err != nil {
			return nil, err
		}
		newKey = key
	}
	view, err := s.update(context.Background(), code, memberID, token, nickname, newKey)
	if err != nil && newKey != "" {
		s.store.deleteSnapshot(context.Background(), newKey)
		return nil, err
	}
	return view, nil
}

// UpdateFromUpload 使用客户端直接上传到对象存储的快照更新成员信息。
func (s *Service) UpdateFromUpload(ctx context.Context, code, memberID, token, uploadID string) (*PublicRoom, error) {
	_, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	view, err := s.update(ctx, code, memberID, token, nil, key)
	if err != nil {
		s.store.deleteSnapshot(ctx, key)
		return nil, err
	}
	return view, nil
}

func (s *Service) update(ctx context.Context, code, memberID, token string, nickname *string, newKey string) (*PublicRoom, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	var cleanedNickname string
	if nickname != nil {
		cleaned, err := normalizeNickname(*nickname)
		if err != nil {
			return nil, err
		}
		cleanedNickname = cleaned
	}
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	var expiresAt int64
	err = tx.QueryRowContext(ctx, `SELECT expires_at FROM rooms WHERE code = ?`, code).Scan(&expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil, ErrNotFound
	}
	if err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if isExpired(expiresAt, time.Now().Unix()) {
		_ = tx.Rollback()
		_ = s.removeRoom(ctx, code)
		return nil, ErrNotFound
	}
	var tokenHash, oldKey string
	err = tx.QueryRowContext(ctx, `
		SELECT token_hash, snapshot_key FROM room_members WHERE room_code = ? AND id = ?`,
		code, memberID).Scan(&tokenHash, &oldKey)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil, ErrForbidden
	}
	if err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if !tokenMatches(tokenHash, token) {
		_ = tx.Rollback()
		return nil, ErrForbidden
	}
	if nickname != nil {
		var one int
		err = tx.QueryRowContext(ctx, `
			SELECT 1 FROM room_members WHERE room_code = ? AND nickname = ? AND id <> ?`,
			code, cleanedNickname, memberID).Scan(&one)
		if err == nil {
			_ = tx.Rollback()
			return nil, ErrNicknameTaken
		}
		if !errors.Is(err, sql.ErrNoRows) {
			_ = tx.Rollback()
			return nil, err
		}
	}
	now := time.Now().Unix()
	var result sql.Result
	switch {
	case nickname != nil && newKey != "":
		result, err = tx.ExecContext(ctx, `
			UPDATE room_members SET nickname = ?, snapshot_key = ?, updated_at = ?
			WHERE room_code = ? AND id = ?`, cleanedNickname, newKey, now, code, memberID)
	case nickname != nil:
		result, err = tx.ExecContext(ctx, `
			UPDATE room_members SET nickname = ?, updated_at = ?
			WHERE room_code = ? AND id = ?`, cleanedNickname, now, code, memberID)
	case newKey != "":
		result, err = tx.ExecContext(ctx, `
			UPDATE room_members SET snapshot_key = ?, updated_at = ?
			WHERE room_code = ? AND id = ?`, newKey, now, code, memberID)
	default:
		result, err = tx.ExecContext(ctx, `
			UPDATE room_members SET updated_at = ? WHERE room_code = ? AND id = ?`,
			now, code, memberID)
	}
	if isUniqueViolation(err) {
		_ = tx.Rollback()
		return nil, ErrNicknameTaken
	}
	if err != nil {
		_ = tx.Rollback()
		return nil, err
	}
	if affected, _ := result.RowsAffected(); affected == 0 {
		_ = tx.Rollback()
		return nil, ErrForbidden
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	if oldKey != "" && oldKey != newKey {
		s.store.deleteSnapshot(ctx, oldKey)
	}
	return s.loadPublicRoom(ctx, code)
}

// Leave 成员退出；房主退出时把房主转给最早加入的成员，最后一人退出则删除房间。
func (s *Service) Leave(code, memberID, token string) error {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return ErrNotFound
	}
	ctx := context.Background()
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	var expiresAt int64
	var ownerID string
	err = tx.QueryRowContext(ctx,
		`SELECT expires_at, owner_id FROM rooms WHERE code = ?`, code).Scan(&expiresAt, &ownerID)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return ErrNotFound
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if isExpired(expiresAt, time.Now().Unix()) {
		_ = tx.Rollback()
		_ = s.removeRoom(ctx, code)
		return ErrNotFound
	}
	var tokenHash, snapshotKey string
	err = tx.QueryRowContext(ctx, `
		SELECT token_hash, snapshot_key FROM room_members WHERE room_code = ? AND id = ?`,
		code, memberID).Scan(&tokenHash, &snapshotKey)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if !tokenMatches(tokenHash, token) {
		_ = tx.Rollback()
		return ErrForbidden
	}
	if _, err := tx.ExecContext(ctx,
		`DELETE FROM room_members WHERE room_code = ? AND id = ?`, code, memberID); err != nil {
		_ = tx.Rollback()
		return err
	}
	var remaining int
	if err := tx.QueryRowContext(ctx,
		`SELECT COUNT(*) FROM room_members WHERE room_code = ?`, code).Scan(&remaining); err != nil {
		_ = tx.Rollback()
		return err
	}
	if remaining == 0 {
		if _, err := tx.ExecContext(ctx, `DELETE FROM rooms WHERE code = ?`, code); err != nil {
			_ = tx.Rollback()
			return err
		}
		if err := tx.Commit(); err != nil {
			return err
		}
		s.store.deleteSnapshot(ctx, snapshotKey)
		return nil
	}
	if ownerID == memberID {
		var nextOwner, nextUserID, nextStudentID string
		if err := tx.QueryRowContext(ctx, `
			SELECT id, user_id, student_id FROM room_members WHERE room_code = ?
			ORDER BY joined_at ASC, rowid ASC LIMIT 1`, code).
			Scan(&nextOwner, &nextUserID, &nextStudentID); err != nil {
			_ = tx.Rollback()
			return err
		}
		if _, err := tx.ExecContext(ctx,
			`UPDATE rooms SET owner_id = ?, owner_user_id = ?, owner_student_id = ? WHERE code = ?`,
			nextOwner, nextUserID, nextStudentID, code); err != nil {
			_ = tx.Rollback()
			return err
		}
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	s.store.deleteSnapshot(ctx, snapshotKey)
	return nil
}

// Kick 房主移除成员。
func (s *Service) Kick(code, ownerID, token, targetID string) error {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return ErrNotFound
	}
	if ownerID == targetID {
		return errors.New("room: 请使用退出移除自己")
	}
	ctx := context.Background()
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	var expiresAt int64
	err = tx.QueryRowContext(ctx, `SELECT expires_at FROM rooms WHERE code = ?`, code).Scan(&expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return ErrNotFound
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if isExpired(expiresAt, time.Now().Unix()) {
		_ = tx.Rollback()
		_ = s.removeRoom(ctx, code)
		return ErrNotFound
	}
	var currentOwner string
	if err := tx.QueryRowContext(ctx,
		`SELECT owner_id FROM rooms WHERE code = ?`, code).Scan(&currentOwner); err != nil {
		_ = tx.Rollback()
		return err
	}
	if currentOwner != ownerID {
		_ = tx.Rollback()
		return ErrForbidden
	}
	var ownerHash string
	if err := tx.QueryRowContext(ctx, `
		SELECT token_hash FROM room_members WHERE room_code = ? AND id = ?`,
		code, ownerID).Scan(&ownerHash); errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return ErrForbidden
	} else if err != nil {
		_ = tx.Rollback()
		return err
	}
	if !tokenMatches(ownerHash, token) {
		_ = tx.Rollback()
		return ErrForbidden
	}
	var targetKey string
	err = tx.QueryRowContext(ctx, `
		SELECT snapshot_key FROM room_members WHERE room_code = ? AND id = ?`,
		code, targetID).Scan(&targetKey)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return ErrNotFound
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if _, err := tx.ExecContext(ctx,
		`DELETE FROM room_members WHERE room_code = ? AND id = ?`, code, targetID); err != nil {
		_ = tx.Rollback()
		return err
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	s.store.deleteSnapshot(ctx, targetKey)
	return nil
}

// removeRoom 删除房间（成员级联删除）并清理快照对象。
func (s *Service) removeRoom(ctx context.Context, code string) error {
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	rows, err := tx.QueryContext(ctx,
		`SELECT snapshot_key FROM room_members WHERE room_code = ?`, code)
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	keys := make([]string, 0)
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			_ = rows.Close()
			_ = tx.Rollback()
			return err
		}
		if key != "" {
			keys = append(keys, key)
		}
	}
	if err := rows.Err(); err != nil {
		_ = rows.Close()
		_ = tx.Rollback()
		return err
	}
	_ = rows.Close()
	if _, err := tx.ExecContext(ctx, `DELETE FROM rooms WHERE code = ?`, code); err != nil {
		_ = tx.Rollback()
		return err
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	for _, key := range keys {
		s.store.deleteSnapshot(ctx, key)
	}
	return nil
}

// Dissolve 房主解散房间。
func (s *Service) Dissolve(code, memberID, token string) error {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil
	}
	ctx := context.Background()
	tx, err := s.store.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	var ownerID string
	err = tx.QueryRowContext(ctx, `SELECT owner_id FROM rooms WHERE code = ?`, code).Scan(&ownerID)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return nil
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if ownerID != memberID {
		_ = tx.Rollback()
		return ErrForbidden
	}
	var ownerHash string
	err = tx.QueryRowContext(ctx, `
		SELECT token_hash FROM room_members WHERE room_code = ? AND id = ?`,
		code, memberID).Scan(&ownerHash)
	if errors.Is(err, sql.ErrNoRows) {
		_ = tx.Rollback()
		return ErrForbidden
	}
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	if !tokenMatches(ownerHash, token) {
		_ = tx.Rollback()
		return ErrForbidden
	}
	rows, err := tx.QueryContext(ctx,
		`SELECT snapshot_key FROM room_members WHERE room_code = ?`, code)
	if err != nil {
		_ = tx.Rollback()
		return err
	}
	keys := make([]string, 0)
	for rows.Next() {
		var key string
		if rows.Scan(&key) == nil && key != "" {
			keys = append(keys, key)
		}
	}
	_ = rows.Close()
	if _, err := tx.ExecContext(ctx, `DELETE FROM rooms WHERE code = ?`, code); err != nil {
		_ = tx.Rollback()
		return err
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	for _, key := range keys {
		s.store.deleteSnapshot(ctx, key)
	}
	return nil
}

// DeleteIfExpired 删除已过期的房间，供读取路径调用。
func (s *Service) DeleteIfExpired(code string) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return
	}
	var expiresAt int64
	err := s.store.db.QueryRow(`SELECT expires_at FROM rooms WHERE code = ?`, code).Scan(&expiresAt)
	if err == nil && isExpired(expiresAt, time.Now().Unix()) {
		_ = s.removeRoom(context.Background(), code)
	}
}

// Purge 删除过期超过 grace 的房间。
func (s *Service) Purge(grace time.Duration) int {
	cutoff := time.Now().Add(-grace).Unix()
	rows, err := s.store.db.Query(`SELECT code FROM rooms WHERE expires_at > 0 AND expires_at < ?`, cutoff)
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
		_ = s.DissolveByAdmin(code)
	}
	return len(codes)
}

// DissolveByAdmin 无条件删除房间及其快照。
func (s *Service) DissolveByAdmin(code string) error {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil
	}
	return s.removeRoom(context.Background(), code)
}

// Summary 是管理后台的房间摘要。
type Summary struct {
	Code      string `json:"code"`
	CreatedAt int64  `json:"createdAt"`
	ExpiresAt int64  `json:"expiresAt"`
	Members   int    `json:"members"`
	Nicknames string `json:"nicknames"`
	Expired   bool   `json:"expired"`
}

func escapeRoomLike(text string) string {
	replacer := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)
	return replacer.Replace(text)
}

// List 返回房间摘要。
func (s *Service) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	where := "1=1"
	args := make([]any, 0, 3)
	if query != "" {
		pattern := "%" + escapeRoomLike(query) + "%"
		where = `(LOWER(r.code) LIKE ? ESCAPE '\' OR EXISTS (
			SELECT 1 FROM room_members m WHERE m.room_code = r.code
			AND LOWER(m.nickname) LIKE ? ESCAPE '\'))`
		args = append(args, pattern, pattern)
	}
	var total int
	if err := s.store.db.QueryRow(`SELECT COUNT(*) FROM rooms r WHERE `+where, args...).Scan(&total); err != nil {
		return []Summary{}, 0
	}
	if total == 0 || offset >= total {
		return []Summary{}, total
	}
	if limit <= 0 {
		limit = total
	}
	args = append(args, limit, offset)
	rows, err := s.store.db.Query(`
		SELECT r.code, r.created_at, r.expires_at,
			(SELECT COUNT(*) FROM room_members m WHERE m.room_code = r.code),
			COALESCE((SELECT GROUP_CONCAT(nickname, '、') FROM (
				SELECT nickname FROM room_members m2 WHERE m2.room_code = r.code
				ORDER BY m2.joined_at ASC, m2.rowid ASC)), '')
		FROM rooms r WHERE `+where+`
		ORDER BY r.created_at DESC, r.code ASC LIMIT ? OFFSET ?`, args...)
	if err != nil {
		return []Summary{}, total
	}
	defer rows.Close()
	now := time.Now().Unix()
	items := make([]Summary, 0, limit)
	for rows.Next() {
		var item Summary
		if err := rows.Scan(&item.Code, &item.CreatedAt, &item.ExpiresAt,
			&item.Members, &item.Nicknames); err != nil {
			return []Summary{}, total
		}
		item.Expired = isExpired(item.ExpiresAt, now)
		items = append(items, item)
	}
	return items, total
}

// Stats 返回房间概览。
type Stats struct {
	Rooms     int `json:"rooms"`
	Members   int `json:"members"`
	Active    int `json:"active"`
	Permanent int `json:"permanent"`
}

// Stats 统计房间数量。
func (s *Service) Stats() Stats {
	var out Stats
	err := s.store.db.QueryRow(`
		SELECT (SELECT COUNT(*) FROM rooms),
			(SELECT COUNT(*) FROM room_members),
			(SELECT COUNT(*) FROM rooms WHERE expires_at = 0 OR expires_at > ?),
			(SELECT COUNT(*) FROM rooms WHERE expires_at = 0)`, time.Now().Unix()).
		Scan(&out.Rooms, &out.Members, &out.Active, &out.Permanent)
	if err != nil {
		return Stats{}
	}
	return out
}

// isRoomCode 判断是否为 8 位数字房间号。
func isRoomCode(code string) bool {
	if len(code) != 8 {
		return false
	}
	for index := 0; index < len(code); index++ {
		if code[index] < '0' || code[index] > '9' {
			return false
		}
	}
	return true
}

func normalizeNickname(text string) (string, error) {
	trimmed := strings.TrimSpace(text)
	if trimmed == "" {
		return "同学", nil
	}
	runes := []rune(trimmed)
	if len(runes) > 20 {
		return "", errors.New("room: 昵称最多 20 个字")
	}
	return string(runes), nil
}

func validateSnapshot(snapshot Snapshot) error {
	if len(snapshot.Courses) == 0 {
		return errors.New("room: 课表为空")
	}
	if len(snapshot.Courses) > MaxCourses {
		return errors.New("room: 课程条目过多")
	}
	for _, course := range snapshot.Courses {
		if course.Day < 0 || course.Day > 6 {
			return errors.New("room: 星期超出范围")
		}
		if course.Start < 0 || course.Count < 1 || course.Start+course.Count > 40 {
			return errors.New("room: 节次范围不合法")
		}
	}
	body, err := json.Marshal(snapshot)
	if err != nil {
		return err
	}
	if len(body) > MaxSnapshotBytes {
		return errors.New("room: 课表快照过大")
	}
	return nil
}
