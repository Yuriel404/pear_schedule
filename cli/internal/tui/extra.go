package tui

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/charmbracelet/bubbles/textinput"
	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/campus"
	"njust-cli/internal/ics"
	"njust-cli/internal/jwc"
	"njust-cli/internal/mentor"
	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/parse"
	"njust-cli/internal/session"
	"njust-cli/internal/snapshot"
	"njust-cli/internal/store"
	"njust-cli/internal/week"
	"njust-cli/internal/yjs"
)

// inputPrompt 是查询页/生活页里的单行输入。
type inputPrompt struct {
	kind  string
	hint  string
	input textinput.Model
}

var promptHints = map[string]string{
	"teacher": "教师姓名（支持部分匹配）",
	"outline": "课程编号，如 11123301",
	"library": "检索关键词，如 高等数学",
	"yff":     "宿舍房号，如 10103",
}

type asyncDoneMsg struct {
	page  Page
	kind  string
	lines []string
	err   error
}

func (m *Model) openPrompt(kind string) (tea.Model, tea.Cmd) {
	input := textinput.New()
	input.Placeholder = promptHints[kind]
	input.Width = 40
	input.CharLimit = 64
	input.Focus()
	m.prompt = &inputPrompt{kind: kind, hint: promptHints[kind], input: input}
	m.asyncErr = ""
	m.status = "输入后回车；Esc 取消"
	return m, textinput.Blink
}

func (m *Model) updatePrompt(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	if m.prompt == nil {
		return m, nil
	}
	switch msg.String() {
	case "esc":
		m.prompt = nil
		m.status = "已取消输入"
		return m, nil
	case "enter":
		value := strings.TrimSpace(m.prompt.input.Value())
		if value == "" {
			m.asyncErr = "输入不能为空"
			return m, nil
		}
		kind := m.prompt.kind
		m.prompt = nil
		m.asyncPage = m.page
		m.asyncLoading = true
		m.asyncErr = ""
		m.asyncLines = nil
		m.offset = 0
		return m, m.runAsync(kind, value)
	}
	var cmd tea.Cmd
	m.prompt.input, cmd = m.prompt.input.Update(msg)
	return m, cmd
}

func (m *Model) handleAsyncDone(msg asyncDoneMsg) (tea.Model, tea.Cmd) {
	m.asyncLoading = false
	m.asyncPage = msg.page
	m.asyncLines = msg.lines
	m.asyncErr = ""
	if msg.err != nil {
		m.asyncErr = msg.err.Error()
	}
	m.offset = 0
	return m, nil
}

func (m *Model) handleQueryKey(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch msg.String() {
	case "t":
		return m.openPrompt("teacher")
	case "c":
		return m.runNow(PageQuery, "classroom", "")
	case "o":
		return m.openPrompt("outline")
	case "b":
		return m.openPrompt("library")
	case "m":
		return m.runNow(PageQuery, "mentor", "")
	}
	return m, nil
}

func (m *Model) handleLifeKey(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch msg.String() {
	case "f":
		return m.runNow(PageLife, "lostfound", "")
	case "x":
		return m.runNow(PageLife, "experiment", "")
	case "y":
		return m.openPrompt("yff")
	case "c":
		return m.runNow(PageLife, "ecard", "")
	}
	return m, nil
}

func (m *Model) runNow(page Page, kind, value string) (tea.Model, tea.Cmd) {
	m.asyncPage = page
	m.asyncLoading = true
	m.asyncErr = ""
	m.asyncLines = nil
	m.status = "查询中…"
	return m, m.runAsync(kind, value)
}

