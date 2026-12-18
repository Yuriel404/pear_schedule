package share

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// Settings 是可在管理后台修改的运行参数。
type Settings struct {
	// ShareTTLMinutes 是本站分享码有效期，默认 30 分钟，与 WakeUp 一致。
	ShareTTLMinutes int `json:"shareTtlMinutes"`
	// CreateEnabled 控制是否允许创建分享码。
	CreateEnabled bool `json:"createEnabled"`
	// WakeupImportEnabled 控制是否允许代理解析 WakeUp 口令。
	WakeupImportEnabled bool `json:"wakeupImportEnabled"`
	// CreatePerMinute 是单客户端（缺省按 IP）每分钟创建次数上限。
	CreatePerMinute int `json:"createPerMinute"`
	// ImportPerMinute 是单客户端（缺省按 IP）每分钟解析次数上限。
	ImportPerMinute int `json:"importPerMinute"`
	// MaxCourses 是单次分享允许的课程条目上限。
	MaxCourses int `json:"maxCourses"`
	// IcsEnabled 控制是否允许生成 .ics 短链。
	IcsEnabled bool `json:"icsEnabled"`
	// IcsTTLMinutes 是 .ics 短链有效期，默认 60 分钟。
	IcsTTLMinutes int `json:"icsTtlMinutes"`
	// RoomsEnabled 控制是否允许创建房间。
	RoomsEnabled bool `json:"roomsEnabled"`
	// RoomTTLMinutes 是房间有效期，默认 720 分钟（12 小时）。
	RoomTTLMinutes int `json:"roomTtlMinutes"`
	// PublicBaseURL 是对外公开访问基址，本地存储时用于拼接 /s/ 日历链接。
	// 可为空，此时按请求 Host / X-Forwarded-* 推断；可包含反代子路径（如 /files）。
	PublicBaseURL string `json:"publicBaseUrl"`
	// Notice 是管理后台下发给客户端的提示文案，空串表示不展示。
	Notice string `json:"notice"`
	// AdminToken 是管理后台口令，首次启动自动生成。
	AdminToken string `json:"adminToken"`
}

// DefaultSettings 返回出厂参数。
func DefaultSettings() Settings {
	return Settings{
		ShareTTLMinutes:     30,
		CreateEnabled:       true,
		WakeupImportEnabled: true,
		CreatePerMinute:     10,
		ImportPerMinute:     20,
		MaxCourses:          500,
		IcsEnabled:          true,
		IcsTTLMinutes:       60,
		RoomsEnabled:        true,
		RoomTTLMinutes:      720,
		Notice:              "",
	}
}

// SettingsStore 负责参数的读写与持久化。
type SettingsStore struct {
	path string
	mu   sync.RWMutex
	data Settings
}

// OpenSettings 读取参数文件；不存在时写一份默认值。
//
// 逐字段读取而不是直接反序列化到结构体：以后新增字段时，旧配置文件里没有
// 该字段，用结构体解码会把它当成零值（布尔字段就变成关闭），导致升级后
// 功能静默失效。
func OpenSettings(dir string) (*SettingsStore, error) {
	path := filepath.Join(dir, "config.json")
	store := &SettingsStore{path: path, data: DefaultSettings()}
	raw, err := os.ReadFile(path)
	if err == nil {
		var fields map[string]json.RawMessage
		if json.Unmarshal(raw, &fields) == nil {
			applySettings(&store.data, fields)
		}
	} else if !os.IsNotExist(err) {
		return nil, err
	}
	if store.data.AdminToken == "" {
		token, err := RandomToken(18)
		if err != nil {
			return nil, err
		}
		store.data.AdminToken = token
	}
	store.data = sanitize(store.data)
	if err := store.save(); err != nil {
		return nil, err
	}
	return store, nil
}

