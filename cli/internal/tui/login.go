package tui

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/charmbracelet/bubbles/textinput"
	tea "github.com/charmbracelet/bubbletea"

	"njust-cli/internal/auth"
	"njust-cli/internal/session"
)

const (
	loginFieldID = iota
	loginFieldPassword
	loginFieldCaptcha
)

type loginState struct {
	inputs       [3]textinput.Model
	focus        int
	captchaPath  string
	captchaShown bool
}

type loginAttemptMsg struct {
	result *auth.Result
	err    error
}

type singleSessionMsg struct {
	result *auth.Result
	err    error
}

func newLoginState(studentID string) *loginState {
	id := textinput.New()
	id.Placeholder = "学号"
	id.CharLimit = 24
	id.Width = 28
	id.SetValue(strings.TrimSpace(studentID))

	pw := textinput.New()
	pw.Placeholder = "密码（输入不显示）"
	pw.EchoMode = textinput.EchoPassword
	pw.EchoCharacter = '•'
	pw.CharLimit = 128
	pw.Width = 28

	captcha := textinput.New()
	captcha.Placeholder = "验证码"
	captcha.CharLimit = 8
	captcha.Width = 12

	state := &loginState{inputs: [3]textinput.Model{id, pw, captcha}}
	state.inputs[loginFieldID].Focus()
	return state
}

// startLogin 进入登录表单；已登录时提示先退出（不强制）。
func (m *Model) startLogin() (tea.Model, tea.Cmd) {
	studentID := ""
	if m.opts.Config != nil {
		studentID = m.opts.Config.StudentID
	}
	m.login = newLoginState(studentID)
	m.authClient = nil
	m.pendingSingle = ""
	m.errText = ""
	m.status = "输入学号与密码，回车登录；Esc 取消"
	return m, textinput.Blink
}

func (m *Model) updateLogin(msg tea.KeyMsg) (tea.Model, tea.Cmd) {
	switch msg.String() {
	case "esc":
		m.login = nil
		m.status = "已取消登录"
		return m, nil
	case "tab", "shift+tab":
		if msg.String() == "shift+tab" {
			m.login.focus = (m.login.focus + 2) % 3
		} else {
			m.login.focus = (m.login.focus + 1) % 3
		}
		for i := range m.login.inputs {
			if i == m.login.focus {
				m.login.inputs[i].Focus()
			} else {
				m.login.inputs[i].Blur()
			}
		}
		return m, nil
	case "enter":
		return m.submitLogin()
	}
	var cmd tea.Cmd
	m.login.inputs[m.login.focus], cmd = m.login.inputs[m.login.focus].Update(msg)
	return m, cmd
}

func (m *Model) submitLogin() (tea.Model, tea.Cmd) {
	if m.login == nil {
		return m, nil
	}
	studentID := strings.TrimSpace(m.login.inputs[loginFieldID].Value())
	password := m.login.inputs[loginFieldPassword].Value()
	if studentID == "" || password == "" {
		m.errText = "学号和密码不能为空"
		return m, nil
	}
	if m.login.captchaShown && strings.TrimSpace(m.login.inputs[loginFieldCaptcha].Value()) == "" {
		m.login.focus = loginFieldCaptcha
		for i := range m.login.inputs {
			if i == loginFieldCaptcha {
				m.login.inputs[i].Focus()
			} else {
				m.login.inputs[i].Blur()
			}
		}
		m.errText = "请输入验证码（图片路径见上方）"
		return m, nil
	}
	if m.authClient == nil {
		client, err := auth.NewClient()
		if err != nil {
			m.errText = "初始化登录客户端失败：" + err.Error()
			return m, nil
		}
		m.authClient = client
	}
	cred := auth.Credential{
		StudentID: studentID,
		Password:  password,
		Captcha:   strings.TrimSpace(m.login.inputs[loginFieldCaptcha].Value()),
	}
	client := m.authClient
	m.errText = ""
	m.status = "正在登录…"
	return m, func() tea.Msg {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
		defer cancel()
		result, err := client.Login(ctx, cred)
		return loginAttemptMsg{result: result, err: err}
	}
}

func (m *Model) handleLoginResult(msg loginAttemptMsg) (tea.Model, tea.Cmd) {
	if msg.err == nil && msg.result != nil {
		return m.completeLogin(msg.result)
	}
	var captchaErr *auth.CaptchaError
	if errors.As(msg.err, &captchaErr) {
		path := filepath.Join(os.TempDir(), fmt.Sprintf("njust-cli-captcha-%d.png", time.Now().Unix()))
		if err := os.WriteFile(path, captchaErr.Image, 0o600); err != nil {
			m.errText = "保存验证码图片失败：" + err.Error()
			return m, nil
		}
		if m.login != nil {
			m.login.captchaPath = path
			m.login.captchaShown = true
			m.login.focus = loginFieldCaptcha
			for i := range m.login.inputs {
				if i == loginFieldCaptcha {
					m.login.inputs[i].Focus()
				} else {
					m.login.inputs[i].Blur()
				}
			}
		}
		m.status = "需要验证码：图片已保存到 " + path
		m.errText = ""
		return m, nil
	}
	var singleErr *auth.SingleSessionError
	if errors.As(msg.err, &singleErr) {
		m.pendingSingle = singleErr.HTML
		m.status = "账号已在其他设备登录"
		m.errText = ""
		return m, nil
	}
	m.errText = authErrorText(msg.err)
	m.status = ""
	return m, nil
}

func (m *Model) handleSingleResult(msg singleSessionMsg) (tea.Model, tea.Cmd) {
	m.pendingSingle = ""
	if msg.err != nil {
		m.errText = authErrorText(msg.err)
		return m, nil
	}
	if msg.result == nil {
		m.errText = "继续登录失败：没有返回结果"
		return m, nil
	}
	if msg.result.StudentID == "" {
		if m.login != nil {
			msg.result.StudentID = strings.TrimSpace(m.login.inputs[loginFieldID].Value())
		}
		if msg.result.StudentID == "" && m.opts.Config != nil {
			msg.result.StudentID = m.opts.Config.StudentID
		}
	}
	return m.completeLogin(msg.result)
}

func (m *Model) completeLogin(result *auth.Result) (tea.Model, tea.Cmd) {
	if result == nil {
		m.errText = "登录失败：没有返回结果"
		return m, nil
	}
	if m.opts.Paths != nil {
		data := session.FromJar(result.Jar)
		data.StudentID = result.StudentID
		if err := session.Save(m.opts.Paths.SessionPath(), data); err != nil {
			m.errText = "保存登录会话失败：" + err.Error()
			return m, nil
		}
	}
	if m.opts.Config != nil {
		m.opts.Config.StudentID = result.StudentID
		m.opts.Config.Graduate = result.Graduate
		_ = m.opts.Paths.SaveConfig(m.opts.Config)
	}
	m.login = nil
	m.authClient = nil
	m.errText = ""
	m.status = "✓ 登录成功：" + result.StudentID + "，正在同步…"
	_, cmd := m.startSync()
	return m, cmd
}

func authErrorText(err error) string {
	if err == nil {
		return ""
	}
	var authErr *auth.AuthError
	if errors.As(err, &authErr) {
		return authErr.Message
	}
	return "登录失败：" + err.Error()
}
