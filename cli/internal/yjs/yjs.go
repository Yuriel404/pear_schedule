// Package yjs 是研究生门户（yjs.njust.edu.cn）的只读客户端。
//
// 登录后通过 ehall2 的 serviceShow 进入研究生服务，再从 leftmenu 里发现
// 「学期课表信息查询」「课程成绩信息查询」两个入口。页面是 ASP.NET WebForms，
// 学期切换靠 drpXq 下拉框回发。
package yjs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"

	"njust-cli/internal/mentor"
	"njust-cli/internal/model"
	"njust-cli/internal/parse"
	"njust-cli/internal/schedule"
	"njust-cli/internal/week"
)

var (
	ErrSessionExpired = errors.New("研究生门户会话已失效")
	ErrNotFound       = errors.New("研究生门户未提供该功能")
)

const (
	ServiceShowURL   = "https://ehall2.njust.edu.cn/serviceShow?isMobile=0&serviceId=854314156332171264"
	MenuBaseURL      = "https://yjs.njust.edu.cn/Gstudent/"
	LeftMenuURL      = "https://yjs.njust.edu.cn/Gstudent/leftmenu.aspx?UID="
	DefaultUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36 LiKeCheng/1.0"
)

// Client 是研究生门户客户端。
type Client struct {
	HTTP      *http.Client
	UA        string
	StudentID string
	CourseURL string
	ScoreURL  string
	MentorURL string
}

// New 用会话 CookieJar 创建客户端；调用 Discover 发现入口。
func New(jar http.CookieJar, studentID string) *Client {
	return &Client{
		HTTP:      &http.Client{Timeout: 30 * time.Second, Jar: jar},
		UA:        DefaultUserAgent,
		StudentID: strings.TrimSpace(studentID),
	}
}

func (c *Client) get(ctx context.Context, rawURL, referer string) ([]byte, string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, "", err
	}
	req.Header.Set("User-Agent", c.UA)
	req.Header.Set("Accept", "text/html,application/json,application/xhtml+xml,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, "", fmt.Errorf("访问研究生门户失败：%w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 16<<20))
	if err != nil {
		return nil, "", fmt.Errorf("读取研究生门户响应失败：%w", err)
	}
	if isLoginPage(body) {
		return nil, "", ErrSessionExpired
	}
	return body, resp.Request.URL.String(), nil
}