// startGraduateSync 同步研究生门户的课表与成绩。
func (m *Model) startGraduateSync() (tea.Model, tea.Cmd) {
	if m.opts.Paths == nil || m.opts.Config == nil {
		m.errText = "配置未初始化"
		return m, nil
	}
	sess, err := session.Load(m.opts.Paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		m.errText = "还没有登录：按 l 登录"
		return m, nil
	}
	jar, err := sess.Jar()
	if err != nil {
		m.errText = "恢复登录会话失败：" + err.Error()
		return m, nil
	}
	paths := m.opts.Paths
	studentID := m.opts.Config.StudentID
	m.syncing = true
	m.errText = ""
	m.status = "正在从研究生门户同步…"
	return m, func() tea.Msg {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
		defer cancel()
		client := yjs.New(jar, studentID)
		if err := client.Discover(ctx); err != nil {
			return syncDoneMsg{err: err}
		}
		_, current, err := client.Terms(ctx)
		if err != nil {
			return syncDoneMsg{err: err}
		}
		native := current
		s, warnings, err := client.FetchSchedule(ctx, native)
		if err != nil {
			return syncDoneMsg{err: err}
		}
		if calendarURL := s.Meta["calendarUrl"]; calendarURL != "" {
			if start, ok, err := client.FetchSemesterStart(ctx, calendarURL, s.Meta["semesterName"]); err == nil && ok {
				s.SemesterStart = week.FormatDate(start)
				_ = paths.SaveSemesterStart(s.Term, s.SemesterStart)
			}
		}
		if err := paths.SaveSchedule(s); err != nil {
			warnings = append(warnings, "保存课表失败："+err.Error())
		}
		var scores []model.Score
		if fetched, err := client.FetchScores(ctx); err == nil {
			scores = fetched
			_ = paths.SaveScores(scores)
		} else {
			warnings = append(warnings, "成绩抓取失败："+err.Error())
		}
		return syncDoneMsg{schedule: s, scores: scores, term: s.Term, semesterStart: s.SemesterStart, warnings: warnings}
	}
}

func (m *Model) runAsync(kind, value string) tea.Cmd {
	page := m.asyncPage
	paths := m.opts.Paths
	config := m.opts.Config
	term := m.term()
	weekNo := m.currentWeek()
	now := time.Now().In(week.Shanghai)
	weekday := int(now.Weekday())
	if weekday == 0 {
		weekday = 7
	}
	studentID := ""
	if config != nil {
		studentID = config.StudentID
	}
	return func() tea.Msg {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		var lines []string
		var err error
		if m.opts.Config != nil && m.opts.Config.Graduate && (kind == "teacher" || kind == "classroom") {
			return asyncDoneMsg{page: page, kind: kind, err: fmt.Errorf("研究生账号暂不支持教师/教室查询")}
		}
		switch kind {
		case "teacher":
			lines, err = queryTeacher(ctx, paths, term, value)
		case "classroom":
			lines, err = queryClassroom(ctx, paths, term, weekNo, weekday)
		case "outline":
			lines, err = queryOutline(ctx, paths, value)
		case "library":
			lines, err = queryLibrary(ctx, value)
		case "mentor":
			lines, err = queryMentor(ctx, paths, config)
		case "lostfound":
			lines, err = queryLostFound(ctx, paths, studentID)
		case "experiment":
			lines, err = queryExperiment(ctx, paths)
		case "yff":
			lines, err = queryYFF(ctx, value)
		case "ecard":
			lines, err = queryEcard(ctx, paths)
		default:
			err = fmt.Errorf("未知操作：%s", kind)
		}
		return asyncDoneMsg{page: page, kind: kind, lines: lines, err: err}
	}
}

func openSession(paths *store.Paths) (*session.Data, error) {
	sess, err := session.Load(paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		return nil, fmt.Errorf("还没有登录：按 l 登录后再查询")
	}
	return sess, nil
}

func tableLines(t *out.Table) []string {
	return strings.Split(strings.TrimRight(t.Render(), "\n"), "\n")
}

