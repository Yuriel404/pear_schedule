package tui

import (
	"context"
	"fmt"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/history"
	"njust-cli/internal/week"
)

type historyMsg struct {
	events []history.Event
	err    error
}

// fetchHistory 拉取「校史上的今天」。
func (m *Model) fetchHistory() tea.Cmd {
	return func() tea.Msg {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		events, err := history.FetchToday(ctx)
		return historyMsg{events: events, err: err}
	}
}

func (m *Model) handleHistory(msg historyMsg) (tea.Model, tea.Cmd) {
	m.historyLoading = false
	if msg.err != nil {
		m.historyErr = msg.err.Error()
		m.historyEvents = nil
		return m, nil
	}
	m.historyErr = ""
	m.historyEvents = msg.events
	return m, nil
}

// openWelcome 打开欢迎页并刷新校史。
func (m *Model) openWelcome() (tea.Model, tea.Cmd) {
	m.welcome = true
	m.historyLoading = true
	m.historyErr = ""
	m.offset = 0
	return m, m.fetchHistory()
}

// updateWelcome 处理欢迎页按键：任意键进入，r 刷新，q 退出。
func (m *Model) updateWelcome(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch strings.ToLower(msg.String()) {
	case "q", "ctrl+c":
		return m, tea.Quit
	case "r":
		m.historyLoading = true
		m.historyErr = ""
		return m, m.fetchHistory()
	default:
		m.welcome = false
		m.offset = 0
		return m, nil
	}
}

func (m *Model) welcomeView() string {
	header := titleStyle.Render("njust-cli") + dimStyle.Render("  欢迎")
	divider := dividerStyle.Render(strings.Repeat("─", maxInt(10, m.width)))
	content := m.renderContent(m.welcomeLines())
	footer := dimStyle.Render("按任意键进入 · r 刷新校史 · q 退出")
	return strings.Join([]string{header, divider, content, divider, footer}, "\n")
}

func (m *Model) welcomeLines() []string {
	date := time.Now().In(week.Shanghai).Format("01-02")
	lines := []string{
		"",
		"  欢迎使用 njust-cli",
		"  南京理工大学 · 学生课表与校园工具",
		"",
		"  校史上的今天 · " + date,
		"",
	}
	switch {
	case m.historyLoading:
		lines = append(lines, "  正在读取校史…")
	case m.historyErr != "":
		lines = append(lines, "  校史暂时不可用："+m.historyErr, "  按 r 重试")
	case len(m.historyEvents) == 0:
		lines = append(lines, "  今天没有收录的校史条目。")
	default:
		for i, event := range m.historyEvents {
			if i >= 4 {
				break
			}
			lines = append(lines, fmt.Sprintf("  %d年  %s", event.Year, event.Title))
			if summary := event.Summary(72); summary != "" {
				lines = append(lines, "      "+summary)
			}
			lines = append(lines, "")
		}
	}
	lines = append(lines, "  数据来源：history.njust.store")
	return lines
}
