package cli

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/jwc"
	"njust-cli/internal/out"
	"njust-cli/internal/parse"
	"njust-cli/internal/session"
)

func newOutlineCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "outline <课程号>",
		Short: "查询课程大纲（镜像 / 官方完整版）",
		Long: "默认先尝试官方完整大纲（需要登录 + WebVPN），失败时回退镜像。\n" +
			"官方版含章节学时、教材 ISBN、实验、成绩占比等字段。",
		Args: cobra.ExactArgs(1),
		RunE: runOutline,
	}
	cmd.Flags().String("source", "auto", "数据源：auto|mirror|official")
	return cmd
}

func runOutline(cmd *cobra.Command, args []string) error {
	code := strings.TrimSpace(args[0])
	source, _ := cmd.Flags().GetString("source")
	source = strings.ToLower(strings.TrimSpace(source))
	if source != "auto" && source != "mirror" && source != "official" {
		return out.Usage("--source 只能是 auto、mirror 或 official")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()

	var warnings []string
	if source != "mirror" {
		official, err := fetchOfficialOutline(ctx, code)
		if err == nil {
			return printOfficialOutline(cmd, official)
		}
		if source == "official" {
			return err
		}
		warnings = append(warnings, "官方大纲不可用，已回退镜像："+err.Error())
	}
	client := jwc.New(nil)
	outline, err := client.CourseOutlineMirror(ctx, code)
	if err != nil {
		return out.Wrap(out.ExitUnavailable, "OUTLINE_FAILED", err, "查询课程大纲失败：%v", err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), outline, warnings, map[string]any{"source": "mirror"})
	}
	printMirrorOutline(outline)
	for _, warning := range warnings {
		fmt.Fprintln(out.Stdout, out.Yellow("  ! "+warning))
	}
	return nil
}

func fetchOfficialOutline(ctx context.Context, code string) (*parse.OfficialCourseOutline, error) {
	sess, err := session.Load(app.Paths.SessionPath())
	if err != nil || len(sess.Cookies) == 0 {
		return nil, out.AuthRequired("官方大纲需要先登录").WithHints("运行 njust-cli login，或加 --source mirror 只看镜像")
	}
	jar, err := sess.Jar()
	if err != nil {
		return nil, out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	client := jwc.New(jar)
	official, err := client.OfficialOutline(ctx, code)
	if err != nil {
		return nil, err
	}
	return official, nil
}

func printOfficialOutline(cmd *cobra.Command, outline *parse.OfficialCourseOutline) error {
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), outline, nil, map[string]any{"source": "official"})
	}
	fmt.Fprintf(out.Stdout, "%s  %s  %s\n", out.Bold(outline.Name), out.Dim(outline.Code), out.Dim("（官方完整版）"))
	fmt.Fprintf(out.Stdout, "学分：%s  总学时：%s（理论 %s / 实验 %s / 上机 %s）  课程类别：%s\n",
		valueOrDash(outline.Credit), valueOrDash(outline.TotalHours),
		valueOrDash(outline.LectureHours), valueOrDash(outline.LabHours), valueOrDash(outline.PcHours),
		valueOrDash(outline.Category))
	fmt.Fprintf(out.Stdout, "开课单位：%s  负责人：%s  审核人：%s\n",
		valueOrDash(outline.Department), valueOrDash(outline.Teacher), valueOrDash(outline.Reviewer))
	if outline.Version != "" || outline.ExamType != "" || outline.GradeMode != "" {
		fmt.Fprintf(out.Stdout, "版本：%s  考核方式：%s  成绩记载：%s\n",
			valueOrDash(outline.Version), valueOrDash(outline.ExamType), valueOrDash(outline.GradeMode))
	}
	if outline.ExamWeight != "" {
		fmt.Fprintf(out.Stdout, "成绩占比：%s\n", outline.ExamWeight)
	}
	if outline.Intro != "" {
		fmt.Fprintf(out.Stdout, "\n简介：%s\n", outline.Intro)
	}
	if len(outline.Chapters) > 0 {
		fmt.Fprintln(out.Stdout, "\n章节：")
		t := &out.Table{Headers: []string{"序号", "标题", "理论", "实验", "上机", "总学时"}}
		for _, ch := range outline.Chapters {
			t.Rows = append(t.Rows, []string{
				ch.No, ch.Title, ch.Hours["lecture"], ch.Hours["lab"], ch.Hours["pc"], ch.Hours["total"],
			})
		}
		out.PrintTable(t)
	}
	if len(outline.Books) > 0 {
		fmt.Fprintln(out.Stdout, "\n教材/参考书：")
		for _, book := range outline.Books {
			line := "  • " + book.Title
			if book.Editor != "" {
				line += "  " + book.Editor
			}
			if book.Press != "" || book.Year != "" {
				line += "  " + strings.TrimSpace(book.Press+" "+book.Year)
			}
			if book.ISBN != "" {
				line += "  ISBN " + book.ISBN
			}
			fmt.Fprintln(out.Stdout, line)
		}
	}
	if len(outline.Labs) > 0 {
		fmt.Fprintln(out.Stdout, "\n实验：")
		t := &out.Table{Headers: []string{"实验名称", "内容", "学时", "类型"}}
		for _, lab := range outline.Labs {
			t.Rows = append(t.Rows, []string{lab["name"], lab["content"], lab["hours"], lab["type"]})
		}
		out.PrintTable(t)
	}
	return nil
}

func printMirrorOutline(outline *parse.CourseOutline) {
	fmt.Fprintf(out.Stdout, "%s  %s\n", out.Bold(outline.Name), out.Dim(outline.Code))
	fmt.Fprintf(out.Stdout, "学分：%s  总学时：%s  课程类别：%s  开课单位：%s\n",
		outline.Credit, outline.TotalHours, outline.Category, outline.Department)
	if outline.ExamType != "" || outline.GradeMode != "" {
		fmt.Fprintf(out.Stdout, "考核：%s  成绩记载：%s\n", outline.ExamType, outline.GradeMode)
	}
	if outline.Intro != "" {
		fmt.Fprintf(out.Stdout, "\n简介：%s\n", outline.Intro)
	}
	if len(outline.Chapters) > 0 {
		fmt.Fprintln(out.Stdout, "\n章节：")
		t := &out.Table{Headers: []string{"序号", "标题", "学时"}}
		for _, ch := range outline.Chapters {
			hours := ch.Hours["total"]
			if hours == "" {
				parts := make([]string, 0, 3)
				for _, k := range []string{"lecture", "lab", "pc"} {
					if ch.Hours[k] != "" {
						parts = append(parts, k+":"+ch.Hours[k])
					}
				}
				hours = strings.Join(parts, " ")
			}
			t.Rows = append(t.Rows, []string{ch.No, ch.Title, hours})
		}
		out.PrintTable(t)
	}
	if len(outline.Books) > 0 {
		fmt.Fprintln(out.Stdout, "\n教材：")
		for _, book := range outline.Books {
			fmt.Fprintf(out.Stdout, "  %s  %s  %s %s\n", book.Title, book.Editor, book.Press, book.Year)
		}
	}
}

func valueOrDash(value string) string {
	if strings.TrimSpace(value) == "" {
		return "-"
	}
	return value
}
