// Package tui 提供 njust-cli 的全屏交互界面（bubbletea）。
package tui

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/auth"
	"njust-cli/internal/history"
	"njust-cli/internal/jwc"
	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/store"
	"njust-cli/internal/week"
)

// Page 是 TUI 的页面。
type Page int

const (
	PageWeek Page = iota
	PageCourses
	PageScores
	PageExams
	PageReport
	PageQuery
	PageLife
	PageHelp
	pageCount
)

var pageTitles = []string{"课表", "课程", "成绩", "考试", "报告", "查询", "生活", "帮助"}

// Options 是启动参数。
type Options struct {
	Paths     *store.Paths
	Config    *store.Config
	Week      int
	Welcome   bool   // 启动时显示欢迎页（含校史）
	Term      string // 指定学期缓存；为空时优先配置里的学期
	StartDate string // 第 1 周周一，覆盖本地配置
}

// Model 是 TUI 状态。
type Model struct {
	opts Options

	schedule *model.Schedule
	scores   []model.Score
	exams    []model.Exam

	page   Page
	week   int
	offset int

	width  int
	height int

	start      time.Time
	startKnown bool

	syncing bool
	status  string
	errText string

	login         *loginState
	authClient    *auth.Client
	pendingSingle string

	// 查询/生活页的异步结果与输入。
	terms        []string
	prompt       *inputPrompt
	asyncPage    Page
	asyncLines   []string
	asyncErr     string
	asyncLoading bool

	// 欢迎页（校史）。
	welcome        bool
	historyEvents  []history.Event
	historyLoading bool
	historyErr     string
}

// New 创建 TUI 模型并载入本地缓存。
func New(opts Options) *Model {
	// 内容渲染复用 ui/out 的纯文本；TUI 自己的样式由 lipgloss 负责，避免 ANSI 嵌套。
	out.NoColor = true
	m := &Model{opts: opts, width: 120, height: 36}
	if opts.Week > 0 {
		m.week = opts.Week
	}
	m.welcome = opts.Welcome
	m.historyLoading = opts.Welcome
	m.reload()
	return m
}

// Init 实现 tea.Model。
func (m *Model) Init() tea.Cmd {
	if m.welcome {
		return m.fetchHistory()
	}
	return nil
}

// Reload 从本地缓存重新载入课表/成绩/考试，并重算当前周。
func (m *Model) reload() {
	m.schedule = nil
	m.scores = nil
	m.exams = nil
	if m.opts.Paths != nil {
		term := strings.TrimSpace(m.opts.Term)
		if term == "" && m.opts.Config != nil {
			term = m.opts.Config.Term
		}
		if s, err := m.opts.Paths.LoadSchedule(term); err == nil {
			m.schedule = s
		} else if s, err := m.opts.Paths.LoadSchedule(""); err == nil {
			m.schedule = s
		}
		if scores, err := m.opts.Paths.LoadScores(); err == nil {
			m.scores = scores
		}
		if exams, err := m.opts.Paths.LoadExams(""); err == nil {
			m.exams = exams
		}
		if terms, err := m.opts.Paths.ListScheduleTerms(); err == nil {
			m.terms = terms
		}
	}
	m.resolveStart()
	if m.week < 1 {
		m.week = m.currentWeek()
	}
	if max := m.maxWeek(); m.week > max {
		m.week = max
	}
	m.clampOffset()
}

func (m *Model) term() string {
	if m.schedule != nil && m.schedule.Term != "" {
		return m.schedule.Term
	}
	if m.opts.Config != nil {
		return m.opts.Config.Term
	}
	return ""
}

func (m *Model) resolveStart() {
	candidates := []string{m.opts.StartDate}
	if m.schedule != nil {
		candidates = append(candidates, m.schedule.SemesterStart)
	}
	if m.opts.Config != nil && (m.schedule == nil || m.schedule.Term == "" || m.opts.Config.Term == m.schedule.Term) {
		candidates = append(candidates, m.opts.Config.SemesterStart)
	}
	for _, raw := range candidates {
		if strings.TrimSpace(raw) == "" {
			continue
		}
		if t, err := week.ParseDate(raw); err == nil {
			m.start, m.startKnown = t, true
			return
		}
	}
	if m.opts.Paths != nil {
		if catalog, err := m.opts.Paths.LoadSemesterDates(); err == nil && catalog != nil {
			if t, ok := week.FindSemesterStart(catalog, m.term()); ok {
				m.start, m.startKnown = t, true
				return
			}
		}
	}
	m.start, m.startKnown = time.Time{}, false
}

func (m *Model) currentWeek() int {
	if !m.startKnown {
		return 1
	}
	w := week.WeekForDate(m.start, time.Now().In(week.Shanghai))
	if w < 1 {
		return 1
	}
	return w
}

