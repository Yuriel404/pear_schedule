// Package store 负责 CLI 的本地目录、配置与课表缓存。
package store

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"njust-cli/internal/model"
)

// Config 是 CLI 的持久化配置（不含密码）。
type Config struct {
	StudentID      string `json:"studentId,omitempty"`
	Graduate       bool   `json:"graduate,omitempty"`
	Term           string `json:"term,omitempty"`
	SemesterStart  string `json:"semesterStart,omitempty"`
	ShareBaseURL   string `json:"shareBaseUrl,omitempty"`
	NetworkChannel string `json:"networkChannel,omitempty"` // direct|webvpn
	UpdatedAt      string `json:"updatedAt,omitempty"`
}

// Paths 是 CLI 的数据目录。
type Paths struct {
	Root string
}

// New 返回数据目录（可用 NJUST_CLI_HOME 覆盖）。
func New() (*Paths, error) {
	root := os.Getenv("NJUST_CLI_HOME")
	if root == "" {
		base, err := os.UserConfigDir()
		if err != nil {
			base = "."
		}
		root = filepath.Join(base, "njust-cli")
	}
	if err := os.MkdirAll(root, 0o700); err != nil {
		return nil, fmt.Errorf("无法创建配置目录 %s：%w", root, err)
	}
	return &Paths{Root: root}, nil
}

func (p *Paths) ConfigPath() string  { return filepath.Join(p.Root, "config.json") }
func (p *Paths) SessionPath() string { return filepath.Join(p.Root, "session.json") }
func (p *Paths) CacheDir() string    { return filepath.Join(p.Root, "cache") }

// SchedulePath 返回某学期课表缓存路径。
func (p *Paths) SchedulePath(term string) string {
	if term == "" {
		term = "latest"
	}
	return filepath.Join(p.CacheDir(), "schedule-"+safeName(term)+".json")
}

func safeName(s string) string {
	out := make([]rune, 0, len(s))
	for _, r := range s {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9', r == '-', r == '_':
			out = append(out, r)
		default:
			out = append(out, '_')
		}
	}
	return string(out)
}

// LoadConfig 读取配置；不存在时返回空配置（不报错）。
func (p *Paths) LoadConfig() (*Config, error) {
	data, err := os.ReadFile(p.ConfigPath())
	if err != nil {
		if os.IsNotExist(err) {
			return &Config{}, nil
		}
		return nil, fmt.Errorf("读取配置失败：%w", err)
	}
	var cfg Config
	if err := json.Unmarshal(data, &cfg); err != nil {
		return nil, fmt.Errorf("配置文件格式错误：%w", err)
	}
	return &cfg, nil
}

// SaveConfig 原子写入配置。
func (p *Paths) SaveConfig(cfg *Config) error {
	cfg.UpdatedAt = time.Now().In(time.FixedZone("CST", 8*3600)).Format(time.RFC3339)
	return writeJSONAtomic(p.ConfigPath(), cfg, 0o600)
}

// SaveSchedule 原子写入课表缓存。
func (p *Paths) SaveSchedule(s *model.Schedule) error {
	if s.Term == "" {
		return fmt.Errorf("课表缺少学期，无法保存")
	}
	if err := os.MkdirAll(p.CacheDir(), 0o700); err != nil {
		return err
	}
	return writeJSONAtomic(p.SchedulePath(s.Term), s, 0o600)
}

// LoadSchedule 读取指定学期的课表缓存；term 为空时读取最近一份。
func (p *Paths) LoadSchedule(term string) (*model.Schedule, error) {
	if term == "" {
		entries, err := os.ReadDir(p.CacheDir())
		if err != nil || len(entries) == 0 {
			return nil, fmt.Errorf("本地还没有课表缓存，先运行「njust-cli schedule sync」或「njust-cli schedule import」")
		}
		var newest os.DirEntry
		var newestTime time.Time
		for _, e := range entries {
			info, err := e.Info()
			if err != nil {
				continue
			}
			if info.ModTime().After(newestTime) {
				newest, newestTime = e, info.ModTime()
			}
		}
		if newest == nil {
			return nil, fmt.Errorf("本地还没有课表缓存")
		}
		term = ""
		path := filepath.Join(p.CacheDir(), newest.Name())
		return readSchedule(path)
	}
	path := p.SchedulePath(term)
	if _, err := os.Stat(path); err != nil {
		return nil, fmt.Errorf("没有 %s 学期的课表缓存，先同步或导入", term)
	}
	return readSchedule(path)
}

func readSchedule(path string) (*model.Schedule, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("读取课表缓存失败：%w", err)
	}
	var s model.Schedule
	if err := json.Unmarshal(data, &s); err != nil {
		return nil, fmt.Errorf("课表缓存格式错误：%w", err)
	}
	return &s, nil
}

// LoadSemesterDates 读取本地缓存的云端校历（可选）。
func (p *Paths) LoadSemesterDates() (*model.SemesterDates, error) {
	data, err := os.ReadFile(filepath.Join(p.Root, "semester_dates.json"))
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var out model.SemesterDates
	if err := json.Unmarshal(data, &out); err != nil {
		return nil, err
	}
	return &out, nil
}

// SaveSemesterDates 写入云端校历缓存。
func (p *Paths) SaveSemesterDates(data *model.SemesterDates) error {
	return writeJSONAtomic(filepath.Join(p.Root, "semester_dates.json"), data, 0o600)
}

func writeJSONAtomic(path string, v any, perm os.FileMode) error {
	data, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	data = append(data, '\n')
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, ".tmp-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	if err := tmp.Chmod(perm); err != nil {
		tmp.Close()
		return err
	}
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmpName, path)
}