func (c *Client) postForm(ctx context.Context, rawURL string, form url.Values, referer string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, rawURL, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", c.UA)
	req.Header.Set("Accept", "text/html,application/xhtml+xml,*/*;q=0.8")
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Origin", "https://yjs.njust.edu.cn")
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, fmt.Errorf("提交研究生门户表单失败：%w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 16<<20))
	if err != nil {
		return nil, fmt.Errorf("读取研究生门户响应失败：%w", err)
	}
	if isLoginPage(body) {
		return nil, ErrSessionExpired
	}
	return body, nil
}

func isLoginPage(body []byte) bool {
	s := string(body)
	for _, marker := range []string{"authserver/login", "统一身份认证", "请先登录", "userType=out"} {
		if strings.Contains(s, marker) && !strings.Contains(s, "leftmenu") {
			// 课表页可能包含「统一身份认证」脚本字样；只在出现登录表单特征时判定。
			if strings.Contains(s, "pwdEncryptSalt") || strings.Contains(s, "authserver/login") || strings.Contains(s, "userType=out") {
				return true
			}
		}
	}
	return false
}

// Discover 通过 ehall2 服务授权进入研究生门户，并发现课表/成绩入口。
func (c *Client) Discover(ctx context.Context) error {
	raw := ServiceShowURL + "&_t=" + strconv.FormatInt(time.Now().UnixMilli(), 10)
	body, _, err := c.get(ctx, raw, "https://ids.njust.edu.cn/authserver/login?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin")
	if err != nil {
		return err
	}
	var grant struct {
		Data struct {
			GrantData []struct {
				ServiceURL string `json:"serviceUrl"`
			} `json:"grantData"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &grant); err != nil {
		return fmt.Errorf("研究生服务授权响应解析失败：%w", err)
	}
	if len(grant.Data.GrantData) == 0 || strings.TrimSpace(grant.Data.GrantData[0].ServiceURL) == "" {
		return fmt.Errorf("研究生服务授权失败（可能登录已失效）")
	}
	serviceURL := strings.ReplaceAll(grant.Data.GrantData[0].ServiceURL, "&amp;", "&")
	_, referer, err := c.get(ctx, serviceURL, ServiceShowURL)
	if err != nil {
		return fmt.Errorf("进入研究生门户失败：%w", err)
	}
	menu, _, err := c.get(ctx, LeftMenuURL+url.QueryEscape(c.StudentID), referer)
	if err != nil {
		return fmt.Errorf("读取研究生菜单失败：%w", err)
	}
	entries := parseMenuEntries(menu)
	c.CourseURL = entries["学期课表信息查询"]
	c.ScoreURL = entries["课程成绩信息查询"]
	c.MentorURL = entries["师生互选信息管理"]
	if c.CourseURL == "" {
		return fmt.Errorf("未找到研究生课表入口（leftmenu 页面结构可能变化）")
	}
	return nil
}

var menuItemRe = regexp.MustCompile(`name\s*:\s*'([^']*)'[^{}]*?url\s*:\s*'([^']*)'`)

func parseMenuEntries(menu []byte) map[string]string {
	base, _ := url.Parse(MenuBaseURL)
	out := map[string]string{}
	for _, m := range menuItemRe.FindAllSubmatch(menu, -1) {
		name := strings.TrimSpace(string(m[1]))
		raw := strings.TrimSpace(strings.ReplaceAll(string(m[2]), "&amp;", "&"))
		if name == "" || raw == "" {
			continue
		}
		ref, err := url.Parse(raw)
		if err != nil {
			continue
		}
		out[name] = base.ResolveReference(ref).String()
	}
	return out
}

// CanonicalTerm 把「2026-2027秋学期」转成 CLI 使用的「2026-2027-1」。
func CanonicalTerm(native string) string {
	native = strings.TrimSpace(native)
	re := regexp.MustCompile(`^(\d{4})-(\d{4})\s*(春|秋)`)
	m := re.FindStringSubmatch(native)
	if m == nil {
		return native
	}
	season := "2"
	if m[3] == "秋" {
		season = "1"
	}
	return m[1] + "-" + m[2] + "-" + season
}

// NativeTerm 把 CLI 学期（2026-2027-1）转成研究生门户的「2026-2027秋学期」。
func NativeTerm(canonical string) string {
	re := regexp.MustCompile(`^(\d{4})-(\d{4})-([12])$`)
	m := re.FindStringSubmatch(strings.TrimSpace(canonical))
	if m == nil {
		return ""
	}
	season := "春"
	if m[3] == "1" {
		season = "秋"
	}
	return m[1] + "-" + m[2] + season + "学期"
}

type semesterOption struct {
	Value    string
	Label    string
	Selected bool
}

func parseSemesterOptions(doc *html.Node) []semesterOption {
	selectNode := findByID(doc, "ctl00_contentParent_drpXq")
	if selectNode == nil {
		selectNode = findSelectByName(doc, "ctl00$contentParent$drpXq")
	}
	if selectNode == nil {
		return nil
	}
	var out []semesterOption
	parse.EachNode(selectNode, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "option" {
			return
		}
		label := strings.TrimSpace(parse.Text(n))
		if label == "" {
			return
		}
		_, selected := lookupAttr(n, "selected")
		out = append(out, semesterOption{Value: parse.Attr(n, "value"), Label: label, Selected: selected})
	})
	return out
}

// Terms 返回研究生门户的学期标签与当前选中学期。
func (c *Client) Terms(ctx context.Context) ([]string, string, error) {
	if c.CourseURL == "" {
		if err := c.Discover(ctx); err != nil {
			return nil, "", err
		}
	}
	body, _, err := c.get(ctx, c.CourseURL, c.CourseURL)
	if err != nil {
		return nil, "", err
	}
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return nil, "", err
	}
	options := parseSemesterOptions(doc)
	var labels []string
	current := ""
	for _, opt := range options {
		labels = append(labels, opt.Label)
		if opt.Selected {
			current = opt.Label
		}
	}
	if current == "" && len(labels) > 0 {
		current = labels[0]
	}
	return labels, current, nil
}

// FetchSchedule 抓取指定学期课表；semesterName 为空时用页面当前学期。
func (c *Client) FetchSchedule(ctx context.Context, semesterName string) (*model.Schedule, []string, error) {
	if c.CourseURL == "" {
		if err := c.Discover(ctx); err != nil {
			return nil, nil, err
		}
	}
	body, _, err := c.get(ctx, c.CourseURL, c.CourseURL)
	if err != nil {
		return nil, nil, err
	}
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return nil, nil, fmt.Errorf("研究生课表页解析失败：%w", err)
	}
	options := parseSemesterOptions(doc)
	selectedLabel, selectedValue := "", ""
	for _, opt := range options {
		if opt.Selected {
			selectedLabel, selectedValue = opt.Label, opt.Value
		}
	}
	want := strings.TrimSpace(semesterName)
	if want != "" && want != selectedLabel && want != selectedValue {
		value := ""
		for _, opt := range options {
			if opt.Label == want || opt.Value == want {
				value = opt.Value
				break
			}
		}
		if value == "" {
			return nil, nil, fmt.Errorf("研究生门户没有学期「%s」", want)
		}
		fields := buildSemesterPostFields(doc, value)
		body, err = c.postForm(ctx, c.CourseURL, fields, c.CourseURL)
		if err != nil {
			return nil, nil, err
		}
		doc, err = parse.ParseHTML(body)
		if err != nil {
			return nil, nil, fmt.Errorf("研究生课表页解析失败：%w", err)
		}
		options = parseSemesterOptions(doc)
		for _, opt := range options {
			if opt.Selected {
				selectedLabel, selectedValue = opt.Label, opt.Value
			}
		}
	}
	if selectedLabel == "" {
		selectedLabel = want
	}
	table := findByID(doc, "ctl00_contentParent_dgData")
	if table == nil {
		return nil, nil, fmt.Errorf("研究生课表页里没有课表表格（页面结构可能变化）")
	}
	courses, warnings := parseScheduleTable(table)
	s := model.NewSchedule()
	s.Term = CanonicalTerm(selectedLabel)
	s.SectionTimes = week.SectionTimes()
	s.Courses = courses
	s.Warnings = warnings
	s.Meta = map[string]string{"semesterName": selectedLabel, "portal": "graduate"}
	if calendarURL := extractCalendarURL(body); calendarURL != "" {
		s.Meta["calendarUrl"] = calendarURL
	}
	s.MaxWeek = 0
	for _, course := range s.Courses {
		for _, w := range course.Weeks {
			if w > s.MaxWeek {
				s.MaxWeek = w
			}
		}
	}
	if s.MaxWeek < 1 {
		s.MaxWeek = 20
	}
	schedule.AssignColors(s)
	return s, warnings, nil
}

func buildSemesterPostFields(doc *html.Node, semesterValue string) url.Values {
	fields := url.Values{}
	parse.EachNode(doc, func(n *html.Node) {
		if n.Type != html.ElementNode {
			return
		}
		if n.Data == "input" {
			name := parse.Attr(n, "name")
			if name == "" {
				return
			}
			switch strings.ToLower(parse.Attr(n, "type")) {
			case "submit", "button", "image", "reset", "file":
				return
			case "checkbox", "radio":
				if _, ok := lookupAttr(n, "checked"); ok {
					fields.Set(name, parse.Attr(n, "value"))
				}
			default:
				fields.Set(name, parse.Attr(n, "value"))
			}
		}
		if n.Data == "select" && parse.Attr(n, "name") == "ctl00$contentParent$drpXq" {
			fields.Set("ctl00$contentParent$drpXq", semesterValue)
		}
	})
	fields.Set("__EVENTTARGET", "ctl00$contentParent$drpXq")
	fields.Set("__EVENTARGUMENT", "")
	fields.Set("__LASTFOCUS", "")
	return fields
}

var entryRe = regexp.MustCompile(`^(.*?)｛(.*?)(?:\[教师:(.*?),地点:(.*?)\])?｝$`)

func parseScheduleTable(table *html.Node) ([]model.Course, []string) {
	rows := parse.TableRows(table)
	var courses []model.Course
	var warnings []string
	occupied := [7]int{}
	for _, row := range rows {
		cells := parse.RowCells(row)
		if len(cells) == 0 {
			continue
		}
		sectionIdx := -1
		for i, cell := range cells {
			if regexp.MustCompile(`^\d+$`).MatchString(strings.TrimSpace(parse.Text(cell))) {
				sectionIdx = i
				break
			}
		}
		if sectionIdx < 0 {
			continue
		}
		startSection, _ := strconv.Atoi(strings.TrimSpace(parse.Text(cells[sectionIdx])))
		startSection--
		if startSection < 0 {
			startSection = 0
		}
		dayCells := cells[sectionIdx+1:]
		day := 0
		for _, cell := range dayCells {
			for day < 7 && occupied[day] > 0 {
				occupied[day]--
				day++
			}
			if day >= 7 {
				break
			}
			span := 1
			if raw := parse.Attr(cell, "rowspan"); raw != "" {
				if n, err := strconv.Atoi(raw); err == nil && n > 0 {
					span = n
				}
			}
			text := normalizeText(parse.Text(cell))
			if text != "" {
				for _, part := range strings.Split(text, "；") {
					part = normalizeText(part)
					if part == "" {
						continue
					}
					course := model.Course{
						Source:       model.SourceRemote,
						DayIndex:     day,
						StartSection: startSection + 1,
						SectionCount: span,
						Location:     "未知",
						Teacher:      "未知",
					}
					if m := entryRe.FindStringSubmatch(part); m != nil {
						course.Title = normalizeText(m[1])
						if course.Title == "" {
							course.Title = "未命名课程"
						}
						course.Weeks = parseGraduateWeeks(m[2])
						if strings.TrimSpace(m[3]) != "" {
							course.Teacher = normalizeText(m[3])
						}
						if strings.TrimSpace(m[4]) != "" {
							course.Location = normalizeText(m[4])
						}
					} else {
						course.Title = part
						course.Weeks = nil
						course.WeeksUnconfirmed = true
					}
					courses = append(courses, course)
				}
			}
			if span > 1 {
				occupied[day] = span - 1
			}
			day++
		}
	}
	return courses, warnings
}

func parseGraduateWeeks(raw string) []int {
	text := normalizeText(raw)
	if text == "" || strings.Contains(text, "未知") {
		return nil
	}
	weeks := week.ExpandWeekExpression(text)
	if len(weeks) == 0 {
		return nil
	}
	return weeks
}

var calendarURLRe = regexp.MustCompile(`url:(/PublicPage/TermCalender\.aspx\?[^'"]+)`)

func extractCalendarURL(body []byte) string {
	m := calendarURLRe.FindSubmatch(body)
	if m == nil {
		return ""
	}
	raw := strings.ReplaceAll(string(m[1]), "&amp;", "&")
	// onclick 里的引号被转义成 &#39;，正则可能把后续参数一起带进来，这里截断。
	for _, cut := range []string{"&#39;", "&quot;", "'", "\""} {
		if idx := strings.Index(raw, cut); idx >= 0 {
			raw = raw[:idx]
		}
	}
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	return "https://yjs.njust.edu.cn" + raw
}

// FetchSemesterStart 从教学日历页解析第 1 周周一。
func (c *Client) FetchSemesterStart(ctx context.Context, calendarURL, semesterLabel string) (time.Time, bool, error) {
	if calendarURL == "" {
		return time.Time{}, false, nil
	}
	body, _, err := c.get(ctx, calendarURL, c.CourseURL)
	if err != nil {
		return time.Time{}, false, err
	}
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return time.Time{}, false, err
	}
	table := firstTable(doc)
	if table == nil {
		return time.Time{}, false, nil
	}
	rows := parse.TableRows(table)
	startYear := semesterStartYear(semesterLabel)
	for _, row := range rows {
		cells := parse.RowCells(row)
		if len(cells) < 8 {
			continue
		}
		label := strings.TrimSpace(parse.Text(cells[0]))
		if label != "一" {
			continue
		}
		text := normalizeText(parse.Text(cells[1]))
		m := regexp.MustCompile(`^(\d{1,2})\s*[（(]\s*(\d{1,2})\s*月\s*[）)]`).FindStringSubmatch(text)
		if m == nil {
			continue
		}
		day, _ := strconv.Atoi(m[1])
		month, _ := strconv.Atoi(m[2])
		year := startYear
		if startYear != 0 && month <= 2 && strings.Contains(semesterLabel, "秋") {
			year = startYear + 1
		}
		if year == 0 {
			now := time.Now().In(week.Shanghai)
			year = now.Year()
		}
		t := time.Date(year, time.Month(month), day, 0, 0, 0, 0, week.Shanghai)
		for t.Weekday() != time.Monday {
			t = t.AddDate(0, 0, -1)
		}
		return t, true, nil
	}
	return time.Time{}, false, nil
}

func semesterStartYear(label string) int {
	m := regexp.MustCompile(`^(\d{4})-(\d{4})`).FindStringSubmatch(label)
	if m == nil {
		return 0
	}
	first, _ := strconv.Atoi(m[1])
	second, _ := strconv.Atoi(m[2])
	if strings.Contains(label, "秋") {
		return first
	}
	return second
}

// FetchScores 抓取研究生成绩。
func (c *Client) FetchScores(ctx context.Context) ([]model.Score, error) {
	if c.ScoreURL == "" {
		if err := c.Discover(ctx); err != nil {
			return nil, err
		}
		if c.ScoreURL == "" {
			return nil, nil
		}
	}
	body, _, err := c.get(ctx, c.ScoreURL, c.ScoreURL)
	if err != nil {
		return nil, err
	}
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return nil, fmt.Errorf("研究生成绩页解析失败：%w", err)
	}
	table := findByID(doc, "ctl00_contentParent_dgData")
	if table == nil {
		return nil, nil
	}
	rows := parse.TableRows(table)
	var scores []model.Score
	for idx, row := range rows {
		if idx == 0 {
			continue
		}
		cells := parse.RowCells(row)
		if len(cells) < 12 {
			continue
		}
		text := func(i int) string {
			if i < len(cells) {
				return normalizeText(parse.Text(cells[i]))
			}
			return ""
		}
		score := model.Score{
			Course:     text(0),
			ScoreText:  text(7),
			CourseType: text(10),
			Term:       graduateScoreTerm(text(3)),
		}
		if v := text(2); v != "" {
			score.Credit, _ = strconv.ParseFloat(strings.ReplaceAll(v, ",", "."), 64)
		}
		if v, ok := parse.ParseScoreNumber(text(7)); ok {
			score.Score = &v
			passed := v >= 60
			score.Passed = &passed
		} else if parse.IsPassedText(text(7)) {
			passed := true
			score.Passed = &passed
		}
		if text(0) == "" {
			continue
		}
		scores = append(scores, score)
	}
	return scores, nil
}

func graduateScoreTerm(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "未分类学期"
	}
	if n, err := strconv.Atoi(raw); err == nil {
		return fmt.Sprintf("第 %d 学期", n)
	}
	return raw
}

func normalizeText(s string) string {
	s = strings.ReplaceAll(s, "\u00a0", " ")
	s = strings.ReplaceAll(s, "（", "(")
	s = strings.ReplaceAll(s, "）", ")")
	s = regexp.MustCompile(`\s+`).ReplaceAllString(s, " ")
	return strings.TrimSpace(s)
}

// ---- DOM 小工具 ----

func findByID(root *html.Node, id string) *html.Node { return parse.ByID(root, id) }

func firstTable(root *html.Node) *html.Node {
	var table *html.Node
	parse.EachNode(root, func(n *html.Node) {
		if table == nil && n.Type == html.ElementNode && n.Data == "table" {
			table = n
		}
	})
	return table
}

func findSelectByName(root *html.Node, name string) *html.Node {
	var out *html.Node
	parse.EachNode(root, func(n *html.Node) {
		if out == nil && n.Type == html.ElementNode && n.Data == "select" && parse.Attr(n, "name") == name {
			out = n
		}
	})
	return out
}

func lookupAttr(n *html.Node, key string) (string, bool) {
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return a.Val, true
		}
	}
	return "", false
}

// FetchMentorSelection 读取研究生门户「师生互选信息管理」。
func (c *Client) FetchMentorSelection(ctx context.Context) (mentor.Selection, error) {
	if c.MentorURL == "" {
		if err := c.Discover(ctx); err != nil {
			return mentor.Selection{}, err
		}
	}
	if c.MentorURL == "" {
		return mentor.Selection{}, fmt.Errorf("研究生门户没有「师生互选信息管理」入口")
	}
	body, _, err := c.get(ctx, c.MentorURL, c.MentorURL)
	if err != nil {
		return mentor.Selection{}, err
	}
	return mentor.ParseSelection(body)
}
