package cli

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/session"
	"njust-cli/internal/week"
	"njust-cli/internal/yjs"
)

// runGraduateSync 是研究生门户的同步分支：课表 + 成绩（暂无考试查询）。
func runGraduateSync(cmd *cobra.Command, sess *session.Data) error {
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	client := yjs.New(jar, app.Config.StudentID)
	if err := client.Discover(ctx); err != nil {
		return mapGraduateError(err)
	}
	terms, current, err := client.Terms(ctx)
	if err != nil {
		return mapGraduateError(err)
	}
	termFlag, _ := cmd.Flags().GetString("term")
	native := ""
	if termFlag != "" {
		native = yjs.NativeTerm(termFlag)
		if native == "" {
			native = termFlag
		}
		if !containsString(terms, native) {
			return out.DataErr("研究生门户没有学期「%s」（可用：%s）", termFlag, strings.Join(firstN(terms, 8), "、"))
		}
	}
	if native == "" {
		native = current
	}

	var warnings []string
	s, fetchWarnings, err := client.FetchSchedule(ctx, native)
	if err != nil {
		return mapGraduateError(err)
	}
	warnings = append(warnings, fetchWarnings...)
	if calendarURL := s.Meta["calendarUrl"]; calendarURL != "" {
		if start, ok, err := client.FetchSemesterStart(ctx, calendarURL, s.Meta["semesterName"]); err == nil && ok {
			s.SemesterStart = week.FormatDate(start)
			if err := app.Paths.SaveSemesterStart(s.Term, s.SemesterStart); err != nil {
				warnings = append(warnings, "校历缓存保存失败："+err.Error())
			}
		}
	}
	if err := app.Paths.SaveSchedule(s); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存课表失败：%v", err)
	}

	scores, scoreErr := client.FetchScores(ctx)
	if scoreErr != nil {
		if errors.Is(scoreErr, yjs.ErrSessionExpired) {
			return mapGraduateError(scoreErr)
		}
		warnings = append(warnings, "成绩抓取失败："+scoreErr.Error())
	} else if err := app.Paths.SaveScores(scores); err != nil {
		warnings = append(warnings, "成绩缓存保存失败："+err.Error())
	}

	app.Config.Term = s.Term
	app.Config.SemesterStart = s.SemesterStart
	app.Config.Graduate = true
	if err := app.Paths.SaveConfig(app.Config); err != nil {
		warnings = append(warnings, "配置保存失败："+err.Error())
	}
	warnings = append(warnings, "研究生门户暂不支持考试查询")

	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"term": s.Term, "semesterName": s.Meta["semesterName"],
			"courses": len(s.Courses), "scores": len(scores),
			"semesterStart": s.SemesterStart, "graduate": true,
		}, warnings, nil)
	}
	fmt.Fprintf(out.Stdout, "%s 已同步 %s（%s）\n", out.Green("✓"), s.Term, s.Meta["semesterName"])
	fmt.Fprintf(out.Stdout, "  课表：%d 门课\n", len(s.Courses))
	fmt.Fprintf(out.Stdout, "  成绩：%d 条\n", len(scores))
	if s.SemesterStart != "" {
		fmt.Fprintf(out.Stdout, "  开学日期：%s\n", s.SemesterStart)
	}
	for _, w := range warnings {
		fmt.Fprintln(out.Stdout, out.Yellow("  ! "+w))
	}
	return nil
}

func mapGraduateError(err error) error {
	if err == nil {
		return nil
	}
	if errors.Is(err, yjs.ErrSessionExpired) {
		return out.AuthExpired("研究生门户登录已失效").WithHints("重新运行 njust-cli login")
	}
	return out.Wrap(out.ExitUnavailable, "GRADUATE_PORTAL_FAILED", err, "访问研究生门户失败：%v", err)
}

func containsString(list []string, target string) bool {
	for _, item := range list {
		if item == target {
			return true
		}
	}
	return false
}

func firstN(list []string, n int) []string {
	if len(list) <= n {
		return list
	}
	return list[:n]
}

// graduateScheduleTerm 返回当前研究生课表学期（供其他命令判断）。
func graduateScheduleTerm(s *model.Schedule) string {
	if s == nil {
		return ""
	}
	return s.Term
}