func queryTeacher(ctx context.Context, paths *store.Paths, term, keyword string) ([]string, error) {
	sess, err := openSession(paths)
	if err != nil {
		return nil, err
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, err
	}
	client := jwc.New(jar)
	teachers, _, err := client.TeacherDirectory(ctx)
	if err != nil {
		return nil, fmt.Errorf("读取教师目录失败：%w", err)
	}
	var matched []parseTeacherRef
	for _, t := range teachers {
		if strings.Contains(t.Name, keyword) || (len(keyword) >= 8 && strings.Contains(t.ID, keyword)) {
			matched = append(matched, parseTeacherRef{ID: t.ID, Name: t.Name, Department: t.Department})
		}
	}
	if len(matched) == 0 {
		return nil, fmt.Errorf("没有找到姓名包含「%s」的教师", keyword)
	}
	if len(matched) > 1 {
		table := &out.Table{Headers: []string{"姓名", "院系", "教师ID"}}
		for i, t := range matched {
			if i >= 30 {
				break
			}
			table.Rows = append(table.Rows, []string{t.Name, t.Department, t.ID})
		}
		return append([]string{fmt.Sprintf("匹配到 %d 位教师，请输入更精确的姓名：", len(matched)), ""}, tableLines(table)...), nil
	}
	teacher := matched[0]
	courses, err := client.TeacherSchedule(ctx, teacher.ID, term)
	if err != nil {
		return nil, fmt.Errorf("查询教师课表失败：%w", err)
	}
	lines := []string{fmt.Sprintf("%s 的课表（%s）共 %d 条", teacher.Name, term, len(courses)), ""}
	table := &out.Table{Headers: []string{"星期", "节次", "课程", "班级/分组", "地点", "周次"}}
	for _, c := range courses {
		day := "?"
		if c.DayIndex >= 0 && c.DayIndex < 7 {
			day = week.WeekdayNames[c.DayIndex]
		}
		table.Rows = append(table.Rows, []string{
			day, fmt.Sprintf("%d-%d", c.StartSection, c.StartSection+c.SectionCount-1),
			c.CourseName, c.GroupName, c.Location, week.FormatWeeks(c.Weeks),
		})
	}
	return append(lines, tableLines(table)...), nil
}

type parseTeacherRef struct {
	ID, Name, Department string
}

func queryClassroom(ctx context.Context, paths *store.Paths, term string, weekNo, weekday int) ([]string, error) {
	sess, err := openSession(paths)
	if err != nil {
		return nil, err
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, err
	}
	rooms, err := jwc.New(jar).FreeClassrooms(ctx, "01", term, weekNo, weekday)
	if err != nil {
		return nil, fmt.Errorf("查询空闲教室失败：%w", err)
	}
	dayName := week.WeekdayNames[(weekday+6)%7]
	lines := []string{fmt.Sprintf("第 %d 周 %s 空闲教室（共 %d 间）", weekNo, dayName, len(rooms)), ""}
	table := &out.Table{Headers: []string{"教室", "容量", "已借", "空闲节次"}}
	for _, room := range rooms {
		table.Rows = append(table.Rows, []string{room.Room, fmt.Sprintf("%d", room.Capacity), fmt.Sprintf("%d", room.Borrowed), strings.Join(room.FreeSections, "、")})
	}
	return append(lines, tableLines(table)...), nil
}

func queryOutline(ctx context.Context, paths *store.Paths, code string) ([]string, error) {
	code = strings.TrimSpace(code)
	// 有登录态时优先读官方完整版；失败再回退镜像。
	if paths != nil {
		if sess, err := openSession(paths); err == nil {
			if jar, err := sess.Jar(); err == nil {
				if official, err := jwc.New(jar).OfficialOutline(ctx, code); err == nil {
					return officialOutlineLines(official), nil
				}
			}
		}
	}
	outline, err := jwc.New(nil).CourseOutlineMirror(ctx, code)
	if err != nil {
		return nil, fmt.Errorf("查询课程大纲失败：%w", err)
	}
	lines := []string{
		fmt.Sprintf("%s（%s）  学分 %s  学时 %s", outline.Name, outline.Code, outline.Credit, outline.TotalHours),
		fmt.Sprintf("类别：%s  单位：%s", outline.Category, outline.Department),
		"",
	}
	if len(outline.Chapters) > 0 {
		table := &out.Table{Headers: []string{"序号", "标题", "学时"}}
		for _, ch := range outline.Chapters {
			table.Rows = append(table.Rows, []string{ch.No, ch.Title, ch.Hours["total"]})
		}
		lines = append(lines, tableLines(table)...)
	}
	return lines, nil
}

