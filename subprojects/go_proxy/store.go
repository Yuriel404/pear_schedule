package main

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"sort"
	"sync"
	"time"
)

const (
	// 明文与加密两种文件前缀，便于将来升级格式时区分。
	storeMagicPlain  = "NJP0"
	storeMagicSealed = "NJP1"
	storeVersion     = 1
)

// storeEntry 是一条「浏览器会话 → 上游 Cookie」的长期凭据。
//
// 它和内存里的会话不是一回事：内存会话 12 小时就清（省内存），
// 这里按 cookie 自己的过期时间保存（CASTGC 通常 30 天），用户隔几天
// 回来时还能恢复出同一个罐子，CAS 直接免密放行。
type storeEntry struct {
	SessionID string         `json:"id"`
	CreatedAt time.Time      `json:"created"`
	LastSeen  time.Time      `json:"seen"`
	Cookies   []storedCookie `json:"cookies"`
	// 以下是后台展示用的来源信息，随快照一起加密保存，重启后仍能看到。
	RemoteIP  string `json:"ip,omitempty"`
	UserAgent string `json:"ua,omitempty"`
	Account   string `json:"account,omitempty"`
}

type storeFile struct {
	Version int          `json:"version"`
	SavedAt time.Time    `json:"savedAt"`
	Entries []storeEntry `json:"entries"`
}

type storeStats struct {
	Path       string    `json:"path"`
	Entries    int       `json:"entries"`
	Encrypted  bool      `json:"encrypted"`
	MaxEntries int       `json:"maxEntries"`
	LastSaveAt time.Time `json:"lastSaveAt"`
	LastErr    string    `json:"lastErr,omitempty"`
	FileBytes  int64     `json:"fileBytes"`
	// ExpiringSoon 是 72 小时内会过期的条目数，用来提示「这批人要重登了」。
	ExpiringSoon int `json:"expiringSoon"`
}

// sessionStore 负责凭据快照的读写。
//
// 安全约定：
//   - 有密钥时整个文件 AES-256-GCM 加密，密钥不落盘、不进仓库；
//   - 文件 0600、目录 0700；
//   - 任何日志与后台输出都不包含 cookie 值。
type sessionStore struct {
	path       string
	key        []byte
	maxEntries int

	mu         sync.Mutex
	entries    map[string]storeEntry
	dirty      bool
	lastSaveAt time.Time
	lastErr    string
}

func newSessionStore(path string, key []byte, maxEntries int) (*sessionStore, error) {
	if maxEntries <= 0 {
		maxEntries = defaultMaxStoreEntries
	}
	store := &sessionStore{
		path:       path,
		key:        key,
		maxEntries: maxEntries,
		entries:    make(map[string]storeEntry),
	}
	if path == "" {
		return store, nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return nil, fmt.Errorf("create store dir: %w", err)
	}
	if err := store.load(); err != nil {
		// 文件损坏 / 密钥不对不该阻止代理启动：丢掉旧凭据最多让用户重登一次。
		log.Printf("warning: proxy session store not loaded (%v); starting empty", err)
	}
	return store, nil
}

func (s *sessionStore) enabled() bool { return s.path != "" }

func (s *sessionStore) load() error {
	data, err := os.ReadFile(s.path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil
		}
		return err
	}
	plain, err := s.open(data)
	if err != nil {
		return err
	}
	var file storeFile
	if err := json.Unmarshal(plain, &file); err != nil {
		return err
	}
	now := time.Now()
	loaded := 0
	s.mu.Lock()
	for _, entry := range file.Entries {
		if entry.SessionID == "" || len(entry.Cookies) == 0 {
			continue
		}
		if !hasLiveCookie(entry.Cookies, now) {
			continue
		}
		s.entries[entry.SessionID] = entry
		loaded++
	}
	s.mu.Unlock()
	log.Printf("[store] loaded %d session(s) from %s (encrypted=%t)", loaded, s.path, len(s.key) > 0)
	return nil
}

func hasLiveCookie(cookies []storedCookie, now time.Time) bool {
	for _, cookie := range cookies {
		if cookie.Name != "" && !cookie.expired(now) {
			return true
		}
	}
	return false
}

