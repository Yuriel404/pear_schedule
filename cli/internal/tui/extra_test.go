package tui

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/parse"
	"njust-cli/internal/schedule"
)

func TestQueryPagePromptAndResult(t *testing.T) {
	m := newTestModel(t)
	m.SetPage("query")
	frame := m.Dump(120, 30)
	for _, want := range []string{"查询", "教师课表", "空闲教室", "课程大纲", "图书馆"} {
		if !strings.Contains(frame, want) {
			t.Fatalf("query page missing %q:\n%s", want, frame)
		}
	}
	updated, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("t")})
	m = updated.(*Model)
	if m.prompt == nil || m.prompt.kind != "teacher" {
		t.Fatalf("prompt = %+v", m.prompt)
	}
	// 空输入回车应报错，不发请求。
	updated, cmd := m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = updated.(*Model)
	if cmd != nil {
		t.Fatal("空输入不应发起查询")
	}
	if !strings.Contains(m.asyncErr, "不能为空") {
		t.Fatalf("asyncErr = %q", m.asyncErr)
	}
	updated, _ = m.handleAsyncDone(asyncDoneMsg{page: PageQuery, kind: "teacher", lines: []string{"结果A", "结果B"}})
	m = updated.(*Model)
	frame = m.Dump(120, 30)
	if !strings.Contains(frame, "结果A") || !strings.Contains(frame, "结果B") {
		t.Fatalf("query result not rendered:\n%s", frame)
	}
}

func TestLifePageErrorRendering(t *testing.T) {
	m := newTestModel(t)
	m.SetPage("life")
	updated, cmd := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("f")})
	m = updated.(*Model)
	if cmd == nil {
		t.Fatal("失物招领查询应返回 tea.Cmd")
	}
	updated, _ = m.handleAsyncDone(asyncDoneMsg{page: PageLife, kind: "lostfound", err: errors.New("还没有登录")})
	m = updated.(*Model)
	frame := m.Dump(120, 30)
	if !strings.Contains(frame, "还没有登录") {
		t.Fatalf("life error not rendered:\n%s", frame)
	}
}

func TestExportICSAndSnapshot(t *testing.T) {
	m := newTestModel(t)
	updated, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("e")})
	m = updated.(*Model)
	if !strings.Contains(m.status, "已导出") {
		t.Fatalf("export status = %q, err = %q", m.status, m.errText)
	}
	icsPath := filepath.Join(m.opts.Paths.Root, "out", "njust_schedule_2026-2027-1.ics")
	if _, err := os.Stat(icsPath); err != nil {
		t.Fatalf("ICS 文件不存在：%v", err)
	}
	updated, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("p")})
	m = updated.(*Model)
	if !strings.Contains(m.status, "分享码") {
		t.Fatalf("snapshot status = %q, err = %q", m.status, m.errText)
	}
	if _, err := os.Stat(filepath.Join(m.opts.Paths.Root, "out", "snapshot-2026-2027-1.txt")); err != nil {
		t.Fatalf("分享码文件不存在：%v", err)
	}
}

func TestCycleTerm(t *testing.T) {
	m := newTestModel(t)
	data, err := os.ReadFile("../../testdata/schedule_2026-2027-1_all.xls")
	if err != nil {
		t.Fatal(err)
	}
	xls, err := parse.ParseScheduleXLS(data)
	if err != nil {
		t.Fatal(err)
	}
	other := schedule.FromXLS(xls)
	other.Term = "2025-2026-2"
	if err := m.opts.Paths.SaveSchedule(other); err != nil {
		t.Fatal(err)
	}
	m.reload()
	before := m.term()
	updated, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("v")})
	m = updated.(*Model)
	if m.term() == before {
		t.Fatalf("v 未切换学期，term = %q", m.term())
	}
}

func TestQueryMentorKey(t *testing.T) {
	m := newTestModel(t)
	m.SetPage("query")
	updated, cmd := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("m")})
	m = updated.(*Model)
	if cmd == nil {
		t.Fatal("m 应返回查询命令")
	}
	if m.asyncPage != PageQuery || !m.asyncLoading {
		t.Fatalf("asyncPage=%v loading=%v", m.asyncPage, m.asyncLoading)
	}
	if !strings.Contains(m.Dump(110, 24), "导师信息") {
		t.Fatal("查询页缺少导师入口说明")
	}
}

func TestPageCountAndTabs(t *testing.T) {
	m := newTestModel(t)
	if pageCount != 8 {
		t.Fatalf("pageCount = %d, want 8", pageCount)
	}
	frame := m.Dump(120, 24)
	for _, want := range []string{"6 查询", "7 生活", "8 帮助"} {
		if !strings.Contains(frame, want) {
			t.Fatalf("tabs missing %q:\n%s", want, frame)
		}
	}
}