func queryLibrary(ctx context.Context, keyword string) ([]string, error) {
	books, total, err := campus.NewLibraryService().Search(ctx, keyword, "", 1)
	if err != nil {
		return nil, fmt.Errorf("图书馆检索失败：%w", err)
	}
	lines := []string{fmt.Sprintf("共 %d 条结果，显示前 %d 条：", total, len(books)), ""}
	table := &out.Table{Headers: []string{"题名", "责任者", "出版社", "年份", "索书号", "可借"}}
	for _, b := range books {
		table.Rows = append(table.Rows, []string{b.Title, b.Author, b.Publisher, b.PubYear, b.CallNo, fmt.Sprintf("%d", b.Copies)})
	}
	return append(lines, tableLines(table)...), nil
}

func queryLostFound(ctx context.Context, paths *store.Paths, studentID string) ([]string, error) {
	sess, err := openSession(paths)
	if err != nil {
		return nil, err
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, err
	}
	service := campus.NewLostFoundService()
	if err := service.AutoLogin(ctx, jar, studentID); err != nil {
		return nil, fmt.Errorf("进入 ehall 失败：%w", err)
	}
	items, total, err := service.List(ctx, "zl", "all", 1, 10)
	if err != nil {
		return nil, fmt.Errorf("查询失物招领失败：%w", err)
	}
	lines := []string{fmt.Sprintf("失物招领共 %d 条，显示前 %d 条：", total, len(items)), ""}
	table := &out.Table{Headers: []string{"标题", "类型", "发布时间", "地点"}}
	for _, item := range items {
		table.Rows = append(table.Rows, []string{item.Title, item.Category, item.PublishTime, item.Place})
	}
	return append(lines, tableLines(table)...), nil
}

func queryExperiment(ctx context.Context, paths *store.Paths) ([]string, error) {
	sess, err := openSession(paths)
	if err != nil {
		return nil, err
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, err
	}
	service := campus.NewExperimentService()
	if err := service.AutoLogin(ctx, jar); err != nil {
		return nil, fmt.Errorf("进入实验教学系统失败：%w", err)
	}
	tasks, err := service.List(ctx)
	if err != nil {
		return nil, fmt.Errorf("查询实验任务失败：%w", err)
	}
	if len(tasks) == 0 {
		return []string{"本学期没有实验任务。"}, nil
	}
	table := &out.Table{Headers: []string{"日期", "课程", "实验", "地点", "教师", "截止"}}
	for _, task := range tasks {
		table.Rows = append(table.Rows, []string{task.Date, task.CourseName, task.Name, task.Location, task.Teacher, task.Deadline})
	}
	return tableLines(table), nil
}

func queryYFF(ctx context.Context, roomNo string) ([]string, error) {
	service := campus.NewYFFService()
	token, err := service.Login(ctx, roomNo)
	if err != nil {
		if err == campus.ErrRoomNotFound {
			return nil, fmt.Errorf("没有查到宿舍 %s，请确认楼栋+房号", roomNo)
		}
		return nil, fmt.Errorf("电费查询失败：%w", err)
	}
	home, err := service.Home(ctx, token)
	if err != nil {
		return nil, fmt.Errorf("查询电费失败：%w", err)
	}
	month := time.Now().In(week.Shanghai).Format("2006-01")
	points, total, err := service.Energy(ctx, token, home.OwnerDtsID, month, 1)
	if err != nil {
		return nil, fmt.Errorf("查询用能失败：%w", err)
	}
	lines := []string{
		fmt.Sprintf("宿舍 %s  %s", home.RoomNo, home.StatusName),
		fmt.Sprintf("余额：%.2f 度   昨日用电：%.2f 度", home.Balance, home.YesterdayUse),
		fmt.Sprintf("%s 用电合计约 %d 度（%d 个数据点）", month, total, len(points)),
	}
	return lines, nil
}

