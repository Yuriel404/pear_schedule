package tui

import (
	"os"
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/model"
	"njust-cli/internal/parse"
	"njust-cli/internal/schedule"
	"njust-cli/internal/store"
)

func newTestModel(t *testing.T) *Model {
	t.Helper()
	t.Setenv("NJUST_CLI_HOME", t.TempDir())
	paths, err := store.New()
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("../../testdata/schedule_2026-2027-1_all.xls")
	if err != nil {
		t.Fatal(err)
	}
	xls, err := parse.ParseScheduleXLS(data)
	if err != nil {
		t.Fatal(err)
	}
	s := schedule.FromXLS(xls)
	s.Term = "2026-2027-1"
	s.SemesterStart = "2026-08-24"
	if err := paths.SaveSchedule(s); err != nil {
		t.Fatal(err)
	}
	config := &store.Config{Term: "2026-2027-1", SemesterStart: "2026-08-24"}
	return New(Options{Paths: paths, Config: config, Week: 11})
}

func TestDumpWeekLayout(t *testing.T) {
	m := newTestModel(t)
	frame := m.Dump(120, 32)
	for _, want := range []string{"njust-cli", "课表", "第 11 周课表", "航天火工品", "2026-11-02"} {
		if !strings.Contains(frame, want) {
			t.Fatalf("frame missing %q:\n%s", want, frame)
		}
	}
	if strings.Contains(frame, "\x1b") {
		t.Fatal("dump 输出不应包含 ANSI 转义序列")
	}
}

func TestPageSwitchAndWeekNav(t *testing.T) {
	m := newTestModel(t)
	updated, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("2")})
	m = updated.(*Model)
	if m.page != PageCourses {
		t.Fatalf("page = %v, want courses", m.page)
	}
	if !strings.Contains(m.Dump(120, 30), "航天火工品技术") {
		t.Fatal("课程页应包含课程")
	}

	m.SetPage("week")
	startWeek := m.week
	updated, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("]")})
	m = updated.(*Model)
	if m.week != startWeek+1 {
		t.Fatalf("week = %d, want %d", m.week, startWeek+1)
	}
	updated, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("[")})
	m = updated.(*Model)
	if m.week != startWeek {
		t.Fatalf("week = %d, want %d after prev", m.week, startWeek)
	}
}

func TestScrollClamp(t *testing.T) {
	m := newTestModel(t)
	m.SetPage("courses")
	m.height = 12
	m.offset = 9999
	m.clampOffset()
	lines := m.pageLines()
	maxOffset := len(lines) - m.contentHeight()
	if maxOffset < 0 {
		maxOffset = 0
	}
	if m.offset != maxOffset {
		t.Fatalf("offset = %d, want %d", m.offset, maxOffset)
	}
}

func TestLoginForm(t *testing.T) {
	m := newTestModel(t)
	m.opts.Config.StudentID = "9231031301"
	_, _ = m.startLogin()
	frame := m.Dump(120, 28)
	for _, want := range []string{"登录教务", "学号", "密码", "验证码"} {
		if !strings.Contains(frame, want) {
			t.Fatalf("login frame missing %q:\n%s", want, frame)
		}
	}
	// 空密码提交应提示，而不是发请求。
	updated, cmd := m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = updated.(*Model)
	if cmd != nil {
		t.Fatal("空密码不应发起登录请求")
	}
	if !strings.Contains(m.errText, "不能为空") {
		t.Fatalf("errText = %q", m.errText)
	}
}

func TestSetPageUnknown(t *testing.T) {
	m := newTestModel(t)
	if m.SetPage("nope") {
		t.Fatal("未知页面应返回 false")
	}
}

func TestSyncDoneMessage(t *testing.T) {
	m := newTestModel(t)
	m.syncing = true
	s := &model.Schedule{Schema: model.SchemaSchedule, Term: "2026-2027-1", SemesterStart: "2026-08-24"}
	updated, _ := m.handleSyncDone(syncDoneMsg{schedule: s, term: "2026-2027-1", semesterStart: "2026-08-24"})
	m = updated.(*Model)
	if m.syncing {
		t.Fatal("同步完成后 syncing 应为 false")
	}
	if m.opts.Config.Term != "2026-2027-1" || m.opts.Config.SemesterStart != "2026-08-24" {
		t.Fatalf("config = %+v", m.opts.Config)
	}
	if !strings.Contains(m.status, "已同步") {
		t.Fatalf("status = %q", m.status)
	}
}
