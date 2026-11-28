// Package room 实现「一起找时间」的房间：多人用 6 位数字加入，各自上传课表快照，
// 任一成员拉取全量后在本地计算共同空闲。
package room

import (
	"crypto/rand"
	"crypto/sha256"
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
)

// 房间容量与有效期上限。
const (
	MaxMembers       = 12
	MaxSnapshotBytes = 256 << 10
	MaxCourses       = 500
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
	ID        string   `json:"id"`
	Nickname  string   `json:"nickname"`
	JoinedAt  int64    `json:"joinedAt"`
	UpdatedAt int64    `json:"updatedAt"`
	TokenHash string   `json:"tokenHash"`
	Snapshot  Snapshot `json:"snapshot"`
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
	ID        string   `json:"id"`
	Nickname  string   `json:"nickname"`
	JoinedAt  int64    `json:"joinedAt"`
	UpdatedAt int64    `json:"updatedAt"`
	Owner     bool     `json:"owner"`
	Snapshot  Snapshot `json:"snapshot"`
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
			ID:        member.ID,
			Nickname:  member.Nickname,
			JoinedAt:  member.JoinedAt,
			UpdatedAt: member.UpdatedAt,
			Owner:     member.ID == r.OwnerID,
			Snapshot:  member.Snapshot,
		})
	}
	sort.SliceStable(view.Members, func(i, j int) bool {
		return view.Members[i].JoinedAt < view.Members[j].JoinedAt
	})
	return view
}

// Store 保存房间，一条记录一个文件。
type Store struct {
	dir  string
	mu   sync.RWMutex
	data map[string]*Room
}

// NewStore 打开存储目录并重建索引。
func NewStore(dir string) (*Store, error) {
	root := filepath.Join(dir, "rooms")
	if err := os.MkdirAll(root, 0o750); err != nil {
		return nil, err
	}
	store := &Store{dir: root, data: make(map[string]*Room)}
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
		var value Room
		if json.Unmarshal(raw, &value) == nil && value.Code != "" {
			store.data[value.Code] = &value
		}
	}
	return store, nil
}

func (s *Store) persist(value *Room) error {
	body, err := json.Marshal(value)
	if err != nil {
		return err
	}
	final := filepath.Join(s.dir, value.Code+".json")
	temp := final + ".tmp"
	if err := os.WriteFile(temp, body, 0o640); err != nil {
		return err
	}
	return os.Rename(temp, final)
}

func (s *Store) remove(code string) error {
	err := os.Remove(filepath.Join(s.dir, code+".json"))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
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

// NewService 构造服务；ttl 每个请求取一次，便于后台改配置后立即生效。
func NewService(dataDir string, ttl func() time.Duration) (*Service, error) {
	store, err := NewStore(dataDir)
	if err != nil {
		return nil, err
	}
	return &Service{store: store, ttl: ttl}, nil
}

// Created 是创建或加入房间的结果。
type Created struct {
	Code      string     `json:"code"`
	MemberID  string     `json:"memberId"`
	Token     string     `json:"token"`
	ExpiresAt int64      `json:"expiresAt"`
	Room      PublicRoom `json:"room"`
}

// Create 新建房间，创建者自动成为第一位成员。
func (s *Service) Create(nickname string, snapshot Snapshot) (*Created, error) {
	nickname, err := normalizeNickname(nickname)
	if err != nil {
		return nil, err
	}
	if err := validateSnapshot(snapshot); err != nil {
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
	value := &Room{
		CreatedAt: now.Unix(),
		ExpiresAt: now.Add(s.ttl()).Unix(),
		OwnerID:   memberID,
		Members: []Member{{
			ID:        memberID,
			Nickname:  nickname,
			JoinedAt:  now.Unix(),
			UpdatedAt: now.Unix(),
			TokenHash: hashToken(token),
			Snapshot:  snapshot,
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
		_ = s.store.remove(code)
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
		ID:        memberID,
		Nickname:  nickname,
		JoinedAt:  now,
		UpdatedAt: now,
		TokenHash: hashToken(token),
		Snapshot:  snapshot,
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
	if snapshot != nil {
		if err := validateSnapshot(*snapshot); err != nil {
			return nil, err
		}
		member.Snapshot = *snapshot
	}
	member.UpdatedAt = time.Now().Unix()
	if err := s.store.persist(value); err != nil {
		return nil, err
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
	for _, item := range value.Members {
		if item.ID != memberID {
			remaining = append(remaining, item)
		}
	}
	if len(remaining) == 0 {
		delete(s.store.data, code)
		return s.store.remove(code)
	}
	value.Members = remaining
	if value.OwnerID == memberID {
		value.OwnerID = remaining[0].ID
	}
	return s.store.persist(value)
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
	for _, item := range value.Members {
		if item.ID == targetID {
			removed = true
			continue
		}
		remaining = append(remaining, item)
	}
	if !removed {
		return ErrNotFound
	}
	value.Members = remaining
	return s.store.persist(value)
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
	return s.store.remove(code)
}

func (s *Service) liveRoomLocked(code string) (*Room, error) {
	value, ok := s.store.data[code]
	if !ok {
		return nil, ErrNotFound
	}
	if value.ExpiresAt <= time.Now().Unix() {
		delete(s.store.data, code)
		_ = s.store.remove(code)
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
		_ = s.store.remove(code)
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
	delete(s.store.data, code)
	s.store.mu.Unlock()
	return s.store.remove(code)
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