func queryEcard(ctx context.Context, paths *store.Paths) ([]string, error) {
	sess, err := openSession(paths)
	if err != nil {
		return nil, err
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, err
	}
	service := campus.NewEcardService()
	if err := service.AutoLogin(ctx, jar); err != nil {
		return nil, fmt.Errorf("进入一卡通失败：%w", err)
	}
	balance, err := service.Balance(ctx, service.Token(), 181)
	if err != nil {
		return nil, fmt.Errorf("查询电费失败：%w", err)
	}
	return []string{fmt.Sprintf("房间：%s", balance.Room), fmt.Sprintf("剩余电量：%.2f 度", balance.Balance), "抄表时间：" + balance.ReadAt}, nil
}

// exportICS 把当前课表导出到数据目录 out/ 下。
func (m *Model) exportICS() (tea.Model, tea.Cmd) {
	if m.schedule == nil || len(m.schedule.Courses) == 0 {
		m.errText = "没有课表可导出"
		return m, nil
	}
	if !m.startKnown {
		m.errText = "缺少开学日期，无法导出 ICS；在 CLI 用 --start-date 或 config set semesterStart 设置"
		return m, nil
	}
	result, err := ics.Build(m.schedule, m.start, ics.Options{})
	if err != nil {
		m.errText = "导出 ICS 失败：" + err.Error()
		return m, nil
	}
	dir := filepath.Join(m.opts.Paths.Root, "out")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		m.errText = "创建导出目录失败：" + err.Error()
		return m, nil
	}
	name := fmt.Sprintf("njust_schedule_%s.ics", safeFileName(m.schedule.Term))
	path := filepath.Join(dir, name)
	if err := os.WriteFile(path, []byte(result.Text), 0o600); err != nil {
		m.errText = "写入 ICS 失败：" + err.Error()
		return m, nil
	}
	m.errText = ""
	m.status = fmt.Sprintf("✓ 已导出 %d 个日程：%s", result.Events, path)
	return m, nil
}

// shareSnapshot 生成离线分享码并保存（尽量同时复制到剪贴板）。
func (m *Model) shareSnapshot() (tea.Model, tea.Cmd) {
	if m.schedule == nil || len(m.schedule.Courses) == 0 {
		m.errText = "没有课表可分享"
		return m, nil
	}
	snap, err := snapshot.FromSchedule(m.schedule, "", time.Now())
	if err != nil {
		m.errText = "生成分享码失败：" + err.Error()
		return m, nil
	}
	code, err := snap.Encode()
	if err != nil {
		m.errText = "生成分享码失败：" + err.Error()
		return m, nil
	}
	dir := filepath.Join(m.opts.Paths.Root, "out")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		m.errText = "创建目录失败：" + err.Error()
		return m, nil
	}
	path := filepath.Join(dir, fmt.Sprintf("snapshot-%s.txt", safeFileName(m.schedule.Term)))
	if err := os.WriteFile(path, []byte(code+"\n"), 0o600); err != nil {
		m.errText = "保存分享码失败：" + err.Error()
		return m, nil
	}
	m.errText = ""
	m.status = "✓ 分享码已保存到 " + path
	return m, nil
}

// cycleTerm 在本学期与历史学期缓存之间切换。
func (m *Model) cycleTerm() (tea.Model, tea.Cmd) {
	if len(m.terms) == 0 {
		m.errText = "本地还没有学期缓存"
		return m, nil
	}
	current := m.term()
	idx := -1
	for i, term := range m.terms {
		if term == current {
			idx = i
			break
		}
	}
	idx = (idx + 1) % len(m.terms)
	term := m.terms[idx]
	s, err := m.opts.Paths.LoadSchedule(term)
	if err != nil {
		m.errText = "读取学期缓存失败：" + err.Error()
		return m, nil
	}
	m.schedule = s
	m.resolveStart()
	m.week = m.currentWeek()
	m.offset = 0
	m.errText = ""
	m.status = "已切换到 " + term + "（本地缓存，按 v 继续切换）"
	return m, nil
}

