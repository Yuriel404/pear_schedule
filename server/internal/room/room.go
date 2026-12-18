// Package room 实现「一起找时间」的房间：多人用 6 位数字加入，各自上传课表快照，
// 任一成员拉取全量后在本地计算共同空闲。
package room

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"sync"
	"time"

	"njshare/internal/contentstore"
)

// 房间容量与有效期上限。
const (
	MaxMembers       = 12
	MaxSnapshotBytes = 256 << 10
	MaxCourses       = 500
	// snapshotPrefix 是成员课表快照对象在内容存储中的键前缀。
	snapshotPrefix = "snapshots/"
)

var (
	// ErrNotFound 表示房间不存在或已过期。
	ErrNotFound = errors.New("room: 房间不存在或已过期")
	// ErrFull 表示房间人数已满。
	ErrFull = errors.New("room: 房间人数已满")
	// ErrNicknameTaken 表示昵称重复。
	ErrNicknameTaken = errors.New("room: 昵称已被占用，换一个再试")
	// ErrForbidden 表示令牌不匹配。
	ErrForbidden = errors.New("room: 没有权限执行该操作")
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
}

// Room 是一个房间。
type Room struct {
	Code      string   `json:"code"`
	CreatedAt int64    `json:"createdAt"`
	ExpiresAt int64    `json:"expiresAt"`
	OwnerID   string   `json:"ownerId"`
	Members   []Member `json:"members"`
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
	Code      string         `json:"code"`
	CreatedAt int64          `json:"createdAt"`
	ExpiresAt int64          `json:"expiresAt"`
	OwnerID   string         `json:"ownerId"`
	Members   []PublicMember `json:"members"`
}

// View 返回脱敏后的房间。
func (r *Room) View() PublicRoom {
	view := PublicRoom{
		Code:      r.Code,
		CreatedAt: r.CreatedAt,
		ExpiresAt: r.ExpiresAt,
		OwnerID:   r.OwnerID,
		Members:   make([]PublicMember, 0, len(r.Members)),
	}
	for _, member := range r.Members {
		view.Members = append(view.Members, PublicMember{
			ID:          member.ID,
			Nickname:    member.Nickname,
			JoinedAt:    member.JoinedAt,
			UpdatedAt:   member.UpdatedAt,
			Owner:       member.ID == r.OwnerID,
			Snapshot:    member.Snapshot,
			SnapshotKey: member.SnapshotKey,
		})
	}
	sort.SliceStable(view.Members, func(i, j int) bool {
		return view.Members[i].JoinedAt < view.Members[j].JoinedAt
	})
	return view
}

// Store 保存房间，记录放在本地或兼容 S3 的对象存储后端。
type Store struct {
	backend contentstore.Backend
	mu      sync.RWMutex
	data    map[string]*Room
}

// NewStore 使用本地 data/rooms 目录打开房间存储。
func NewStore(dir string) (*Store, error) {
	backend, err := contentstore.NewLocal("rooms", dir)
	if err != nil {
		return nil, err
	}
	return NewStoreWithBackend(backend)
}

// NewStoreWithBackend 从指定后端加载全部房间并重建索引。
func NewStoreWithBackend(backend contentstore.Backend) (*Store, error) {
	if backend == nil {
		return nil, errors.New("room: 缺少存储后端")
	}
	store := &Store{backend: backend, data: make(map[string]*Room)}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	keys, err := backend.List(ctx, "")
	if err != nil {
		return nil, err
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
		if json.Unmarshal(raw, &value) == nil && value.Code != "" {
			store.data[value.Code] = &value
		}
	}
	return store, nil
}

// BackendName 返回当前存储驱动名。
func (s *Store) BackendName() string { return s.backend.Name() }

// SwitchBackend 把当前内存中的全部房间复制到新后端后切换。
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
	return s.backend.PresignedPost(ctx, snapshotUploadKey(uploadID),
		"application/json", MaxSnapshotBytes, expires)
}

// SnapshotGetURL 为一份已保存的快照签发预签名 GET 地址。
func (s *Store) SnapshotGetURL(ctx context.Context, key string, expires time.Duration) (string, error) {
	return s.backend.PresignGet(ctx, key, expires)
}

// ReadSnapshot 按对象键读取快照内容，供没有直传能力的后端回退。
func (s *Store) ReadSnapshot(ctx context.Context, key string) ([]byte, error) {
	return s.backend.Get(ctx, key)
}

