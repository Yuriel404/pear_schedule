package tui

import (
	"fmt"
	"regexp"
	"strings"
	"time"

	"github.com/charmbracelet/lipgloss"
	"github.com/mattn/go-runewidth"

	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/report"
	"njust-cli/internal/session"
	"njust-cli/internal/stats"
	"njust-cli/internal/ui"
	"njust-cli/internal/week"
)

var (
	titleStyle   = lipgloss.NewStyle().Bold(true).Foreground(lipgloss.Color("205"))
	dimStyle     = lipgloss.NewStyle().Foreground(lipgloss.Color("244"))
	activeTab    = lipgloss.NewStyle().Bold(true).Foreground(lipgloss.Color("230")).Background(lipgloss.Color("63")).Padding(0, 1)
	inactiveTab  = lipgloss.NewStyle().Foreground(lipgloss.Color("245")).Padding(0, 1)
	errStyle     = lipgloss.NewStyle().Foreground(lipgloss.Color("203"))
	okStyle      = lipgloss.NewStyle().Foreground(lipgloss.Color("114"))
	dividerStyle = lipgloss.NewStyle().Foreground(lipgloss.Color("238"))
)

// View 实现 tea.Model。
func (m *Model) View() string {
	if m.welcome {
		return m.welcomeView()
	}
	header := m.headerView()
	tabs := m.tabsView()
	divider := dividerStyle.Render(strings.Repeat("─", maxInt(10, m.width)))

	lines := m.pageLines()
	if m.pendingSingle != "" {
		lines = []string{
			"",
			"  账号已在其他设备登录（单处登录限制）。",
			"",
			"  按 y 继续登录（会踢掉其他设备），按 n 取消。",
		}
	} else if m.login != nil {
		lines = m.loginViewLines()
		m.offset = 0
	}
	content := m.renderContent(lines)
	footer := m.footerView()
	return strings.Join([]string{header, tabs, divider, content, divider, footer}, "\n")
}

func (m *Model) headerView() string {
	student := "未登录"
	term := "未设置学期"
	if m.opts.Config != nil {
		if m.opts.Config.StudentID != "" {
			student = m.opts.Config.StudentID
		}
		if m.opts.Config.Term != "" && m.term() == "" {
			term = m.opts.Config.Term
		}
	}
	if t := m.term(); t != "" {
		term = t
	}
	weekPart := ""
	if m.startKnown {
		weekPart = fmt.Sprintf("  第 %d 周", m.week)
	}
	left := titleStyle.Render("njust-cli") + dimStyle.Render("  南理工学生课表")
	right := fmt.Sprintf("学号 %s · %s%s", student, term, weekPart)
	if runewidth.StringWidth(right) > m.width-24 {
		right = "学号 " + student
	}
	gap := m.width - runewidth.StringWidth(stripANSI(left)) - runewidth.StringWidth(right)
	if gap < 1 {
		gap = 1
	}
	status := strings.Repeat(" ", gap) + right
	return left + status + "\n" + dimStyle.Render("tab/1-8 切换页面 · j/k 滚动 · [ ] 换周 · s 同步 · l 登录 · e 导出ICS · p 分享码 · q 退出")
}

func (m *Model) tabsView() string {
	var parts []string
	for i, title := range pageTitles {
		if Page(i) == m.page {
			parts = append(parts, activeTab.Render(fmt.Sprintf("%d %s", i+1, title)))
		} else {
			parts = append(parts, inactiveTab.Render(fmt.Sprintf("%d %s", i+1, title)))
		}
	}
	return truncateLine(strings.Join(parts, ""), m.width)
}

func (m *Model) footerView() string {
	var status string
	switch {
	case m.errText != "":
		status = errStyle.Render("✗ " + m.errText)
	case m.syncing:
		status = dimStyle.Render("同步中…")
	case m.status != "":
		status = okStyle.Render(m.status)
	default:
		status = dimStyle.Render("就绪")
	}
	plain := dimStyle.Render("提示：首次使用先按 l 登录；没有校园网时可先运行 njust-cli schedule import 导入课表")
	return status + "\n" + plain
}

