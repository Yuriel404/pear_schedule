package cli

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/spf13/cobra"
	"golang.org/x/term"

	"njust-cli/internal/auth"
	"njust-cli/internal/out"
	"njust-cli/internal/session"
)

func newLoginCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "login",
		Short: "登录教务（学号/密码/验证码）",
		Long:  "使用统一身份认证登录。密码通过终端隐藏输入，不会写进 shell 历史。\n\n脚本用法：echo '密码' | njust-cli login --student-id 92310xxxx --password-stdin",
		RunE:  runLogin,
	}
	cmd.Flags().String("student-id", "", "学号（不填则交互输入）")
	cmd.Flags().Bool("password-stdin", false, "从标准输入读取密码")
	cmd.Flags().String("captcha", "", "验证码（脚本模式使用）")
	cmd.Flags().Bool("force", false, "忽略本地会话，强制重新登录")
	return cmd
}

func runLogin(cmd *cobra.Command, args []string) error {
	studentID, _ := cmd.Flags().GetString("student-id")
	passwordStdin, _ := cmd.Flags().GetBool("password-stdin")
	captcha, _ := cmd.Flags().GetString("captcha")

	if strings.TrimSpace(studentID) == "" {
		studentID = app.Config.StudentID
	}
	if strings.TrimSpace(studentID) == "" {
		if !stdinIsTTY() {
			return out.Usage("缺少学号：请加 --student-id <学号>")
		}
		value, err := readLine("学号：")
		if err != nil {
			return err
		}
		studentID = value
	}
	var password string
	if passwordStdin {
		data, err := readAllStdin()
		if err != nil {
			return err
		}
		password = strings.TrimRight(data, "\r\n")
	} else if stdinIsTTY() {
		fmt.Fprint(out.Stdout, "密码（输入不显示）：")
		raw, err := term.ReadPassword(int(os.Stdin.Fd()))
		fmt.Fprintln(out.Stdout)
		if err != nil {
			return out.Wrap(out.ExitIO, "READ_FAILED", err, "读取密码失败：%v", err)
		}
		password = string(raw)
	} else {
		data, err := readAllStdin()
		if err != nil {
			return err
		}
		password = strings.TrimRight(data, "\r\n")
	}
	studentID = strings.TrimSpace(studentID)
	if studentID == "" || password == "" {
		return out.Usage("学号和密码不能为空")
	}

	client, err := auth.NewClient()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "初始化登录客户端失败")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	cred := auth.Credential{StudentID: studentID, Password: password, Captcha: captcha}
	var result *auth.Result
	for attempt := 1; attempt <= 3; attempt++ {
		result, err = client.Login(ctx, cred)
		if err == nil {
			break
		}
		var captchaErr *auth.CaptchaError
		if errors.As(err, &captchaErr) {
			path := filepath.Join(os.TempDir(), fmt.Sprintf("njust-cli-captcha-%d.png", time.Now().Unix()))
			if writeErr := os.WriteFile(path, captchaErr.Image, 0o600); writeErr != nil {
				return out.Wrap(out.ExitIO, "CAPTCHA_SAVE_FAILED", writeErr, "保存验证码图片失败：%v", writeErr)
			}
			if !stdinIsTTY() {
				return out.CaptchaRequired("登录需要验证码").
					WithHints("验证码图片已保存到 "+path,
						"打开图片后重新运行：njust-cli login --student-id "+studentID+" --captcha <验证码>")
			}
			fmt.Fprintf(out.Stdout, "验证码图片：%s\n", path)
			answer, readErr := readLine("验证码：")
			if readErr != nil {
				return readErr
			}
			cred.Captcha = strings.TrimSpace(answer)
			continue
		}
		var singleErr *auth.SingleSessionError
		if errors.As(err, &singleErr) {
			if !stdinIsTTY() {
				return out.New(out.ExitPerm, "SESSION_CONFLICT", "账号已在其他设备登录")
			}
			if singleErr.Tip != "" {
				fmt.Fprintln(out.Stdout, out.Yellow("提示："+singleErr.Tip))
			}
			answer, readErr := readLine("是否踢掉其他设备继续登录？[y/N]：")
			if readErr != nil {
				return readErr
			}
			if strings.ToLower(strings.TrimSpace(answer)) != "y" {
				return out.New(out.ExitPerm, "SESSION_CONFLICT", "已取消登录（可先在统一身份认证中关闭单处登录）")
			}
			result, err = client.ContinueSingleSession(ctx, singleErr.HTML)
			if err == nil {
				result.StudentID = studentID
				break
			}
		}
		return mapAuthError(err)
	}
	if result == nil {
		return out.New(out.ExitPerm, "AUTH_FAILED", "登录失败，请稍后重试")
	}
	data := session.FromJar(result.Jar)
	data.StudentID = result.StudentID
	if err := session.Save(app.Paths.SessionPath(), data); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存登录会话失败：%v", err)
	}
	app.Config.StudentID = result.StudentID
	app.Config.Graduate = result.Graduate
	if err := app.Paths.SaveConfig(app.Config); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存配置失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"studentId": result.StudentID, "graduate": result.Graduate,
		}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s 登录成功：%s\n", out.Green("✓"), result.StudentID)
	if result.Graduate {
		fmt.Fprintln(out.Stdout, out.Dim("提示：已识别为研究生账号，运行 njust-cli sync 同步研究生课表/成绩。"))
	}
	fmt.Fprintln(out.Stdout, "下一步：njust-cli sync")
	return nil
}

func newLogoutCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "logout",
		Short: "退出登录并清除本地会话",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := session.Clear(app.Paths.SessionPath()); err != nil {
				return out.Wrap(out.ExitIO, "CLEAR_FAILED", err, "清除会话失败：%v", err)
			}
			app.Config.StudentID = ""
			app.Config.Graduate = false
			if err := app.Paths.SaveConfig(app.Config); err != nil {
				return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存配置失败：%v", err)
			}
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]bool{"loggedOut": true}, nil, nil)
			}
			fmt.Fprintln(out.Stdout, "已退出登录（本地课表缓存保留）。")
			return nil
		},
	}
}

func mustSession() (*session.Data, error) {
	data, err := session.Load(app.Paths.SessionPath())
	if err != nil {
		return nil, out.Wrap(out.ExitIO, "READ_FAILED", err, "读取会话失败：%v", err)
	}
	if len(data.Cookies) == 0 {
		return nil, out.AuthRequired("还没有登录").WithHints("先运行 njust-cli login")
	}
	return data, nil
}

func mapAuthError(err error) error {
	if err == nil {
		return nil
	}
	var authErr *auth.AuthError
	if errors.As(err, &authErr) {
		return out.New(out.ExitPerm, "AUTH_FAILED", "%s", authErr.Message)
	}
	var singleErr *auth.SingleSessionError
	if errors.As(err, &singleErr) {
		return out.New(out.ExitPerm, "SESSION_CONFLICT", "%s", singleErr.Error())
	}
	return out.Wrap(out.ExitUnavailable, "NETWORK_UNREACHABLE", err, "登录失败：%v", err)
}

func stdinIsTTY() bool {
	return term.IsTerminal(int(os.Stdin.Fd()))
}

func readLine(prompt string) (string, error) {
	fmt.Fprint(out.Stdout, prompt)
	reader := bufio.NewReader(os.Stdin)
	line, err := reader.ReadString('\n')
	if err != nil && strings.TrimSpace(line) == "" {
		return "", out.Wrap(out.ExitIO, "READ_FAILED", err, "读取输入失败：%v", err)
	}
	return strings.TrimSpace(line), nil
}

func readAllStdin() (string, error) {
	reader := bufio.NewReader(os.Stdin)
	var b strings.Builder
	buf := make([]byte, 4096)
	for {
		n, err := reader.Read(buf)
		if n > 0 {
			b.Write(buf[:n])
		}
		if err != nil {
			break
		}
	}
	return b.String(), nil
}
