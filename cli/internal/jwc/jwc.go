// Package jwc 是本科教务系统（bkjw.njust.edu.cn）的 Go 客户端。
package jwc

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"strings"
	"time"

	"golang.org/x/net/publicsuffix"

	"njust-cli/internal/model"
	"njust-cli/internal/parse"
	"njust-cli/internal/schedule"
	"njust-cli/internal/week"
)

// 错误分类。
var (
	ErrSessionExpired = errors.New("教务会话已失效")
	ErrUpstream       = errors.New("教务系统返回错误页")
	ErrGraduate       = errors.New("研究生账号暂不支持此功能")
)

const (
	BaseURL       = "https://bkjw.njust.edu.cn"
	SchedulePage  = BaseURL + "/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL"
	SchedulePrint = BaseURL + "/njlgdx/xskb/xskb_print.do"
	ExamListURL   = BaseURL + "/njlgdx/xsks/xsksap_list"
	ScoreListURL  = BaseURL + "/njlgdx/kscj/cjcx_list"
	JxzlURL       = BaseURL + "/njlgdx/jxzl/jxzl_query?Ves632DSdyV=NEW_XSD_WDZM"
	DefaultUA     = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36 LiKeCheng/1.0"
)

// Client 是教务客户端（自动跟随重定向，共享 CookieJar）。
type Client struct {
	HTTP *http.Client
	UA   string
}

// New 用给定 CookieJar 创建客户端。
func New(jar http.CookieJar) *Client {
	if jar == nil {
		jar, _ = cookiejar.New(&cookiejar.Options{PublicSuffixList: publicsuffix.List})
	}
	return &Client{
		HTTP: &http.Client{Timeout: 30 * time.Second, Jar: jar},
		UA:   DefaultUA,
	}
}

func (c *Client) do(ctx context.Context, req *http.Request) ([]byte, error) {
	req.Header.Set("User-Agent", c.UA)
	req.Header.Set("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8")
	req.Header.Set("Accept-Language", "zh-CN,zh;q=0.9")
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return nil, fmt.Errorf("请求教务失败：%w", err)
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, 16<<20))
	if err != nil {
		return nil, fmt.Errorf("读取教务响应失败：%w", err)
	}
	if err := checkSession(data); err != nil {
		return nil, err
	}
	return data, nil
}

func (c *Client) get(ctx context.Context, rawURL, referer string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
	return c.do(ctx, req)
}

func (c *Client) postForm(ctx context.Context, rawURL string, form url.Values, referer string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, rawURL, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	if referer != "" {
		req.Header.Set("Referer", referer)
	}
	return c.do(ctx, req)
}

func checkSession(body []byte) error {
	s := string(body)
	for _, marker := range []string{"pwdEncryptSalt", "authserver/login", "请先登录系统", "登录个人中心", "Verifyservlet", "verifycode.servlet"} {
		if strings.Contains(s, marker) {
			return ErrSessionExpired
		}
	}
	if strings.Contains(s, "errorTips502") || (strings.Contains(s, "出错啦") && strings.Contains(s, "系统开小差")) {
		return ErrUpstream
	}
	return nil
}

// Terms 返回学期列表与当前学期。
func (c *Client) Terms(ctx context.Context) ([]model.Term, string, error) {
	page, err := c.get(ctx, SchedulePage, "")
	if err != nil {
		return nil, "", err
	}
	terms, current, err := parse.ParseSemesterOptions(page)
	if err != nil {
		return nil, "", fmt.Errorf("解析学期列表失败：%w", err)
	}
	return terms, current, nil
}

// schedulePage 拉取指定学期的课表页 HTML；term 为空时用教务当前学期。
func (c *Client) schedulePage(ctx context.Context, term string) ([]byte, string, error) {
	page, err := c.get(ctx, SchedulePage, "")
	if err != nil {
		return nil, "", err
	}
	if term == "" {
		_, current, err := parse.ParseSemesterOptions(page)
		if err != nil {
			return nil, "", fmt.Errorf("解析当前学期失败：%w", err)
		}
		return page, current, nil
	}
	// 切换学期：带上整页表单字段 POST，zc 固定空。
	fields, err := parse.ParseFormValues(page)
	if err != nil {
		return nil, "", fmt.Errorf("解析课表页表单失败：%w", err)
	}
	fields.Set("xnxq01id", term)
	fields.Set("zc", "")
	target := SchedulePage + "?xnxq01id=" + url.QueryEscape(term)
	page, err = c.postForm(ctx, target, fields, SchedulePage)
	if err != nil {
		return nil, "", err
	}
	return page, term, nil
}