func (m *Model) renderContent(lines []string) string {
	h := m.contentHeight()
	if m.offset > len(lines)-1 {
		m.offset = maxInt(0, len(lines)-h)
	}
	if m.offset < 0 {
		m.offset = 0
	}
	end := m.offset + h
	if end > len(lines) {
		end = len(lines)
	}
	var b strings.Builder
	for i := 0; i < h; i++ {
		if m.offset+i < len(lines) {
			b.WriteString(" ")
			b.WriteString(truncateLine(lines[m.offset+i], m.width-2))
		}
		b.WriteString("\n")
	}
	return strings.TrimRight(b.String(), "\n")
}

func (m *Model) pageLines() []string {
	switch m.page {
	case PageWeek:
		return m.weekLines()
	case PageCourses:
		return m.courseLines()
	case PageScores:
		return m.scoreLines()
	case PageExams:
		return m.examLines()
	case PageReport:
		return m.reportLines()
	case PageQuery:
		return m.queryLines()
	case PageLife:
		return m.lifeLines()
	default:
		return m.helpLines()
	}
}

func (m *Model) weekLines() []string {
	var lines []string
	if m.schedule == nil || len(m.schedule.Courses) == 0 {
		lines = append(lines, "", "  本地还没有课表。")
		if m.opts.Config != nil && m.opts.Config.StudentID != "" {
			lines = append(lines, "  按 s 从教务同步，或在终端运行：", "    njust-cli schedule import <课表导出.xls>")
		} else {
			lines = append(lines, "  按 l 登录后按 s 同步；也可以在终端运行：", "    njust-cli schedule import <课表导出.xls>")
		}
		return lines
	}
	if !m.startKnown {
		lines = append(lines, "  提示：缺少第 1 周周一，日期列为空。可在 CLI 用 --start-date 或 config set semesterStart 设置。", "")
	}
	lines = append(lines, strings.Split(strings.TrimRight(ui.RenderWeek(m.schedule, m.week, m.start), "\n"), "\n")...)
	return lines
}

func (m *Model) courseLines() []string {
	if m.schedule == nil || len(m.schedule.Courses) == 0 {
		return []string{"", "  还没有课程数据。"}
	}
	return strings.Split(strings.TrimRight(ui.RenderCourses(m.schedule.Courses, 0), "\n"), "\n")
}

func (m *Model) scoreLines() []string {
	if len(m.scores) == 0 {
		return []string{"", "  还没有成绩缓存。登录后按 s 同步。"}
	}
	merged := stats.MergeScores(m.scores)
	summary := stats.Summarize(merged)
	avg, gpa := "-", "-"
	if summary.AverageScore != nil {
		avg = fmt.Sprintf("%.1f", *summary.AverageScore)
	}
	if summary.GPA != nil {
		gpa = fmt.Sprintf("%.2f", *summary.GPA)
	}
	lines := []string{
		fmt.Sprintf("  课程 %d 门 · 总学分 %g · 均分 %s · GPA %s", summary.CourseCount, summary.TotalCredits, avg, gpa),
		"",
	}
	table := &out.Table{Headers: []string{"学期", "课程", "成绩", "学分", "性质"}}
	for _, s := range merged {
		credit := ""
		if s.Credit > 0 {
			credit = fmt.Sprintf("%g", s.Credit)
		}
		note := s.CourseType
		if s.Retake {
			note = strings.TrimSpace(note + "（重修）")
		}
		table.Rows = append(table.Rows, []string{s.Term, s.Course, s.ScoreText, credit, note})
	}
	return append(lines, strings.Split(strings.TrimRight(table.Render(), "\n"), "\n")...)
}