// DeleteSnapshot 删除一个快照对象，不存在时视为成功。
func (s *Store) DeleteSnapshot(ctx context.Context, key string) error {
	if key == "" {
		return nil
	}
	return s.backend.Delete(ctx, key)
}

func (s *Store) SwitchBackend(ctx context.Context, next contentstore.Backend) error {
	if next == nil {
		return errors.New("room: 缺少新的存储后端")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, value := range s.data {
		body, err := json.Marshal(value)
		if err != nil {
			return err
		}
		if err := next.Put(ctx, value.Code+".json", body, "application/json; charset=utf-8"); err != nil {
			return err
		}
		for _, member := range value.Members {
			if member.SnapshotKey == "" {
				continue
			}
			payload, err := s.backend.Get(ctx, member.SnapshotKey)
			if err != nil {
				return err
			}
			if err := next.Put(ctx, member.SnapshotKey, payload, "application/json; charset=utf-8"); err != nil {
				return err
			}
		}
	}
	s.backend = next
	return nil
}

func (s *Store) persist(value *Room) error {
	body, err := json.Marshal(value)
	if err != nil {
		return err
	}
	return s.backend.Put(context.Background(), value.Code+".json", body,
		"application/json; charset=utf-8")
}

func (s *Store) remove(code string) error {
	return s.backend.Delete(context.Background(), code+".json")
}

// removeRoom 删除房间记录及其成员引用的快照对象。
func (s *Store) removeRoom(value *Room) error {
	if value == nil {
		return nil
	}
	for _, member := range value.Members {
		if member.SnapshotKey != "" {
			_ = s.backend.Delete(context.Background(), member.SnapshotKey)
		}
	}
	return s.remove(value.Code)
}

func randomHex(bytes int) (string, error) {
	buffer := make([]byte, bytes)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	return hex.EncodeToString(buffer), nil
}

func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// Service 提供房间的创建、加入、更新与退出。
type Service struct {
	store *Store
	ttl   func() time.Duration
}

// NewService 构造服务并沿用本地 data/rooms 目录。
func NewService(dataDir string, ttl func() time.Duration) (*Service, error) {
	store, err := NewStore(dataDir)
	if err != nil {
		return nil, err
	}
	return &Service{store: store, ttl: ttl}, nil
}

// NewServiceWithBackend 使用指定对象存储后端构造服务。
func NewServiceWithBackend(ttl func() time.Duration, backend contentstore.Backend) (*Service, error) {
	store, err := NewStoreWithBackend(backend)
	if err != nil {
		return nil, err
	}
	return &Service{store: store, ttl: ttl}, nil
}

// BackendName 返回当前房间内容存储驱动名。
func (s *Service) BackendName() string { return s.store.BackendName() }

// SwitchBackend 把现有房间复制到新后端后切换写入目标。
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
	raw, err := s.store.backend.Get(ctx, uploadKey)
	if err != nil {
		return Snapshot{}, "", errors.New("room: 上传的课表不存在或已过期")
	}
	if len(raw) > MaxSnapshotBytes {
		_ = s.store.DeleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照过大")
	}
	var snapshot Snapshot
	if err := json.Unmarshal(raw, &snapshot); err != nil {
		_ = s.store.DeleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照格式不正确")
	}
	if err := validateSnapshot(snapshot); err != nil {
		_ = s.store.DeleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", err
	}
	normalized, err := json.Marshal(snapshot)
	if err != nil {
		_ = s.store.DeleteSnapshot(ctx, uploadKey)
		return Snapshot{}, "", errors.New("room: 课表快照格式不正确")
	}
	finalKey := snapshotObjectKey(uploadID)
	if err := s.store.backend.Put(ctx, finalKey, normalized, "application/json; charset=utf-8"); err != nil {
		return Snapshot{}, "", errors.New("room: 保存课表快照失败")
	}
	_ = s.store.DeleteSnapshot(ctx, uploadKey)
	return snapshot, finalKey, nil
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

// Create 新建房间，创建者自动成为第一位成员。
func (s *Service) Create(nickname string, snapshot Snapshot) (*Created, error) {
	return s.create(nickname, snapshot, "")
}

// CreateFromUpload 使用客户端直接上传到对象存储的快照创建房间。
func (s *Service) CreateFromUpload(ctx context.Context, nickname, uploadID string) (*Created, error) {
	snapshot, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.create(nickname, snapshot, key)
	if err != nil {
		_ = s.store.DeleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

func (s *Service) create(nickname string, snapshot Snapshot, snapshotKey string) (*Created, error) {
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if snapshotKey == "" {
		if err := validateSnapshot(snapshot); err != nil {
			return nil, err
		}
	} else {
		snapshot = Snapshot{}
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
	value := &Room{
		CreatedAt: now.Unix(),
		ExpiresAt: now.Add(s.ttl()).Unix(),
		OwnerID:   memberID,
		Members: []Member{{
			ID:          memberID,
			Nickname:    nickname,
			JoinedAt:    now.Unix(),
			UpdatedAt:   now.Unix(),
			TokenHash:   hashToken(token),
			Snapshot:    snapshot,
			SnapshotKey: snapshotKey,
		}},
	}
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	code, err := s.uniqueCodeLocked()
	if err != nil {
		return nil, err
	}
	value.Code = code
	s.store.data[code] = value
	if err := s.store.persist(value); err != nil {
		delete(s.store.data, code)
		return nil, err
	}
	return &Created{
		Code:      code,
		MemberID:  memberID,
		Token:     token,
		ExpiresAt: value.ExpiresAt,
		Room:      value.View(),
	}, nil
}

// uniqueCodeLocked 生成未被占用的 6 位房间号。调用方必须已持有写锁。
func (s *Service) uniqueCodeLocked() (string, error) {
	for attempt := 0; attempt < 40; attempt++ {
		buffer := make([]byte, 4)
		if _, err := rand.Read(buffer); err != nil {
			return "", err
		}
		number := (uint32(buffer[0])<<24 | uint32(buffer[1])<<16 |
			uint32(buffer[2])<<8 | uint32(buffer[3])) % 1000000
		code := fmt.Sprintf("%06d", number)
		if _, exists := s.store.data[code]; !exists {
			return code, nil
		}
	}
	return "", errors.New("room: 房间号生成失败，请稍后重试")
}

// Join 加入房间。
func (s *Service) Join(code, nickname string, snapshot Snapshot) (*Created, error) {
	return s.join(code, nickname, snapshot, "")
}

// JoinFromUpload 使用客户端直接上传到对象存储的快照加入房间。
func (s *Service) JoinFromUpload(ctx context.Context, code, nickname, uploadID string) (*Created, error) {
	snapshot, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	created, err := s.join(code, nickname, snapshot, key)
	if err != nil {
		_ = s.store.DeleteSnapshot(ctx, key)
		return nil, err
	}
	return created, nil
}

func (s *Service) join(code, nickname string, snapshot Snapshot, snapshotKey string) (*Created, error) {
	code = strings.TrimSpace(code)
	if !isRoomCode(code) {
		return nil, ErrNotFound
	}
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if snapshotKey == "" {
		if err := validateSnapshot(snapshot); err != nil {
			return nil, err
		}
	} else {
		snapshot = Snapshot{}
	}
	token, err := randomHex(24)
	if err != nil {
		return nil, err
	}
	memberID, err := randomHex(8)
	if err != nil {
		return nil, err
	}
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, ok := s.store.data[code]
	if !ok {
		return nil, ErrNotFound
	}
	if value.ExpiresAt <= time.Now().Unix() {
		delete(s.store.data, code)
		_ = s.store.removeRoom(value)
		return nil, ErrNotFound
	}
	if len(value.Members) >= MaxMembers {
		return nil, ErrFull
	}
	for _, member := range value.Members {
		if member.Nickname == nickname {
			return nil, ErrNicknameTaken
		}
	}
	now := time.Now().Unix()
	value.Members = append(value.Members, Member{
		ID:          memberID,
		Nickname:    nickname,
		JoinedAt:    now,
		UpdatedAt:   now,
		TokenHash:   hashToken(token),
		Snapshot:    snapshot,
		SnapshotKey: snapshotKey,
	})
	if err := s.store.persist(value); err != nil {
		value.Members = value.Members[:len(value.Members)-1]
		return nil, err
	}
	return &Created{
		Code:      code,
		MemberID:  memberID,
		Token:     token,
		ExpiresAt: value.ExpiresAt,
		Room:      value.View(),
	}, nil
}

// Get 读取房间。过期房间按不存在处理。
func (s *Service) Get(code string) (*PublicRoom, error) {
	code = strings.TrimSpace(code)
	s.store.mu.RLock()
	value, ok := s.store.data[code]
	if ok && value.ExpiresAt <= time.Now().Unix() {
		ok = false
	}
	var view PublicRoom
	if ok {
		view = value.View()
	}
	s.store.mu.RUnlock()
	if !ok {
		s.DeleteIfExpired(code)
		return nil, ErrNotFound
	}
	return &view, nil
}

// Update 更新自己的昵称或课表快照。
func (s *Service) Update(code, memberID, token string, nickname *string, snapshot *Snapshot) (*PublicRoom, error) {
	return s.update(code, memberID, token, nickname, snapshot, "")
}

// UpdateFromUpload 使用客户端直接上传到对象存储的快照更新成员信息。
func (s *Service) UpdateFromUpload(ctx context.Context, code, memberID, token, uploadID string) (*PublicRoom, error) {
	snapshot, key, err := s.loadUploadedSnapshot(ctx, uploadID)
	if err != nil {
		return nil, err
	}
	view, err := s.update(code, memberID, token, nil, &snapshot, key)
	if err != nil {
		_ = s.store.DeleteSnapshot(ctx, key)
		return nil, err
	}
	return view, nil
}

func (s *Service) update(code, memberID, token string, nickname *string, snapshot *Snapshot, snapshotKey string) (*PublicRoom, error) {
	code = strings.TrimSpace(code)
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, err := s.liveRoomLocked(code)
	if err != nil {
		return nil, err
	}
	member := findMember(value, memberID)
	if member == nil || member.TokenHash != hashToken(token) {
		return nil, ErrForbidden
	}
	if nickname != nil {
		cleaned, err := normalizeNickname(*nickname)
		if err != nil {
			return nil, err
		}
		for _, other := range value.Members {
			if other.ID != member.ID && other.Nickname == cleaned {
				return nil, ErrNicknameTaken
			}
		}
		member.Nickname = cleaned
	}
	oldSnapshotKey := member.SnapshotKey
	if snapshot != nil {
		if snapshotKey == "" {
			if err := validateSnapshot(*snapshot); err != nil {
				return nil, err
			}
			member.Snapshot = *snapshot
		} else {
			member.Snapshot = Snapshot{}
		}
		member.SnapshotKey = snapshotKey
	}
	member.UpdatedAt = time.Now().Unix()
	if err := s.store.persist(value); err != nil {
		return nil, err
	}
	if oldSnapshotKey != "" && oldSnapshotKey != member.SnapshotKey {
		_ = s.store.DeleteSnapshot(context.Background(), oldSnapshotKey)
	}
	view := value.View()
	return &view, nil
}

// Leave 成员退出；房主退出时把房主转给最早加入的成员，最后一人退出则删除房间。
func (s *Service) Leave(code, memberID, token string) error {
	code = strings.TrimSpace(code)
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, err := s.liveRoomLocked(code)
	if err != nil {
		return err
	}
	member := findMember(value, memberID)
	if member == nil {
		return nil
	}
	if member.TokenHash != hashToken(token) {
		return ErrForbidden
	}
	remaining := make([]Member, 0, len(value.Members))
	removedKey := ""
	for _, item := range value.Members {
		if item.ID != memberID {
			remaining = append(remaining, item)
			continue
		}
		removedKey = item.SnapshotKey
	}
	if len(remaining) == 0 {
		delete(s.store.data, code)
		return s.store.removeRoom(value)
	}
	value.Members = remaining
	if value.OwnerID == memberID {
		value.OwnerID = remaining[0].ID
	}
	if err := s.store.persist(value); err != nil {
		return err
	}
	if removedKey != "" {
		_ = s.store.DeleteSnapshot(context.Background(), removedKey)
	}
	return nil
}

// Kick 房主移除成员。
func (s *Service) Kick(code, ownerID, token, targetID string) error {
	code = strings.TrimSpace(code)
	if ownerID == targetID {
		return errors.New("room: 不能移除自己，请使用退出")
	}
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, err := s.liveRoomLocked(code)
	if err != nil {
		return err
	}
	if value.OwnerID != ownerID {
		return ErrForbidden
	}
	owner := findMember(value, ownerID)
	if owner == nil || owner.TokenHash != hashToken(token) {
		return ErrForbidden
	}
	remaining := make([]Member, 0, len(value.Members))
	removed := false
	removedKey := ""
	for _, item := range value.Members {
		if item.ID == targetID {
			removed = true
			removedKey = item.SnapshotKey
			continue
		}
		remaining = append(remaining, item)
	}
	if !removed {
		return ErrNotFound
	}
	value.Members = remaining
	if err := s.store.persist(value); err != nil {
		return err
	}
	if removedKey != "" {
		_ = s.store.DeleteSnapshot(context.Background(), removedKey)
	}
	return nil
}

// Dissolve 房主解散房间。
func (s *Service) Dissolve(code, memberID, token string) error {
	code = strings.TrimSpace(code)
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, ok := s.store.data[code]
	if !ok {
		return nil
	}
	if value.OwnerID != memberID {
		return ErrForbidden
	}
	owner := findMember(value, memberID)
	if owner == nil || owner.TokenHash != hashToken(token) {
		return ErrForbidden
	}
	delete(s.store.data, code)
	return s.store.removeRoom(value)
}

func (s *Service) liveRoomLocked(code string) (*Room, error) {
	value, ok := s.store.data[code]
	if !ok {
		return nil, ErrNotFound
	}
	if value.ExpiresAt <= time.Now().Unix() {
		delete(s.store.data, code)
		_ = s.store.removeRoom(value)
		return nil, ErrNotFound
	}
	return value, nil
}

// DeleteIfExpired 删除已过期的房间，供读取路径调用。
func (s *Service) DeleteIfExpired(code string) {
	s.store.mu.Lock()
	defer s.store.mu.Unlock()
	value, ok := s.store.data[code]
	if ok && value.ExpiresAt <= time.Now().Unix() {
		delete(s.store.data, code)
		_ = s.store.removeRoom(value)
	}
}

// Purge 删除过期超过 grace 的房间。
func (s *Service) Purge(grace time.Duration) int {
	cutoff := time.Now().Add(-grace).Unix()
	s.store.mu.Lock()
	codes := make([]string, 0)
	for code, value := range s.store.data {
		if value.ExpiresAt < cutoff {
			codes = append(codes, code)
		}
	}
	s.store.mu.Unlock()
	for _, code := range codes {
		s.DissolveByAdmin(code)
	}
	return len(codes)
}

// DissolveByAdmin 无条件删除房间。
func (s *Service) DissolveByAdmin(code string) error {
	code = strings.TrimSpace(code)
	s.store.mu.Lock()
	value := s.store.data[code]
	delete(s.store.data, code)
	s.store.mu.Unlock()
	if value == nil {
		return s.store.remove(code)
	}
	return s.store.removeRoom(value)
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

// List 返回房间摘要。
func (s *Service) List(query string, offset, limit int) ([]Summary, int) {
	query = strings.ToLower(strings.TrimSpace(query))
	now := time.Now().Unix()
	s.store.mu.RLock()
	items := make([]Summary, 0, len(s.store.data))
	for _, value := range s.store.data {
		names := make([]string, 0, len(value.Members))
		for _, member := range value.Members {
			names = append(names, member.Nickname)
		}
		joined := strings.Join(names, "、")
		if query != "" &&
			!strings.Contains(value.Code, query) &&
			!strings.Contains(strings.ToLower(joined), query) {
			continue
		}
		items = append(items, Summary{
			Code:      value.Code,
			CreatedAt: value.CreatedAt,
			ExpiresAt: value.ExpiresAt,
			Members:   len(value.Members),
			Nicknames: joined,
			Expired:   value.ExpiresAt <= now,
		})
	}
	s.store.mu.RUnlock()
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

// Stats 返回房间概览。
type Stats struct {
	Rooms   int `json:"rooms"`
	Members int `json:"members"`
	Active  int `json:"active"`
}

// Stats 统计房间数量。
func (s *Service) Stats() Stats {
	now := time.Now().Unix()
	s.store.mu.RLock()
	defer s.store.mu.RUnlock()
	out := Stats{Rooms: len(s.store.data)}
	for _, value := range s.store.data {
		out.Members += len(value.Members)
		if value.ExpiresAt > now {
			out.Active++
		}
	}
	return out
}

// isRoomCode 判断是否为 6 位数字房间号。
func isRoomCode(code string) bool {
	if len(code) != 6 {
		return false
	}
	for index := 0; index < len(code); index++ {
		if code[index] < '0' || code[index] > '9' {
			return false
		}
	}
	return true
}

func findMember(value *Room, id string) *Member {
	for index := range value.Members {
		if value.Members[index].ID == id {
			return &value.Members[index]
		}
	}
	return nil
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
		return errors.New("room: 课表数据过大")
	}
	return nil
}