// FetchSchedule 抓取课表：打印导出 xls 为主，课表页网格/列表补节次。
func (c *Client) FetchSchedule(ctx context.Context, term string) (*model.Schedule, []string, error) {
	page, effectiveTerm, err := c.schedulePage(ctx, term)
	if err != nil {
		return nil, nil, err
	}
	var warnings []string
	var s *model.Schedule
	printForm := url.Values{"xnxq01id": {effectiveTerm}, "zc": {""}}
	printBody, printErr := c.postForm(ctx, SchedulePrint+"?xnxq01id="+url.QueryEscape(effectiveTerm), printForm, SchedulePage)
	if printErr == nil && isOLE2(printBody) {
		xlsData, err := parse.ParseScheduleXLS(printBody)
		if err == nil {
			s, warnings, err = schedule.MergeXLSHTML(xlsData, page)
			if err != nil {
				return nil, nil, fmt.Errorf("融合课表失败：%w", err)
			}
		} else {
			warnings = append(warnings, "打印导出解析失败，已回退到课表页："+err.Error())
		}
	} else if printErr != nil && !errors.Is(printErr, ErrSessionExpired) {
		warnings = append(warnings, "打印导出请求失败，已回退到课表页："+printErr.Error())
	}
	if s == nil {
		var err error
		s, warnings, err = schedule.FromHTML(page)
		if err != nil {
			if isLoginPage(page) {
				return nil, nil, ErrSessionExpired
			}
			return nil, nil, fmt.Errorf("课表页解析失败：%w", err)
		}
	}
	s.Term = effectiveTerm
	if start, ok, _ := c.SemesterStart(ctx, effectiveTerm); ok {
		s.SemesterStart = week.FormatDate(start)
	}
	return s, warnings, nil
}

// SemesterStart 从教学周历页解析第 1 周周一。
// 只有页面确实切换到了请求的学期才返回日期；历史学期不在周历下拉框里时返回 ok=false，
// 避免把当前学期的开学日期误当成历史学期的。
func (c *Client) SemesterStart(ctx context.Context, term string) (time.Time, bool, error) {
	page, err := c.get(ctx, JxzlURL, "")
	if err != nil {
		return time.Time{}, false, err
	}
	terms, current, termErr := parse.ParseSemesterOptions(page)
	if termErr != nil {
		// 页面没有学期下拉框时，只能相信当前页面。
		if term != "" && current != "" && current != term {
			return time.Time{}, false, nil
		}
		start, ok := parse.ParseSemesterStart(page, term)
		return start, ok, nil
	}
	if term == "" || current == term {
		start, ok := parse.ParseSemesterStart(page, term)
		return start, ok, nil
	}
	// 需要切换学期；下拉框里没有这个学期就无法可靠取得历史开学日期。
	found := false
	for _, t := range terms {
		if t.ID == term {
			found = true
			break
		}
	}
	if !found {
		return time.Time{}, false, nil
	}
	fields, err := parse.ParseFormValues(page)
	if err != nil {
		return time.Time{}, false, nil
	}
	fields.Set("xnxq01id", term)
	page, err = c.postForm(ctx, JxzlURL+"?xnxq01id="+url.QueryEscape(term), fields, JxzlURL)
	if err != nil {
		return time.Time{}, false, err
	}
	if _, switched, err := parse.ParseSemesterOptions(page); err == nil && switched != term {
		return time.Time{}, false, nil
	}
	start, ok := parse.ParseSemesterStart(page, term)
	return start, ok, nil
}

// FetchExams 抓取考试安排。
func (c *Client) FetchExams(ctx context.Context, term string) ([]model.Exam, error) {
	if term == "" {
		_, current, err := c.Terms(ctx)
		if err != nil {
			return nil, err
		}
		term = current
	}
	form := url.Values{"xnxqid": {term}}
	page, err := c.postForm(ctx, ExamListURL, form, ExamListURL)
	if err != nil {
		return nil, err
	}
	exams, err := parse.ParseExamsHTML(page, term)
	if err != nil {
		return nil, err
	}
	return exams, nil
}

// FetchScores 抓取全部成绩（含补考/重修记录）。
func (c *Client) FetchScores(ctx context.Context) ([]model.Score, error) {
	form := url.Values{"xsfs": {"all"}}
	page, err := c.postForm(ctx, ScoreListURL, form, ScoreListURL)
	if err != nil {
		return nil, err
	}
	return parse.ParseScoresHTML(page)
}

func isOLE2(data []byte) bool {
	return len(data) >= 8 && data[0] == 0xD0 && data[1] == 0xCF && data[2] == 0x11 && data[3] == 0xE0 &&
		data[4] == 0xA1 && data[5] == 0xB1 && data[6] == 0x1A && data[7] == 0xE1
}

func isLoginPage(data []byte) bool {
	return checkSession(data) == ErrSessionExpired
}