func (m *Model) examLines() []string {
	if len(m.exams) == 0 {
		return []string{"", "  暂无考试安排（可能尚未发布，或该学期没有考试）。"}
	}
	table := &out.Table{Headers: []string{"日期", "时间", "课程", "考场", "座位"}}
	for _, e := range m.exams {
		table.Rows = append(table.Rows, []string{e.Date, examClock(e), e.Course, e.Location, e.Seat})
	}
	return append([]string{""}, strings.Split(strings.TrimRight(table.Render(), "\n"), "\n")...)
}

func examClock(e model.Exam) string {
	if e.StartMin == nil || e.EndMin == nil {
		return e.TimeText
	}
	return fmt.Sprintf("%s-%s", week.FormatMinute(*e.StartMin), week.FormatMinute(*e.EndMin))
}

func (m *Model) reportLines() []string {
	if m.schedule == nil || len(m.schedule.Courses) == 0 {
		return []string{"", "  需要先有课表才能生成学期报告。"}
	}
	r := report.Build(m.schedule, report.Options{Catalog: report.LoadCatalog()})
	lines := []string{
		fmt.Sprintf("  %s   难度 %s（%s）  %d 分", r.Title, r.Grade, r.GradeAlias, r.Score),
		"  " + r.Comment,
		"",
	}
	table := &out.Table{Headers: []string{"维度", "数值", "等级", "星级"}}
	levelWords := []string{"无", "轻微", "明显", "重度"}
	for _, metric := range r.Metrics {
		level := ""
		if metric.Level >= 0 && metric.Level < len(levelWords) {
			level = levelWords[metric.Level]
		}
		table.Rows = append(table.Rows, []string{metric.Label, metric.Value + metric.Unit, level, stars(metric.Stars)})
	}
	lines = append(lines, strings.Split(strings.TrimRight(table.Render(), "\n"), "\n")...)
	if len(r.Badges) > 0 {
		lines = append(lines, "", " 徽章：")
		for _, b := range r.Badges {
			lines = append(lines, "  • "+b.Name+" —— "+b.Detail)
		}
	}
	if len(r.Facts) > 0 {
		lines = append(lines, "", " 数据：")
		for _, f := range r.Facts {
			line := "  • " + f.Label + "：" + f.Value
			if f.Note != "" {
				line += "（" + f.Note + "）"
			}
			lines = append(lines, line)
		}
	}
	return lines
}

func stars(n int) string {
	if n <= 0 {
		return ""
	}
	if n > 5 {
		n = 5
	}
	return strings.Repeat("★", n) + strings.Repeat("☆", 5-n)
}

func (m *Model) queryLines() []string {
	lines := []string{
		"",
		"  查询（按对应字母）：",
		"    t  教师课表      c  空闲教室      o  课程大纲      b  图书馆检索      m  导师信息",
	}
	if m.prompt != nil && (m.prompt.kind == "teacher" || m.prompt.kind == "outline" || m.prompt.kind == "library") {
		lines = append(lines, "", "  "+m.prompt.hint+"："+m.prompt.input.View(), "", "  Enter 查询 · Esc 取消")
	}
	if m.asyncPage == PageQuery {
		if m.asyncLoading {
			lines = append(lines, "", "  查询中…")
		}
		if m.asyncErr != "" {
			lines = append(lines, "", "  ✗ "+m.asyncErr)
		}
		if len(m.asyncLines) > 0 {
			lines = append(lines, "", "  "+strings.Join(m.asyncLines[0:1], ""))
			if len(m.asyncLines) > 1 {
				lines = append(lines, m.asyncLines[1:]...)
			}
		}
	}
	lines = append(lines, "", "  提示：教师/教室查询需要先登录；课程大纲登录后优先官方完整版，未登录读镜像；图书馆无需登录。")
	return lines
}