func (s *sessionStore) seal(plain []byte) ([]byte, error) {
	if len(s.key) == 0 {
		return append([]byte(storeMagicPlain), plain...), nil
	}
	block, err := aes.NewCipher(s.key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return nil, err
	}
	header := append([]byte(storeMagicSealed), nonce...)
	return gcm.Seal(header, nonce, plain, nil), nil
}

func (s *sessionStore) open(data []byte) ([]byte, error) {
	if bytes.HasPrefix(data, []byte(storeMagicPlain)) {
		return data[len(storeMagicPlain):], nil
	}
	if !bytes.HasPrefix(data, []byte(storeMagicSealed)) {
		return nil, errors.New("unknown store format")
	}
	if len(s.key) == 0 {
		return nil, errors.New("store is encrypted but no PROXY_STORE_KEY was provided")
	}
	block, err := aes.NewCipher(s.key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	body := data[len(storeMagicSealed):]
	if len(body) < gcm.NonceSize() {
		return nil, errors.New("store file is truncated")
	}
	nonce := body[:gcm.NonceSize()]
	return gcm.Open(nil, nonce, body[gcm.NonceSize():], nil)
}

// put 只在内存里更新条目，真正的落盘交给 flush，避免每个请求都写文件。
func (s *sessionStore) put(entry storeEntry) {
	if !s.enabled() || entry.SessionID == "" {
		return
	}
	now := time.Now()
	live := make([]storedCookie, 0, len(entry.Cookies))
	for _, cookie := range entry.Cookies {
		if cookie.Name != "" && !cookie.expired(now) {
			live = append(live, cookie)
		}
	}
	if len(live) == 0 {
		s.delete(entry.SessionID)
		return
	}
	entry.Cookies = live
	if entry.CreatedAt.IsZero() {
		entry.CreatedAt = now
	}
	if entry.LastSeen.IsZero() {
		entry.LastSeen = now
	}
	s.mu.Lock()
	s.entries[entry.SessionID] = entry
	s.dirty = true
	s.mu.Unlock()
}

func (s *sessionStore) get(id string) (storeEntry, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	entry, ok := s.entries[id]
	return entry, ok
}

func (s *sessionStore) delete(id string) {
	if !s.enabled() {
		return
	}
	s.mu.Lock()
	if _, ok := s.entries[id]; ok {
		delete(s.entries, id)
		s.dirty = true
	}
	s.mu.Unlock()
}

// prune 先按 cookie 过期淘汰，再按最久未用淘汰到上限以内。
func (s *sessionStore) prune(max int) {
	if !s.enabled() {
		return
	}
	if max <= 0 {
		max = s.maxEntries
	}
	now := time.Now()
	s.mu.Lock()
	defer s.mu.Unlock()
	for id, entry := range s.entries {
		if !hasLiveCookie(entry.Cookies, now) {
			delete(s.entries, id)
			s.dirty = true
		}
	}
	if len(s.entries) <= max {
		return
	}
	ordered := make([]storeEntry, 0, len(s.entries))
	for _, entry := range s.entries {
		ordered = append(ordered, entry)
	}
	sort.Slice(ordered, func(a, b int) bool { return ordered[a].LastSeen.Before(ordered[b].LastSeen) })
	for i := 0; i < len(ordered)-max; i++ {
		delete(s.entries, ordered[i].SessionID)
		s.dirty = true
	}
}

// flush 原子写盘：先写临时文件再 rename，避免进程中断留下半个文件。
func (s *sessionStore) flush() error {
	if !s.enabled() {
		return nil
	}
	s.mu.Lock()
	if !s.dirty {
		s.mu.Unlock()
		return nil
	}
	entries := make([]storeEntry, 0, len(s.entries))
	for _, entry := range s.entries {
		entries = append(entries, entry)
	}
	s.dirty = false
	s.mu.Unlock()

	payload, err := json.Marshal(storeFile{Version: storeVersion, SavedAt: time.Now(), Entries: entries})
	if err != nil {
		s.recordError(err)
		return err
	}
	sealed, err := s.seal(payload)
	if err != nil {
		s.recordError(err)
		return err
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, sealed, 0o600); err != nil {
		s.recordError(err)
		return err
	}
	if err := os.Rename(tmp, s.path); err != nil {
		s.recordError(err)
		return err
	}
	s.mu.Lock()
	s.lastSaveAt = time.Now()
	s.lastErr = ""
	s.mu.Unlock()
	return nil
}

func (s *sessionStore) recordError(err error) {
	s.mu.Lock()
	s.lastErr = err.Error()
	s.dirty = true
	s.mu.Unlock()
	log.Printf("warning: proxy session store flush failed: %v", err)
}

func (s *sessionStore) stats() storeStats {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	soon := now.Add(72 * time.Hour)
	expiring := 0
	for _, entry := range s.entries {
		if !entry.LastSeen.IsZero() && entry.LastSeen.After(soon) {
			continue
		}
		if hasLiveCookie(entry.Cookies, now) && !hasLiveCookie(entry.Cookies, soon) {
			expiring++
		}
	}
	stats := storeStats{
		Path:         s.path,
		Entries:      len(s.entries),
		Encrypted:    len(s.key) > 0,
		MaxEntries:   s.maxEntries,
		LastSaveAt:   s.lastSaveAt,
		LastErr:      s.lastErr,
		ExpiringSoon: expiring,
	}
	if s.path != "" {
		if info, err := os.Stat(s.path); err == nil {
			stats.FileBytes = info.Size()
		}
	}
	return stats
}

// storeSummary 是后台展示用的条目摘要，不含 cookie 值。
type storeSummary struct {
	SessionID string    `json:"id"`
	CreatedAt time.Time `json:"createdAt"`
	LastSeen  time.Time `json:"lastSeen"`
	Cookies   int       `json:"cookies"`
	RemoteIP  string    `json:"remoteIp,omitempty"`
	UserAgent string    `json:"userAgent,omitempty"`
	Account   string    `json:"account,omitempty"`
	ExpiresAt time.Time `json:"expiresAt,omitempty"`
}

// list 返回凭据库里的全部条目，按最近使用倒序。
func (s *sessionStore) list() []storeSummary {
	if !s.enabled() {
		return nil
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	items := make([]storeSummary, 0, len(s.entries))
	for _, entry := range s.entries {
		summary := storeSummary{
			SessionID: entry.SessionID,
			CreatedAt: entry.CreatedAt,
			LastSeen:  entry.LastSeen,
			Cookies:   len(entry.Cookies),
			RemoteIP:  entry.RemoteIP,
			UserAgent: entry.UserAgent,
			Account:   entry.Account,
		}
		for _, cookie := range entry.Cookies {
			if cookie.expired(now) || cookie.Expires.IsZero() {
				continue
			}
			if summary.ExpiresAt.IsZero() || cookie.Expires.Before(summary.ExpiresAt) {
				summary.ExpiresAt = cookie.Expires
			}
		}
		items = append(items, summary)
	}
	sort.Slice(items, func(a, b int) bool { return items[a].LastSeen.After(items[b].LastSeen) })
	return items
}

// remove 精确删除一条凭据；后台按前缀匹配后调用它。
func (s *sessionStore) remove(id string) bool {
	if !s.enabled() {
		return false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.entries[id]; !ok {
		return false
	}
	delete(s.entries, id)
	s.dirty = true
	return true
}

// find 按完整 id 或展示用前缀找条目，返回完整 id。
func (s *sessionStore) find(prefix string) (string, bool) {
	if !s.enabled() || prefix == "" {
		return "", false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.entries[prefix]; ok {
		return prefix, true
	}
	for id := range s.entries {
		if shortID(id) == prefix {
			return id, true
		}
	}
	return "", false
}

// parseStoreKey 接受 base64 或 hex 的 32 字节密钥。
func parseStoreKey(raw string) ([]byte, error) {
	value := string(bytes.TrimSpace([]byte(raw)))
	if value == "" {
		return nil, nil
	}
	if decoded, err := base64.StdEncoding.DecodeString(value); err == nil && len(decoded) == 32 {
		return decoded, nil
	}
	if decoded, err := base64.RawURLEncoding.DecodeString(value); err == nil && len(decoded) == 32 {
		return decoded, nil
	}
	if len(value) == 64 {
		decoded := make([]byte, 32)
		if _, err := fmt.Sscanf(value, "%x", &decoded); err == nil {
			return decoded, nil
		}
	}
	return nil, errors.New("PROXY_STORE_KEY must be 32 bytes encoded as base64 or hex")
}
