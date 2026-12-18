// Package cli 定义 njust-cli 的命令树。
package cli

import (
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/store"
)

// Version 是 CLI 版本，由 main 注入。
var Version = "0.1.0-dev"

// App 是命令共享的上下文。
type App struct {
	Paths  *store.Paths
	Config *store.Config
}

var app = &App{}

// Execute 运行命令并返回进程退出码。
func Execute() int {
	return ExecuteArgs(os.Args[1:])
}

// ExecuteArgs 以显式参数运行（供测试复用）。
func ExecuteArgs(args []string) int {
	root := newRootCmd()
	root.SetArgs(args)
	if err := root.Execute(); err != nil {
		name := "njust-cli"
		if cmd, _, findErr := root.Find(args); findErr == nil && cmd != nil {
			name = cmd.CommandPath()
		}
		return out.EmitError(name, err)
	}
	return out.ExitOK
}

func newRootCmd() *cobra.Command {
	root := &cobra.Command{
		Use:           "njust-cli",
		Short:         "南理工学生的命令行课表工具",
		Long:          "njust-cli 用命令行完成课表导入、查看、导出与教务查询。\n首次使用先运行 `njust-cli login`，或 `njust-cli schedule import` 导入课表文件。",
		SilenceUsage:  true,
		SilenceErrors: true,
		PersistentPreRunE: func(cmd *cobra.Command, args []string) error {
			jsonMode, _ := cmd.Flags().GetBool("json")
			noColor, _ := cmd.Flags().GetBool("no-color")
			quiet, _ := cmd.Flags().GetBool("quiet")
			out.JSONMode = jsonMode
			out.NoColor = noColor || os.Getenv("NO_COLOR") != ""
			out.Quiet = quiet
			paths, err := store.New()
			if err != nil {
				return out.ConfigErr("%v", err)
			}
			app.Paths = paths
			cfg, err := paths.LoadConfig()
			if err != nil {
				return out.ConfigErr("%v", err)
			}
			app.Config = cfg
			return nil
		},
		RunE: func(cmd *cobra.Command, args []string) error {
			return runHome(cmd)
		},
	}
	root.PersistentFlags().Bool("json", false, "输出机器可读的 JSON（便于脚本与 AI 使用）")
	root.PersistentFlags().Bool("no-color", false, "关闭彩色输出")
	root.PersistentFlags().Bool("quiet", false, "只输出结果，不输出提示")
	root.SetFlagErrorFunc(func(cmd *cobra.Command, err error) error {
		return out.Usage("%v", err)
	})

	root.AddCommand(
		newStatusCmd(),
		newConfigCmd(),
		newCapabilitiesCmd(),
		newVersionCmd(),
		newLoginCmd(),
		newLogoutCmd(),
		newSyncCmd(),
		newScheduleCmd(),
		newExamCmd(),
		newScoreCmd(),
		newTeacherCmd(),
		newClassroomCmd(),
		newOutlineCmd(),
		newWebVPNCmd(),
		newMentorCmd(),
		newHistoryCmd(),
		newReportCmd(),
		newTUICmd(),
		newLibraryCmd(),
		newEnergyCmd(),
		newLostFoundCmd(),
		newExperimentCmd(),
		newShareCmd(),
	)
	return root
}

func newVersionCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "version",
		Short: "显示版本",
		RunE: func(cmd *cobra.Command, args []string) error {
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]string{"version": Version}, nil, nil)
			}
			fmt.Fprintf(out.Stdout, "njust-cli %s\n", Version)
			return nil
		},
	}
}