func (m *Model) maxWeek() int {
	max := 0
	if m.schedule != nil {
		if m.schedule.MaxWeek > max {
			max = m.schedule.MaxWeek
		}
		for _, c := range m.schedule.Courses {
			for _, w := range c.Weeks {
				if w > max {
					max = w
				}
			}
		}
	}
	if max < 1 {
		max = 25
	}
	return max
}

func (m *Model) clampOffset() {
	lines := m.pageLines()
	height := m.contentHeight()
	maxOffset := len(lines) - height
	if maxOffset < 0 {
		maxOffset = 0
	}
	if m.offset > maxOffset {
		m.offset = maxOffset
	}
	if m.offset < 0 {
		m.offset = 0
	}
}

// Update 实现 tea.Model。
func (m *Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width, m.height = msg.Width, msg.Height
		m.clampOffset()
		return m, nil

	case loginAttemptMsg:
		return m.handleLoginResult(msg)
	case singleSessionMsg:
		return m.handleSingleResult(msg)
	case syncDoneMsg:
		return m.handleSyncDone(msg)
	case asyncDoneMsg:
		return m.handleAsyncDone(msg)
	case historyMsg:
		return m.handleHistory(msg)

	case tea.KeyMsg:
		if m.welcome {
			return m.updateWelcome(msg)
		}
		if m.pendingSingle != "" {
			switch strings.ToLower(msg.String()) {
			case "y":
				html := m.pendingSingle
				m.pendingSingle = ""
				m.status = "正在继续登录…"
				client := m.authClient
				if client == nil {
					m.errText = "登录客户端丢失，请按 esc 后重试"
					return m, nil
				}
				return m, func() tea.Msg {
					ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
					defer cancel()
					res, err := client.ContinueSingleSession(ctx, html)
					return singleSessionMsg{result: res, err: err}
				}
			case "n", "esc":
				m.pendingSingle = ""
				m.status = "已取消登录"
			}
			return m, nil
		}
		if m.login != nil {
			return m.updateLogin(msg)
		}
		if m.prompt != nil {
			return m.updatePrompt(msg)
		}
		return m.handleKey(msg)
	}
	return m, nil
}

func (m *Model) handleKey(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch msg.String() {
	case "w":
		return m.openWelcome()
	case "q", "ctrl+c":
		return m, tea.Quit
	case "tab":
		m.page = (m.page + 1) % pageCount
		m.offset = 0
		return m, nil
	case "shift+tab":
		m.page = (m.page + pageCount - 1) % pageCount
		m.offset = 0
		return m, nil
	case "1", "2", "3", "4", "5", "6", "7", "8":
		m.page = Page(msg.String()[0] - '1')
		m.offset = 0
		return m, nil
	case "r":
		m.reload()
		m.status = "已重新读取本地缓存"
		return m, nil
	case "s":
		return m.startSync()
	case "l":
		return m.startLogin()
	case "e":
		return m.exportICS()
	case "p":
		return m.shareSnapshot()
	case "v":
		return m.cycleTerm()
	case "?":
		m.page = PageHelp
		m.offset = 0
		return m, nil
	case "up", "k":
		m.scrollBy(-1)
	case "down", "j":
		m.scrollBy(1)
	case "pgup":
		m.scrollBy(-m.contentHeight())
	case "pgdown":
		m.scrollBy(m.contentHeight())
	case "home":
		m.offset = 0
	case "end":
		m.clampOffset()
		lines := m.pageLines()
		m.offset = maxInt(0, len(lines)-m.contentHeight())
	}
	switch m.page {
	case PageQuery:
		return m.handleQueryKey(msg)
	case PageLife:
		return m.handleLifeKey(msg)
	case PageWeek:
		switch msg.String() {
		case "[":
			if m.week > 1 {
				m.week--
				m.offset = 0
			}
		case "]":
			if m.week < m.maxWeek() {
				m.week++
				m.offset = 0
			}
		case "t":
			m.week = m.currentWeek()
			m.offset = 0
		}
	}
	return m, nil
}

func (m *Model) scrollBy(delta int) {
	m.offset += delta
	m.clampOffset()
}

func maxInt(a, b int) int {
	if a > b {
		return a
	}
	return b
}

func (m *Model) contentHeight() int {
	h := m.height - 7 // 标题(2) + 页签(1) + 2 条分隔线 + 页脚(2)
	if h < 5 {
		h = 5
	}
	return h
}

// ---- 同步 ----

type syncDoneMsg struct {
	schedule      *model.Schedule
	exams         []model.Exam
	scores        []model.Score
	term          string
	semesterStart string
	warnings      []string
	err           error
}

