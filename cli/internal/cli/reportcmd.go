package cli

import (
	"fmt"
	"strings"

	"github.com/spf13/cobra"

	"njust-cli/internal/out"
	"njust-cli/internal/report"
)

func newReportCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "report",
		Short: "生成学期报告（六维评分/称号/徽章）",
		RunE:  runReport,
	}
	cmd.Flags().String("input", "", "课表 JSON / xls / html（默认用本地缓存）")
	cmd.Flags().String("term", "", "学期")
	return cmd
}

func runReport(cmd *cobra.Command, args []string) error {
	input, _ := cmd.Flags().GetString("input")
	term, _ := cmd.Flags().GetString("term")
	s, err := app.loadScheduleFromInput(input, term)
	if err != nil {
		return err
	}
	r := report.Build(s, report.Options{Catalog: report.LoadCatalog()})
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), r, nil, nil)
	}
	fmt.Fprintf(out.Stdout, "%s\n", out.Bold("学期报告  "+s.Term))
	fmt.Fprintf(out.Stdout, "称号：%s   难度：%s（%s）   %d 分\n", out.Cyan(r.Title), r.Grade, r.GradeAlias, r.Score)
	fmt.Fprintf(out.Stdout, "%s\n\n", r.Comment)
	t := &out.Table{Headers: []string{"维度", "数值", "等级", "星级"}}
	levelWords := []string{"无", "轻微", "明显", "重度"}
	for _, m := range r.Metrics {
		level := ""
		if m.Level >= 0 && m.Level < len(levelWords) {
			level = levelWords[m.Level]
		}
		t.Rows = append(t.Rows, []string{m.Label, m.Value + m.Unit, level, stars(m.Stars)})
	}
	out.PrintTable(t)
	if len(r.Badges) > 0 {
		fmt.Fprintln(out.Stdout, "\n徽章：")
		for _, b := range r.Badges {
			fmt.Fprintf(out.Stdout, "  • %s —— %s\n", b.Name, b.Detail)
		}
	}
	if len(r.Facts) > 0 {
		fmt.Fprintln(out.Stdout, "\n数据：")
		for _, f := range r.Facts {
			line := "  " + f.Label + "：" + f.Value
			if f.Note != "" {
				line += "（" + f.Note + "）"
			}
			fmt.Fprintln(out.Stdout, line)
		}
	}
	if len(r.Care) > 0 {
		fmt.Fprintln(out.Stdout, "\n提醒：")
		for _, c := range r.Care {
			fmt.Fprintln(out.Stdout, "  • "+c)
		}
	}
	if len(s.Warnings) > 0 {
		fmt.Fprintf(out.Stdout, "\n%s\n", out.Dim(fmt.Sprintf("（课表有 %d 条解析警告，报告可能不完整）", len(s.Warnings))))
	}
	return nil
}

func stars(n int) string {
	if n <= 0 {
		return ""
	}
	return strings.Repeat("★", n) + strings.Repeat("☆", 5-n)
}
