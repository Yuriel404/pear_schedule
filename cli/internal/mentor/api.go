package mentor

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
)

// APIBase 是 App 最新版使用的导师信息镜像（静态 JSON，无鉴权）。
const APIBase = "https://njust-supervisor.njust.store"

// Index 是 data/index.json：学院目录 + 全部导师扁平索引。
type Index struct {
	GeneratedAt string    `json:"generatedAt"`
	Colleges    []College `json:"colleges"`
	People      []Person  `json:"people"`
}

// Person 是扁平索引里的一位导师。
type Person struct {
	Name       string `json:"name"`
	Yxsh       string `json:"yxsh"`
	College    string `json:"college"`
	Discipline string `json:"discipline"`
	Doctoral   bool   `json:"doctoral"`
	URL        string `json:"url"`
	Key        string `json:"key,omitempty"`
}

// Roster 是 data/roster/{yxsh}.json。
type Roster struct {
	FetchedAt   string       `json:"fetchedAt"`
	Yxsh        string       `json:"yxsh"`
	Name        string       `json:"name"`
	Disciplines []Discipline `json:"disciplines"`
	SourceURL   string       `json:"sourceUrl"`
}

// Profile 是 data/profile/{key}.json；同时兼容档案页 HTML 解析结果。
type Profile struct {
	FetchedAt  string           `json:"fetchedAt,omitempty"`
	Name       string           `json:"name"`
	Yxsh       string           `json:"yxsh,omitempty"`
	College    string           `json:"college,omitempty"`
	Discipline string           `json:"discipline,omitempty"`
	Doctoral   bool             `json:"doctoral,omitempty"`
	Sections   []ProfileSection `json:"sections"`
	UpdatedAt  string           `json:"updatedAt,omitempty"`
	PhotoURL   string           `json:"photoUrl,omitempty"`
	SourceURL  string           `json:"sourceUrl,omitempty"`
}

var apiHTTP = &http.Client{Timeout: 20 * time.Second}

func apiGet(ctx context.Context, path string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, APIBase+path, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", defaultUA)
	req.Header.Set("Accept", "application/json")
	resp, err := apiHTTP.Do(req)
	if err != nil {
		return nil, fmt.Errorf("请求导师接口失败：%w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 32<<20))
	if err != nil {
		return nil, fmt.Errorf("读取导师接口失败：%w", err)
	}
	if resp.StatusCode == http.StatusNotFound {
		return nil, fmt.Errorf("导师接口没有该资源（HTTP 404）")
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("导师接口返回 HTTP %d", resp.StatusCode)
	}
	return body, nil
}

// FetchIndex 读取总索引（学院目录 + 全部导师）。
func FetchIndex(ctx context.Context) (*Index, error) {
	body, err := apiGet(ctx, "/data/index.json")
	if err != nil {
		return nil, err
	}
	return ParseIndex(body)
}

// ParseIndex 解析 data/index.json。
func ParseIndex(body []byte) (*Index, error) {
	var index Index
	if err := json.Unmarshal(body, &index); err != nil {
		return nil, fmt.Errorf("导师索引 JSON 解析失败：%w", err)
	}
	if len(index.Colleges) == 0 && len(index.People) == 0 {
		return nil, fmt.Errorf("导师索引为空（接口结构可能变化）")
	}
	return &index, nil
}

// FetchRoster 读取一个学院的名单 JSON。
func FetchRoster(ctx context.Context, yxsh string) (*Roster, error) {
	yxsh = strings.TrimSpace(yxsh)
	if yxsh == "" {
		return nil, fmt.Errorf("缺少学院编号")
	}
	body, err := apiGet(ctx, "/data/roster/"+url.PathEscape(yxsh)+".json")
	if err != nil {
		return nil, err
	}
	var roster Roster
	if err := json.Unmarshal(body, &roster); err != nil {
		return nil, fmt.Errorf("导师名单 JSON 解析失败：%w", err)
	}
	if len(roster.Disciplines) == 0 {
		return nil, fmt.Errorf("学院 %s 的名单为空", yxsh)
	}
	return &roster, nil
}

// FetchProfile 读取一位导师的档案 JSON。
func FetchProfile(ctx context.Context, key string) (*Profile, error) {
	key = strings.TrimSpace(key)
	if key == "" {
		return nil, fmt.Errorf("缺少导师档案 key")
	}
	body, err := apiGet(ctx, "/data/profile/"+url.PathEscape(key)+".json")
	if err != nil {
		return nil, err
	}
	var profile Profile
	if err := json.Unmarshal(body, &profile); err != nil {
		return nil, fmt.Errorf("导师档案 JSON 解析失败：%w", err)
	}
	if profile.Name == "" && len(profile.Sections) == 0 {
		return nil, fmt.Errorf("导师档案为空（key=%s）", key)
	}
	return &profile, nil
}

// FindCollege 在索引里按学院编号或名称查找学院。
func FindCollege(index *Index, target string) (College, bool) {
	target = strings.TrimSpace(target)
	if index == nil || target == "" {
		return College{}, false
	}
	for _, college := range index.Colleges {
		if college.Yxsh == target {
			return college, true
		}
	}
	for _, college := range index.Colleges {
		if college.Name == target {
			return college, true
		}
	}
	for _, college := range index.Colleges {
		if strings.Contains(college.Name, target) || strings.Contains(target, college.Name) {
			return college, true
		}
	}
	return College{}, false
}

// FindPeople 在扁平索引里按姓名查找导师：先精确，再包含。
func FindPeople(index *Index, name string) []Person {
	name = strings.TrimSpace(name)
	if index == nil || name == "" {
		return nil
	}
	var exact []Person
	var fuzzy []Person
	for _, person := range index.People {
		if person.Name == name {
			exact = append(exact, person)
		} else if strings.Contains(person.Name, name) {
			fuzzy = append(fuzzy, person)
		}
	}
	if len(exact) > 0 {
		return exact
	}
	return fuzzy
}

var profileKeyRe = regexp.MustCompile(`^[0-9a-fA-F]{20,64}$`)

// LooksLikeProfileKey 判断字符串是否像档案 key（SHA-1 十六进制）。
func LooksLikeProfileKey(value string) bool {
	return profileKeyRe.MatchString(strings.TrimSpace(value))
}

// ProfileKeyFromURL 从档案地址里提取 key 参数。
func ProfileKeyFromURL(raw string) string {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil {
		return ""
	}
	key := strings.TrimSpace(u.Query().Get("key"))
	if key != "" {
		return key
	}
	// 兼容 /data/profile/{key}.json 与 /data/profile/{key}
	path := strings.TrimPrefix(u.Path, "/")
	path = strings.TrimPrefix(path, "data/profile/")
	path = strings.TrimSuffix(path, ".json")
	if LooksLikeProfileKey(path) {
		return path
	}
	return ""
}

// ProfilePageURL 返回 App 网页版档案地址。
func ProfilePageURL(key string) string {
	return APIBase + "/data/profile.html?key=" + url.QueryEscape(key)
}