func (m *Model) lifeLines() []string {
	lines := []string{
		"",
		"  生活服务（只读，按对应字母）：",
		"    f  失物招领      x  实验任务      y  宿舍电费(yff)      c  一卡通余额",
	}
	if m.prompt != nil && m.prompt.kind == "yff" {
		lines = append(lines, "", "  "+m.prompt.hint+"："+m.prompt.input.View(), "", "  Enter 查询 · Esc 取消")
	}
	if m.asyncPage == PageLife {
		if m.asyncLoading {
			lines = append(lines, "", "  查询中…")
		}
		if m.asyncErr != "" {
			lines = append(lines, "", "  ✗ "+m.asyncErr)
		}
		if len(m.asyncLines) > 0 {
			lines = append(lines, "")
			lines = append(lines, m.asyncLines...)
		}
	}
	lines = append(lines, "", "  提示：失物招领/实验/一卡通需要登录；电费只需房号（如 10103）。")
	return lines
}

func (m *Model) helpLines() []string {
	lines := []string{"", " 快捷键：", "  tab / shift+tab  切换页面；1-8 直选页面", "  j/k 或 ↑/↓ 滚动；PgUp/PgDn 翻页", "  [ ] 切换周次；t 回到本周（课表页）", "  s 同步课表/考试/成绩；l 登录；r 重载本地缓存；w 欢迎页/校史", "  e 导出当前课表为 ICS；p 生成离线分享码；v 切换本地学期缓存", "  查询页：t 教师 / c 空闲教室 / o 大纲 / b 图书馆 / m 导师", "  生活页：f 失物招领 / x 实验任务 / y 电费 / c 一卡通", "  q 退出", ""}
	if m.opts.Config != nil {
		lines = append(lines,
			" 学号："+valueOr(m.opts.Config.StudentID, "（未登录）"),
			" 学期："+valueOr(m.term(), "（未设置）"),
			" 开学日期："+valueOr(formatDate(m.start, m.startKnown), "（未设置）"),
		)
	}
	if m.opts.Paths != nil {
		lines = append(lines, " 数据目录："+m.opts.Paths.Root)
		if sess, err := session.Load(m.opts.Paths.SessionPath()); err == nil && len(sess.Cookies) > 0 {
			lines = append(lines, fmt.Sprintf(" 登录会话：%d 个 Cookie（%s）", len(sess.Cookies), sess.SavedAt.Format("2006-01-02 15:04")))
		} else {
			lines = append(lines, " 登录会话：无")
		}
	}
	lines = append(lines, "", " 终端命令行等价用法：", "  njust-cli login / sync / schedule / schedule ics / score / report", "  njust-cli teacher <姓名> / classroom / outline <课程号>")
	return lines
}

func valueOr(value, fallback string) string {
	if strings.TrimSpace(value) == "" {
		return fallback
	}
	return value
}

func formatDate(t time.Time, ok bool) string {
	if !ok || t.IsZero() {
		return ""
	}
	return week.FormatDate(t)
}

func (m *Model) loginViewLines() []string {
	lines := []string{
		"",
		"  登录教务（统一身份认证）",
		"",
	}
	labels := []string{"学号：", "密码：", "验证码："}
	for i := range m.login.inputs {
		marker := "  "
		if i == m.login.focus {
			marker = "> "
		}
		line := "  " + marker + labels[i] + m.login.inputs[i].View()
		if i == loginFieldCaptcha && !m.login.captchaShown {
			line = "    " + labels[i] + "（如需要会提示）"
		}
		lines = append(lines, line)
	}
	if m.login.captchaShown {
		lines = append(lines, "", "  验证码图片："+m.login.captchaPath, "  打开图片后在上方输入验证码。")
	}
	lines = append(lines, "", "  Enter 提交 · Tab 切换 · Esc 取消")
	return lines
}

func truncateLine(s string, maxWidth int) string {
	if maxWidth <= 0 || runewidth.StringWidth(s) <= maxWidth {
		return s
	}
	var b strings.Builder
	width := 0
	for _, r := range s {
		w := runewidth.RuneWidth(r)
		if width+w > maxWidth-1 {
			break
		}
		b.WriteRune(r)
		width += w
	}
	b.WriteString("…")
	return b.String()
}

var ansiRe = regexp.MustCompile(`\x1b\[[0-9;?]*[A-Za-z]`)

func stripANSI(s string) string { return ansiRe.ReplaceAllString(s, "") }