func applySettings(target *Settings, fields map[string]json.RawMessage) {
	decodeInt := func(key string, assign func(int)) {
		if raw, ok := fields[key]; ok {
			var value int
			if json.Unmarshal(raw, &value) == nil {
				assign(value)
			}
		}
	}
	decodeBool := func(key string, assign func(bool)) {
		if raw, ok := fields[key]; ok {
			var value bool
			if json.Unmarshal(raw, &value) == nil {
				assign(value)
			}
		}
	}
	decodeString := func(key string, assign func(string)) {
		if raw, ok := fields[key]; ok {
			var value string
			if json.Unmarshal(raw, &value) == nil {
				assign(value)
			}
		}
	}
	decodeInt("shareTtlMinutes", func(v int) { target.ShareTTLMinutes = v })
	decodeBool("createEnabled", func(v bool) { target.CreateEnabled = v })
	decodeBool("wakeupImportEnabled", func(v bool) { target.WakeupImportEnabled = v })
	decodeInt("createPerMinute", func(v int) { target.CreatePerMinute = v })
	decodeInt("importPerMinute", func(v int) { target.ImportPerMinute = v })
	decodeInt("maxCourses", func(v int) { target.MaxCourses = v })
	decodeBool("icsEnabled", func(v bool) { target.IcsEnabled = v })
	decodeInt("icsTtlMinutes", func(v int) { target.IcsTTLMinutes = v })
	decodeBool("roomsEnabled", func(v bool) { target.RoomsEnabled = v })
	decodeInt("roomTtlMinutes", func(v int) { target.RoomTTLMinutes = v })
	decodeString("publicBaseUrl", func(v string) { target.PublicBaseURL = v })
	decodeString("notice", func(v string) { target.Notice = v })
	decodeString("adminToken", func(v string) { target.AdminToken = v })
}

func sanitize(value Settings) Settings {
	if value.ShareTTLMinutes < 1 {
		value.ShareTTLMinutes = 1
	}
	if value.ShareTTLMinutes > 1440 {
		value.ShareTTLMinutes = 1440
	}
	if value.MaxCourses < 1 || value.MaxCourses > 500 {
		value.MaxCourses = 500
	}
	if value.CreatePerMinute < 1 {
		value.CreatePerMinute = 1
	}
	if value.ImportPerMinute < 1 {
		value.ImportPerMinute = 1
	}
	if value.IcsTTLMinutes < 1 {
		value.IcsTTLMinutes = 60
	}
	if value.IcsTTLMinutes > 1440 {
		value.IcsTTLMinutes = 1440
	}
	if value.RoomTTLMinutes < 15 {
		value.RoomTTLMinutes = 15
	}
	if value.RoomTTLMinutes > 1440 {
		value.RoomTTLMinutes = 1440
	}
	if normalized, err := NormalizePublicBaseURL(value.PublicBaseURL); err == nil {
		value.PublicBaseURL = normalized
	} else {
		value.PublicBaseURL = ""
	}
	return value
}

// NormalizePublicBaseURL 校验后台配置的公开访问基址。
// 允许 http/https 以及反代子路径（例如 https://cxk.njust.store/files），
// 拒绝查询串、片段和用户信息，并去掉末尾斜杠。
func NormalizePublicBaseURL(text string) (string, error) {
	text = strings.TrimSpace(text)
	if text == "" {
		return "", nil
	}
	if len(text) > 512 {
		return "", errors.New("公开访问基址过长")
	}
	parsed, err := url.Parse(text)
	if err != nil || parsed.Host == "" || (parsed.Scheme != "http" && parsed.Scheme != "https") {
		return "", errors.New("公开访问基址需要是 http:// 或 https:// 开头的完整地址")
	}
	if parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" {
		return "", errors.New("公开访问基址不支持用户信息、查询参数或片段")
	}
	return strings.TrimRight(parsed.String(), "/"), nil
}

// Snapshot 返回当前参数副本。
func (s *SettingsStore) Snapshot() Settings {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.data
}

// Update 接收一个修改函数并落盘。
func (s *SettingsStore) Update(mutate func(*Settings)) error {
	s.mu.Lock()
	next := s.data
	mutate(&next)
	next = sanitize(next)
	s.data = next
	s.mu.Unlock()
	return s.save()
}

func (s *SettingsStore) save() error {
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

func RandomToken(bytes int) (string, error) {
	buffer := make([]byte, bytes)
	if _, err := rand.Read(buffer); err != nil {
		return "", err
	}
	return hex.EncodeToString(buffer), nil
}