func (m *Model) startSync() (tea.Model, tea.Cmd) {
	if m.syncing {
		return m, nil
	}
	if m.opts.Paths == nil || m.opts.Config == nil {
		m.errText = "配置未初始化"
		return m, nil
	}
	if m.opts.Config.Graduate {
		return m.startGraduateSync()
	}
	sess, err := session.Load(m.opts.Paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		m.errText = "还没有登录：按 l 登录，或先运行 njust-cli schedule import 导入课表"
		return m, nil
	}
	jar, err := sess.Jar()
	if err != nil {
		m.errText = "恢复登录会话失败：" + err.Error()
		return m, nil
	}
	paths := m.opts.Paths
	m.syncing = true
	m.errText = ""
	m.status = "正在从教务同步…"
	return m, func() tea.Msg {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
		defer cancel()
		client := jwc.New(jar)
		_, current, err := client.Terms(ctx)
		if err != nil {
			return syncDoneMsg{err: err}
		}
		term := current
		s, warnings, err := client.FetchSchedule(ctx, term)
		if err != nil {
			return syncDoneMsg{err: err}
		}
		s.Term = term
		if err := paths.SaveSchedule(s); err != nil {
			warnings = append(warnings, "保存课表失败："+err.Error())
		}
		var exams []model.Exam
		if fetched, err := client.FetchExams(ctx, term); err == nil {
			exams = fetched
			_ = paths.SaveExams(term, exams)
		} else {
			warnings = append(warnings, "考试抓取失败："+err.Error())
		}
		var scores []model.Score
		if fetched, err := client.FetchScores(ctx); err == nil {
			scores = fetched
			_ = paths.SaveScores(scores)
		} else {
			warnings = append(warnings, "成绩抓取失败："+err.Error())
		}
		if start, ok, _ := client.SemesterStart(ctx, term); ok {
			s.SemesterStart = week.FormatDate(start)
			_ = paths.SaveSemesterStart(term, s.SemesterStart)
		}
		return syncDoneMsg{schedule: s, exams: exams, scores: scores, term: term, semesterStart: s.SemesterStart, warnings: warnings}
	}
}

func (m *Model) handleSyncDone(msg syncDoneMsg) (tea.Model, tea.Cmd) {
	m.syncing = false
	if msg.err != nil {
		m.errText = syncErrorText(msg.err)
		m.status = ""
		return m, nil
	}
	if msg.schedule != nil {
		m.schedule = msg.schedule
	}
	m.exams = msg.exams
	m.scores = msg.scores
	if m.opts.Config != nil {
		m.opts.Config.Term = msg.term
		if msg.semesterStart != "" {
			m.opts.Config.SemesterStart = msg.semesterStart
		}
		_ = m.opts.Paths.SaveConfig(m.opts.Config)
	}
	m.resolveStart()
	if m.week < 1 || m.week > m.maxWeek() {
		m.week = m.currentWeek()
	}
	m.status = fmt.Sprintf("✓ 已同步 %s（%d 门课 / %d 场考试 / %d 条成绩）", msg.term, countCourses(m.schedule), len(msg.exams), len(msg.scores))
	if len(msg.warnings) > 0 {
		m.status += " · " + msg.warnings[0]
	}
	m.errText = ""
	m.clampOffset()
	return m, nil
}

func syncErrorText(err error) string {
	switch {
	case errors.Is(err, jwc.ErrSessionExpired):
		return "登录已失效：按 l 重新登录"
	case errors.Is(err, jwc.ErrUpstream):
		return "教务系统繁忙或维护中，请稍后再试"
	}
	return "同步失败：" + err.Error()
}

func countCourses(s *model.Schedule) int {
	if s == nil {
		return 0
	}
	return len(s.Courses)
}

// SetPage 按名称切换页面，供 --dump/测试使用。
func (m *Model) SetPage(name string) bool {
	switch strings.ToLower(strings.TrimSpace(name)) {
	case "week", "课表", "":
		m.page = PageWeek
	case "courses", "course", "课程":
		m.page = PageCourses
	case "scores", "score", "成绩":
		m.page = PageScores
	case "exams", "exam", "考试":
		m.page = PageExams
	case "report", "报告":
		m.page = PageReport
	case "query", "查询":
		m.page = PageQuery
	case "life", "生活":
		m.page = PageLife
	case "help", "帮助":
		m.page = PageHelp
	default:
		return false
	}
	m.offset = 0
	m.clampOffset()
	return true
}

// Dump 渲染一帧纯文本界面，供无 TTY 环境/测试使用。
func (m *Model) Dump(width, height int) string {
	if width > 0 {
		m.width = width
	}
	if height > 0 {
		m.height = height
	}
	m.clampOffset()
	return stripANSI(m.View())
}
