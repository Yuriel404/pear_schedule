// Package session 负责登录会话 Cookie 的持久化与恢复。
package session

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"os"
	"path/filepath"
	"time"

	"golang.org/x/net/publicsuffix"
)

// Cookie 是可持久化的 Cookie。
type Cookie struct {
	Name     string    `json:"name"`
	Value    string    `json:"value"`
	Domain   string    `json:"domain"`
	Path     string    `json:"path"`
	Expires  time.Time `json:"expires,omitempty"`
	Secure   bool      `json:"secure,omitempty"`
	HTTPOnly bool      `json:"httpOnly,omitempty"`
}

// Data 是会话文件内容。
type Data struct {
	StudentID string    `json:"studentId,omitempty"`
	SavedAt   time.Time `json:"savedAt"`
	Cookies   []Cookie  `json:"cookies"`
}

// Load 读取会话文件；不存在时返回空会话。
func Load(path string) (*Data, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return &Data{}, nil
		}
		return nil, fmt.Errorf("读取会话失败：%w", err)
	}
	var out Data
	if err := json.Unmarshal(data, &out); err != nil {
		return nil, fmt.Errorf("会话文件格式错误：%w", err)
	}
	return &out, nil
}

// Save 写入会话文件（0600，原子替换）。
func Save(path string, data *Data) error {
	if data == nil {
		return nil
	}
	data.SavedAt = time.Now()
	payload, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return err
	}
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return fmt.Errorf("创建会话目录失败：%w", err)
	}
	tmp, err := os.CreateTemp(dir, ".session-*.tmp")
	if err != nil {
		return fmt.Errorf("创建会话临时文件失败：%w", err)
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	if err := tmp.Chmod(0o600); err != nil {
		tmp.Close()
		return fmt.Errorf("设置会话文件权限失败：%w", err)
	}
	if _, err := tmp.Write(append(payload, '\n')); err != nil {
		tmp.Close()
		return fmt.Errorf("写入会话失败：%w", err)
	}
	if err := tmp.Sync(); err != nil {
		tmp.Close()
		return fmt.Errorf("同步会话文件失败：%w", err)
	}
	if err := tmp.Close(); err != nil {
		return fmt.Errorf("关闭会话文件失败：%w", err)
	}
	// Windows 上目标文件被杀毒软件短暂占用时 Rename 可能失败，重试一次。
	if err := os.Rename(tmpName, path); err != nil {
		time.Sleep(200 * time.Millisecond)
		if err2 := os.Rename(tmpName, path); err2 != nil {
			// 最后尝试直接覆盖写（文件已存在且不可替换时）。
			if writeErr := os.WriteFile(path, append(payload, '\n'), 0o600); writeErr != nil {
				return fmt.Errorf("保存会话失败：%w", err2)
			}
		}
	}
	return nil
}

// Clear 删除会话文件。
func Clear(path string) error {
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	return nil
}

// Jar 把持久化 Cookie 放进新的 CookieJar。
func (d *Data) Jar() (http.CookieJar, error) {
	jar, err := cookiejar.New(&cookiejar.Options{PublicSuffixList: publicsuffix.List})
	if err != nil {
		return nil, err
	}
	byURL := map[string][]*http.Cookie{}
	for _, c := range d.Cookies {
		host := c.Domain
		scheme := "https"
		if host == "" {
			continue
		}
		u := &url.URL{Scheme: scheme, Host: host, Path: "/"}
		byURL[u.String()] = append(byURL[u.String()], &http.Cookie{
			Name: c.Name, Value: c.Value, Domain: c.Domain, Path: c.Path,
			Expires: c.Expires, Secure: c.Secure, HttpOnly: c.HTTPOnly,
		})
	}
	for raw, cookies := range byURL {
		u, err := url.Parse(raw)
		if err != nil {
			continue
		}
		jar.SetCookies(u, cookies)
	}
	return jar, nil
}

// KnownHosts 是可能出现会话 Cookie 的主机/路径，用于从 jar 中回捞 Cookie。
// 路径要覆盖实际业务目录，否则 path=/njlgdx 这类 Cookie 取不到。
var KnownHosts = []string{
	"https://ids.njust.edu.cn/authserver/",
	"https://bkjw.njust.edu.cn/njlgdx/",
	"https://bkjw.njust.edu.cn/",
	"https://ehall.njust.edu.cn/publicappnew/",
	"https://ehall.njust.edu.cn/",
	"https://ehall2.njust.edu.cn/",
	"https://yjs.njust.edu.cn/Gstudent/",
	"https://webvpn.njust.edu.cn/",
	"https://error.njust.edu.cn/",
}

// FromJar 从 CookieJar 回捞已知主机的 Cookie。
func FromJar(jar http.CookieJar) *Data {
	out := &Data{}
	seen := map[string]bool{}
	for _, raw := range KnownHosts {
		u, err := url.Parse(raw)
		if err != nil {
			continue
		}
		for _, c := range jar.Cookies(u) {
			domain := c.Domain
			if domain == "" {
				// 标准库对 host-only Cookie 返回空 Domain，这里补上主机名。
				domain = u.Host
			}
			key := c.Name + "|" + domain + "|" + c.Path
			if seen[key] {
				continue
			}
			seen[key] = true
			out.Cookies = append(out.Cookies, Cookie{
				Name: c.Name, Value: c.Value, Domain: domain, Path: c.Path,
				Expires: c.Expires, Secure: c.Secure, HTTPOnly: c.HttpOnly,
			})
		}
	}
	return out
}
