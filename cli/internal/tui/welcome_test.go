package tui

import (
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/history"
)

func TestWelcomePage(t *testing.T) {
	m := newTestModel(t)
	m.welcome = true
	m.historyLoading = false
	m.historyEvents = []history.Event{
		{Year: 1956, Title: "任新民等向军委建议研制火箭武器", Content: "1956年1月，陈赓将建议书递交国防部长彭德怀。"},
	}
	frame := m.Dump(110, 30)
	for _, want := range []string{"欢迎", "校史上的今天", "1956年", "history.njust.store"} {
		if !strings.Contains(frame, want) {
			t.Fatalf("welcome missing %q:\n%s", want, frame)
		}
	}
	updated, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("x")})
	m = updated.(*Model)
	if m.welcome {
		t.Fatal("任意键应进入主界面")
	}
	updated, cmd := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("w")})
	m = updated.(*Model)
	if !m.welcome || cmd == nil {
		t.Fatal("w 应重新打开欢迎页并刷新校史")
	}
}

func TestWelcomeHistoryError(t *testing.T) {
	m := newTestModel(t)
	m.welcome = true
	m.historyLoading = false
	m.historyErr = "网络错误"
	frame := m.Dump(100, 24)
	if !strings.Contains(frame, "校史暂时不可用") || !strings.Contains(frame, "网络错误") {
		t.Fatalf("error not rendered:\n%s", frame)
	}
}