func runHome(cmd *cobra.Command) error {
	if out.JSONMode {
		status, err := collectStatus()
		if err != nil {
			return err
		}
		return out.EmitSuccess(cmd.CommandPath(), status, nil, nil)
	}
	fmt.Fprintln(out.Stdout, out.Bold("njust-cli")+"  "+out.Dim("南理工学生课表命令行工具"))
	fmt.Fprintln(out.Stdout)
	if app.Config.StudentID == "" {
		fmt.Fprintln(out.Stdout, "  还没有登录。先运行：")
		fmt.Fprintln(out.Stdout, "    njust-cli login                 登录教务（学号/密码/验证码）")
	} else {
		fmt.Fprintf(out.Stdout, "  当前学号：%s\n", app.Config.StudentID)
	}
	if app.Config.Term != "" {
		fmt.Fprintf(out.Stdout, "  当前学期：%s\n", app.Config.Term)
	}
	if s, err := app.Paths.LoadSchedule(""); err == nil {
		fmt.Fprintf(out.Stdout, "  本地课表：%d 门课（%s）\n", len(s.Courses), s.Term)
	} else {
		fmt.Fprintln(out.Stdout, "  本地课表：无")
	}
	fmt.Fprintln(out.Stdout)
	fmt.Fprintln(out.Stdout, out.Bold("常用命令"))
	fmt.Fprintln(out.Stdout, "  njust-cli tui                         打开全屏交互界面")
	fmt.Fprintln(out.Stdout, "  njust-cli login                       登录教务")
	fmt.Fprintln(out.Stdout, "  njust-cli sync                        同步课表/考试/成绩")
	fmt.Fprintln(out.Stdout, "  njust-cli schedule                    查看本周课表")
	fmt.Fprintln(out.Stdout, "  njust-cli schedule --week 11          查看第 11 周")
	fmt.Fprintln(out.Stdout, "  njust-cli schedule day                查看今天")
	fmt.Fprintln(out.Stdout, "  njust-cli schedule ics --out kb.ics   导出到日历")
	fmt.Fprintln(out.Stdout, "  njust-cli exam                        查看考试安排")
	fmt.Fprintln(out.Stdout, "  njust-cli score                       查看成绩与 GPA")
	fmt.Fprintln(out.Stdout, "  njust-cli teacher <姓名>              查教师课表")
	fmt.Fprintln(out.Stdout, "  njust-cli share snapshot encode       生成课表分享快照")
	fmt.Fprintln(out.Stdout)
	fmt.Fprintln(out.Stdout, out.Dim("更多：njust-cli --help；机器可读：加 --json"))
	return nil
}

func newStatusCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "status",
		Short: "查看登录与本地数据状态",
		RunE: func(cmd *cobra.Command, args []string) error {
			status, err := collectStatus()
			if err != nil {
				return err
			}
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), status, nil, nil)
			}
			t := &out.Table{Headers: []string{"项目", "值"}}
			t.Rows = [][]string{
				{"数据目录", status["dataDir"].(string)},
				{"配置", status["configPath"].(string)},
				{"学号", valueOr(status["studentId"], "（未登录）")},
				{"当前学期", valueOr(status["term"], "（未设置）")},
				{"开学日期", valueOr(status["semesterStart"], "（未设置）")},
				{"登录会话", valueOr(status["session"], "（无）")},
				{"本地课表", valueOr(status["schedule"], "（无）")},
			}
			out.PrintTable(t)
			return nil
		},
	}
}

func collectStatus() (map[string]any, error) {
	status := map[string]any{
		"dataDir":       app.Paths.Root,
		"configPath":    app.Paths.ConfigPath(),
		"studentId":     app.Config.StudentID,
		"term":          app.Config.Term,
		"semesterStart": app.Config.SemesterStart,
		"version":       Version,
	}
	sess, err := session.Load(app.Paths.SessionPath())
	if err == nil && len(sess.Cookies) > 0 {
		status["session"] = fmt.Sprintf("%d 个 Cookie，保存于 %s", len(sess.Cookies), sess.SavedAt.Format("2006-01-02 15:04"))
	} else {
		status["session"] = ""
	}
	if s, err := app.Paths.LoadSchedule(""); err == nil {
		status["schedule"] = fmt.Sprintf("%s：%d 门课", s.Term, len(s.Courses))
	} else {
		status["schedule"] = ""
	}
	return status, nil
}

func valueOr(v any, fallback string) string {
	s, _ := v.(string)
	if strings.TrimSpace(s) == "" {
		return fallback
	}
	return s
}

func newConfigCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "config",
		Short: "查看与修改配置",
	}
	cmd.AddCommand(&cobra.Command{
		Use:   "path",
		Short: "显示数据目录与配置文件位置",
		RunE: func(cmd *cobra.Command, args []string) error {
			data := map[string]string{"dataDir": app.Paths.Root, "configPath": app.Paths.ConfigPath(), "sessionPath": app.Paths.SessionPath()}
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), data, nil, nil)
			}
			fmt.Fprintf(out.Stdout, "数据目录：%s\n配置文件：%s\n会话文件：%s\n", data["dataDir"], data["configPath"], data["sessionPath"])
			return nil
		},
	})
	cmd.AddCommand(&cobra.Command{
		Use:   "list",
		Short: "列出当前配置",
		RunE: func(cmd *cobra.Command, args []string) error {
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), app.Config, nil, nil)
			}
			t := &out.Table{Headers: []string{"键", "值"}}
			t.Rows = [][]string{
				{"studentId", app.Config.StudentID},
				{"term", app.Config.Term},
				{"semesterStart", app.Config.SemesterStart},
				{"shareBaseUrl", app.Config.ShareBaseURL},
				{"networkChannel", app.Config.NetworkChannel},
			}
			out.PrintTable(t)
			return nil
		},
	})
	cmd.AddCommand(&cobra.Command{
		Use:   "get <键>",
		Short: "读取一个配置项",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			key, err := normalizeConfigKey(args[0])
			if err != nil {
				return err
			}
			value := configGet(key)
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]string{"key": key, "value": value}, nil, nil)
			}
			fmt.Fprintln(out.Stdout, value)
			return nil
		},
	})
	cmd.AddCommand(&cobra.Command{
		Use:   "set <键> <值>",
		Short: "修改一个配置项（term / semesterStart / shareBaseUrl / networkChannel）",
		Args:  cobra.ExactArgs(2),
		RunE: func(cmd *cobra.Command, args []string) error {
			key, err := normalizeConfigKey(args[0])
			if err != nil {
				return err
			}
			value := strings.TrimSpace(args[1])
			if err := configSet(key, value); err != nil {
				return err
			}
			if err := app.Paths.SaveConfig(app.Config); err != nil {
				return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存配置失败")
			}
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]string{"key": key, "value": value}, nil, nil)
			}
			fmt.Fprintf(out.Stdout, "已设置 %s = %s\n", key, value)
			return nil
		},
	})
	return cmd
}

func normalizeConfigKey(raw string) (string, error) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "studentid", "student-id", "学号":
		return "studentId", nil
	case "term", "学期":
		return "term", nil
	case "semesterstart", "semester-start", "开学日期":
		return "semesterStart", nil
	case "sharebaseurl", "share-base-url":
		return "shareBaseUrl", nil
	case "networkchannel", "network-channel", "网络通道":
		return "networkChannel", nil
	default:
		return "", out.Usage("未知配置项 %q（可用：studentId / term / semesterStart / shareBaseUrl / networkChannel）", raw)
	}
}

func configGet(key string) string {
	switch key {
	case "studentId":
		return app.Config.StudentID
	case "term":
		return app.Config.Term
	case "semesterStart":
		return app.Config.SemesterStart
	case "shareBaseUrl":
		return app.Config.ShareBaseURL
	case "networkChannel":
		return app.Config.NetworkChannel
	}
	return ""
}

func configSet(key, value string) error {
	switch key {
	case "studentId":
		app.Config.StudentID = value
	case "term":
		app.Config.Term = value
	case "semesterStart":
		if value != "" {
			if _, err := time.Parse("2006-01-02", value); err != nil {
				return out.Usage("开学日期格式应为 YYYY-MM-DD")
			}
		}
		app.Config.SemesterStart = value
	case "shareBaseUrl":
		app.Config.ShareBaseURL = strings.TrimRight(value, "/")
	case "networkChannel":
		switch value {
		case "direct", "webvpn", "automatic", "":
			app.Config.NetworkChannel = value
		default:
			return out.Usage("网络通道只能是 direct / webvpn / automatic")
		}
	}
	return nil
}