func safeFileName(s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return "unknown"
	}
	var b strings.Builder
	for _, r := range s {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9', r == '-', r == '_':
			b.WriteRune(r)
		default:
			b.WriteRune('-')
		}
	}
	return b.String()
}

// containsString 判断字符串是否在列表里。
func containsString(list []string, target string) bool {
	for _, item := range list {
		if item == target {
			return true
		}
	}
	return false
}

func officialOutlineLines(outline *parse.OfficialCourseOutline) []string {
	lines := []string{
		fmt.Sprintf("%s（%s）  官方完整版", outline.Name, outline.Code),
		fmt.Sprintf("学分 %s  总学时 %s（理论 %s / 实验 %s / 上机 %s）", outline.Credit, outline.TotalHours, outline.LectureHours, outline.LabHours, outline.PcHours),
		fmt.Sprintf("类别：%s  单位：%s  负责人：%s", outline.Category, outline.Department, outline.Teacher),
	}
	if outline.ExamWeight != "" {
		lines = append(lines, "成绩占比："+outline.ExamWeight)
	}
	lines = append(lines, "")
	if len(outline.Chapters) > 0 {
		table := &out.Table{Headers: []string{"序号", "标题", "理论", "实验", "上机", "总学时"}}
		for _, ch := range outline.Chapters {
			table.Rows = append(table.Rows, []string{ch.No, ch.Title, ch.Hours["lecture"], ch.Hours["lab"], ch.Hours["pc"], ch.Hours["total"]})
		}
		lines = append(lines, tableLines(table)...)
	}
	if len(outline.Books) > 0 {
		lines = append(lines, "", "教材/参考书：")
		for _, book := range outline.Books {
			lines = append(lines, "  • "+book.Title+"  "+book.Editor+"  "+book.Press+" "+book.Year)
		}
	}
	return lines
}

func queryMentor(ctx context.Context, paths *store.Paths, config *store.Config) ([]string, error) {
	index, err := mentor.FetchIndex(ctx)
	if err != nil {
		return nil, fmt.Errorf("获取导师目录失败：%w", err)
	}
	lines := []string{fmt.Sprintf("研究生导师目录：%d 个学院，%d 位导师", len(index.Colleges), len(index.People)), ""}
	for i, college := range index.Colleges {
		if i >= 12 {
			lines = append(lines, fmt.Sprintf("  … 其余 %d 个学院见 njust-cli mentor colleges", len(index.Colleges)-12))
			break
		}
		lines = append(lines, fmt.Sprintf("  %s（%d 学科 / %d 导师）", college.Name, college.Disciplines, college.Supervisors))
	}
	if config != nil && config.Graduate && paths != nil {
		if sess, err := openSession(paths); err == nil {
			if jar, err := sess.Jar(); err == nil {
				client := yjs.New(jar, config.StudentID)
				if err := client.Discover(ctx); err == nil {
					if selection, err := client.FetchMentorSelection(ctx); err == nil {
						lines = append(lines, "", "我的师生互选：")
						if selection.Window != "" {
							lines = append(lines, "  互选时间："+selection.Window)
						}
						for _, entry := range selection.Entries {
							line := "  " + entry.Mentor
							if entry.Preference != "" {
								line += "（" + entry.Preference + "）"
							}
							if entry.FinalMentor != "" && entry.FinalMentor != "未知" {
								line += "  终选：" + entry.FinalMentor
							}
							lines = append(lines, line)
						}
					}
				}
			}
		}
	}
	lines = append(lines, "", "提示：导师名单/档案页有动态防护，可在浏览器保存 HTML 后用 mentor roster --html 解析。")
	return lines, nil
}
