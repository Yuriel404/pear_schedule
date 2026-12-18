// Package mentor 提供研究生导师信息：研究生院学院目录、导师名单/档案解析，
// 以及研究生门户「师生互选信息」。
//
// 名单与档案页位于 gsmis.njust.edu.cn，整站有瑞数动态防护：纯 HTTP 请求会得到
// 412 和一段混淆 JS，必须由浏览器内核执行挑战后才下发真实页面。因此本包把
// 「抓取」与「解析」分开：
//   - 学院目录（gs.njust.edu.cn/dsjs/list.htm）可以直接抓取；
//   - 名单/档案优先尝试直连，遇到防护时返回 ErrNeedsBrowser，并提示用户用浏览器
//     保存页面后通过 --html 交给解析器（解析器与 App 的 DOM 解析规则一致）。
package mentor

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	"golang.org/x/net/html"

	"njust-cli/internal/parse"
)

// DirectoryURL 是研究生院「导师介绍」学院目录页。
const DirectoryURL = "https://gs.njust.edu.cn/dsjs/list.htm"

// ErrNeedsBrowser 表示页面被瑞数动态防护拦截，纯 HTTP 无法读取。
var ErrNeedsBrowser = errors.New("该页面受动态防护保护，纯 HTTP 无法读取")

const defaultUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"

// College 是研究生院的一个学院（导师名单入口）。
type College struct {
	Yxsh        string `json:"yxsh,omitempty"`
	Name        string `json:"name"`
	Disciplines int    `json:"disciplines,omitempty"`
	Supervisors int    `json:"supervisors,omitempty"`
	URL         string `json:"url,omitempty"`
}

// Discipline 是名单页里的「院系 + 一级学科 + 导师列表」。
type Discipline struct {
	Department  string       `json:"department"`
	Discipline  string       `json:"discipline"`
	Supervisors []Supervisor `json:"supervisors"`
}

// Supervisor 是名单里的一个导师链接。
type Supervisor struct {
	Name     string `json:"name"`
	URL      string `json:"url,omitempty"`
	Key      string `json:"key,omitempty"`
	Doctoral bool   `json:"doctoral"`
}

// ProfileField 是档案页的一个「标签 / 取值」。
type ProfileField struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

// ProfileSection 是档案页的一组字段，caption 为加粗小标题（可能为空）。
type ProfileSection struct {
	Caption string         `json:"caption"`
	Fields  []ProfileField `json:"fields,omitempty"`
	Items   [][]string     `json:"items,omitempty"`
}

// SelectionEntry 是研究生门户「师生互选」表格的一行。
type SelectionEntry struct {
	Mentor       string `json:"mentor"`
	ResearchArea string `json:"researchArea"`
	Preference   string `json:"preference"`
	Accepted     string `json:"accepted"`
	FinalMentor  string `json:"finalMentor"`
	Arrangement  string `json:"arrangement"`
}

// Selection 是研究生的师生互选信息。
type Selection struct {
	Window  string           `json:"window"`
	Entries []SelectionEntry `json:"entries"`
}

func newHTTPClient() *http.Client {
	return &http.Client{Timeout: 25 * time.Second}
}

func fetch(ctx context.Context, rawURL, referer string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", defaultUA)
	req.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
	resp, err := newHTTPClient().Do(req)
	if err != nil {
		return nil, fmt.Errorf("请求失败：%w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 16<<20))
	if err != nil {
		return nil, fmt.Errorf("读取响应失败：%w", err)
	}
	if resp.StatusCode == http.StatusPreconditionFailed || resp.StatusCode == http.StatusAccepted ||
		resp.StatusCode == http.StatusNonAuthoritativeInfo {
		return nil, fmt.Errorf("%w（HTTP %d）", ErrNeedsBrowser, resp.StatusCode)
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("上游返回 HTTP %d", resp.StatusCode)
	}
	if looksLikeChallenge(body) {
		return nil, ErrNeedsBrowser
	}
	return body, nil
}

var challengeMarkers = []string{"FSSBBIl1UgzbN7NS", "$_ts", "瑞数", "dynamicChallenge", "window.gfInfo"}

func looksLikeChallenge(body []byte) bool {
	text := string(body)
	for _, marker := range challengeMarkers {
		if strings.Contains(text, marker) {
			return true
		}
	}
	return false
}

// FetchColleges 抓取并解析研究生院学院目录。
func FetchColleges(ctx context.Context) ([]College, error) {
	body, err := fetch(ctx, DirectoryURL, "")
	if err != nil {
		return nil, fmt.Errorf("抓取研究生院导师目录失败：%w", err)
	}
	colleges := ParseColleges(body, DirectoryURL)
	if len(colleges) == 0 {
		return nil, fmt.Errorf("导师目录页里没有解析到学院链接（页面结构可能变化）")
	}
	return colleges, nil
}

var collegeLinkRe = regexp.MustCompile(`DsDir_View\.aspx`)

// ParseColleges 从学院目录 HTML 中解析学院链接。
func ParseColleges(body []byte, pageURL string) []College {
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return nil
	}
	base, err := url.Parse(pageURL)
	if err != nil {
		base, _ = url.Parse(DirectoryURL)
	}
	seen := map[string]bool{}
	var colleges []College
	parse.EachNode(doc, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "a" {
			return
		}
		href := parse.Attr(n, "href")
		if !collegeLinkRe.MatchString(href) {
			return
		}
		name := cleanText(parse.Text(n))
		if name == "" {
			return
		}
		resolved := resolveURL(base, href)
		if resolved == "" || seen[resolved] {
			return
		}
		seen[resolved] = true
		colleges = append(colleges, College{Name: name, URL: resolved})
	})
	return colleges
}

func resolveURL(base *url.URL, href string) string {
	ref, err := url.Parse(strings.TrimSpace(href))
	if err != nil {
		return ""
	}
	resolved := base.ResolveReference(ref)
	if resolved.Scheme != "http" && resolved.Scheme != "https" {
		return ""
	}
	// 目录页写的是 http://gsmis...，该校系统同时监听 443，统一升级避免明文代理。
	if resolved.Scheme == "http" {
		resolved.Scheme = "https"
	}
	return resolved.String()
}

func cleanText(value string) string {
	value = strings.ReplaceAll(value, "\u00a0", " ")
	return strings.Join(strings.Fields(value), " ")
}