type capability struct {
	Command string `json:"command"`
	Summary string `json:"summary"`
	Status  string `json:"status"` // stable | beta | experimental
}

func capabilityList() []capability {
	return []capability{
		{"njust-cli status", "登录与本地数据状态", "stable"},
		{"njust-cli login", "登录教务（学号/密码/验证码）", "beta"},
		{"njust-cli logout", "退出登录并清除会话", "stable"},
		{"njust-cli sync", "同步课表/考试/成绩（研究生同步课表/成绩）", "beta"},
		{"njust-cli schedule import", "导入课表导出文件（xls/html）", "stable"},
		{"njust-cli schedule", "查看本周课表", "stable"},
		{"njust-cli schedule week", "查看指定周课表", "stable"},
		{"njust-cli schedule day", "查看某天课程", "stable"},
		{"njust-cli schedule list", "列出全部课程", "stable"},
		{"njust-cli schedule ics", "导出 .ics 日历文件", "stable"},
		{"njust-cli schedule inspect-xls", "调试：打印 xls 单元格", "stable"},
		{"njust-cli exam", "查看考试安排", "beta"},
		{"njust-cli score", "查看成绩与 GPA", "beta"},
		{"njust-cli teacher", "查询教师课表", "beta"},
		{"njust-cli classroom", "查询空闲教室 / 教室课表", "beta"},
		{"njust-cli outline", "查询课程大纲（官方完整版/镜像）", "beta"},
		{"njust-cli report", "生成学期报告", "beta"},
		{"njust-cli tui", "全屏交互界面（课表/成绩/考试/报告/查询/生活）", "beta"},
		{"njust-cli webvpn url", "把校内地址转成 WebVPN 包装地址", "beta"},
		{"njust-cli webvpn test", "WebVPN 门票与教务连通性自检", "beta"},
		{"njust-cli mentor colleges", "研究生导师目录（njust-supervisor 镜像）", "beta"},
		{"njust-cli mentor search", "按姓名搜索导师", "beta"},
		{"njust-cli mentor my", "我的师生互选信息（研究生）", "beta"},
		{"njust-cli mentor roster", "学院导师名单（镜像 JSON；--html 旧页面）", "beta"},
		{"njust-cli mentor profile", "导师档案（镜像 JSON；--html 旧页面）", "beta"},
		{"njust-cli history today", "校史上的今天（history.njust.store）", "beta"},
		{"njust-cli share snapshot encode", "生成课表分享快照", "stable"},
		{"njust-cli share snapshot decode", "解析课表分享快照", "stable"},
		{"njust-cli library search", "图书馆检索", "experimental"},
		{"njust-cli library holdings", "图书馆馆藏", "experimental"},
		{"njust-cli energy yff", "江阴宿舍电费", "experimental"},
		{"njust-cli energy ecard", "南京校区一卡通电费", "experimental"},
		{"njust-cli lostfound list", "失物招领列表", "experimental"},
		{"njust-cli lostfound show", "失物招领详情", "experimental"},
		{"njust-cli experiment list", "实验教学任务", "experimental"},
		{"njust-cli capabilities", "列出命令（JSON 供技能/脚本发现）", "stable"},
	}
}

func newCapabilitiesCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "capabilities",
		Short: "列出命令与稳定性（供技能/脚本发现）",
		RunE: func(cmd *cobra.Command, args []string) error {
			list := capabilityList()
			if out.JSONMode {
				return out.EmitSuccess(cmd.CommandPath(), map[string]any{
					"version":        Version,
					"commands":       list,
					"jsonEnvelope":   "njust.cli/v1",
					"scheduleSchema": model.SchemaSchedule,
				}, nil, nil)
			}
			t := &out.Table{Headers: []string{"命令", "说明", "稳定性"}}
			for _, c := range list {
				t.Rows = append(t.Rows, []string{c.Command, c.Summary, c.Status})
			}
			out.PrintTable(t)
			return nil
		},
	}
}
