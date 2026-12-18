package cli

import (
	"context"
	"fmt"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/webvpn"
)

func newWebVPNCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "webvpn",
		Short: "WebVPN 通道工具（地址转换 / 门票自检）",
	}
	urlCmd := &cobra.Command{
		Use:   "url <校内地址>",
		Short: "把校内地址转换成 WebVPN 包装地址（无需登录）",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			wrapped, err := webvpn.Wrap(args[0])
			if err != nil {
				return out.Usage("%v", err)
			}
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]string{"input": args[0], "wrapped": wrapped}, nil, nil)
			}
			fmt.Fprintln(out.Stdout, wrapped)
			return nil
		},
	}
	testCmd := &cobra.Command{
		Use:   "test",
		Short: "用本地登录态换取 WebVPN 门票并访问教务首页",
		RunE:  runWebVPNTest,
	}
	cmd.AddCommand(urlCmd, testCmd)
	return cmd
}

func runWebVPNTest(cmd *cobra.Command, args []string) error {
	sess, err := session.Load(app.Paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		return out.AuthRequired("WebVPN 自检需要先登录").WithHints("运行 njust-cli login")
	}
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	client := webvpn.New(jar)
	if err := client.EnsureTicket(ctx); err != nil {
		return out.Wrap(out.ExitUnavailable, "WEBVPN_TICKET_FAILED", err, "WebVPN 门票获取失败：%v", err)
	}
	body, finalURL, err := client.Get(ctx, "https://bkjw.njust.edu.cn/njlgdx/", "https://"+webvpn.HomeHost+"/")
	if err != nil {
		body, finalURL, err = client.Get(ctx, "https://bkjw.njust.edu.cn/njlgdx/", "https://"+webvpn.HomeHost+"/")
		if err != nil {
			return out.Wrap(out.ExitUnavailable, "WEBVPN_GET_FAILED", err, "WebVPN 访问教务失败：%v", err)
		}
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"ticket": "ok", "bytes": len(body), "finalURL": finalURL,
		}, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s WebVPN 门票获取成功\n", out.Green("✓"))
	fmt.Fprintf(out.Stdout, "  访问教务：%d 字节（%s）\n", len(body), finalURL)
	return nil
}
