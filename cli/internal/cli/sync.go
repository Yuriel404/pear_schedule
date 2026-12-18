package cli

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/jwc"
	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/stats"
	"njust-cli/internal/week"
)

func newSyncCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "sync",
		Short: "同步课表 / 考试 / 成绩",
		Long:  "登录后从教务抓取当前学期的课表、考试与全部成绩，保存到本地缓存。",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runSync(cmd)
		},
	}
	cmd.Flags().String("term", "", "学期（默认取教务当前学期）")
	return cmd
}

func runSync(cmd *cobra.Command) error {
	sess, err := mustSession()
	if err != nil {
		return err
	}
	if app.Config.Graduate {
		return runGraduateSync(cmd, sess)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	jar, err := sess.Jar()
	if err != nil {
		return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
	}
	client := jwc.New(jar)
	term, _ := cmd.Flags().GetString("term")
	if term == "" {
		_, current, err := client.Terms(ctx)
		if err != nil {
			return mapJwcError(err)
		}
		term = current
	}
	if term == "" {
		term = app.Config.Term
	}
	if term == "" {
		return out.DataErr("无法确定当前学期，请用 --term 指定（例如 --term 2026-2027-1）")
	}

	var warnings []string
	scheduleResult, schedWarnings, err := client.FetchSchedule(ctx, term)
	if err != nil {
		return mapJwcError(err)
	}
	warnings = append(warnings, schedWarnings...)
	if scheduleResult.Term == "" {
		scheduleResult.Term = term
	}
	if err := app.Paths.SaveSchedule(scheduleResult); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存课表失败：%v", err)
	}

	var exams []model.Exam
	if fetched, err := client.FetchExams(ctx, term); err != nil {
		if errors.Is(err, jwc.ErrSessionExpired) {
			return mapJwcError(err)
		}
		warnings = append(warnings, "考试抓取失败："+err.Error())
	} else {
		exams = fetched
		if err := app.Paths.SaveExams(term, exams); err != nil {
			warnings = append(warnings, "考试缓存保存失败："+err.Error())
		}
	}

	var scores []model.Score
	if fetched, err := client.FetchScores(ctx); err != nil {
		if errors.Is(err, jwc.ErrSessionExpired) {
			return mapJwcError(err)
		}
		warnings = append(warnings, "成绩抓取失败："+err.Error())
	} else {
		scores = fetched
		if err := app.Paths.SaveScores(scores); err != nil {
			warnings = append(warnings, "成绩缓存保存失败："+err.Error())
		}
	}

	app.Config.Term = term
	app.Config.Graduate = false
	if scheduleResult.SemesterStart != "" {
		app.Config.SemesterStart = scheduleResult.SemesterStart
		if err := app.Paths.SaveSemesterStart(term, scheduleResult.SemesterStart); err != nil {
			warnings = append(warnings, "校历缓存保存失败："+err.Error())
		}
	} else {
		// 历史学期可能不在周历下拉框里；不能让当前学期的开学日期冒充历史学期。
		app.Config.SemesterStart = ""
		if catalog, err := app.Paths.LoadSemesterDates(); err == nil && catalog != nil {
			if start, ok := week.FindSemesterStart(catalog, term); ok {
				app.Config.SemesterStart = week.FormatDate(start)
			}
		}
		if app.Config.SemesterStart == "" {
			warnings = append(warnings, "未能从教学周历取得该学期的开学日期，按周查看/导出 ICS 时请用 --start-date 指定第 1 周周一")
		}
	}
	if err := app.Paths.SaveConfig(app.Config); err != nil {
		warnings = append(warnings, "配置保存失败："+err.Error())
	}

	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"term": term, "courses": len(scheduleResult.Courses),
			"exams": len(exams), "scores": len(scores),
			"semesterStart": scheduleResult.SemesterStart,
		}, warnings, nil)
	}
	fmt.Fprintf(out.Stdout, "%s 已同步 %s\n", out.Green("✓"), term)
	fmt.Fprintf(out.Stdout, "  课表：%d 门课\n", len(scheduleResult.Courses))
	fmt.Fprintf(out.Stdout, "  考试：%d 场\n", len(exams))
	fmt.Fprintf(out.Stdout, "  成绩：%d 条\n", len(scores))
	if scheduleResult.SemesterStart != "" {
		fmt.Fprintf(out.Stdout, "  开学日期：%s\n", scheduleResult.SemesterStart)
	}
	for _, w := range warnings {
		fmt.Fprintln(out.Stdout, out.Yellow("  ! "+w))
	}
	return nil
}

func mapJwcError(err error) error {
	if err == nil {
		return nil
	}
	switch {
	case errors.Is(err, jwc.ErrSessionExpired):
		return out.AuthExpired("登录已失效").WithHints("重新运行 njust-cli login")
	case errors.Is(err, jwc.ErrUpstream):
		return out.New(out.ExitUnavailable, "UPSTREAM_ERROR", "教务系统返回错误页，请稍后重试").Retryable()
	}
	return out.Wrap(out.ExitUnavailable, "NETWORK_UNREACHABLE", err, "访问教务失败：%v", err)
}

func newExamCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "exam",
		Short: "查看考试安排",
		RunE:  runExam,
	}
	cmd.Flags().String("term", "", "学期")
	cmd.Flags().Bool("refresh", false, "先从教务刷新")
	return cmd
}

func runExam(cmd *cobra.Command, args []string) error {
	if app.Config.Graduate {
		return out.New(out.ExitNoInput, "GRADUATE_EXAM_UNSUPPORTED", "研究生门户暂不支持考试查询").WithHints("可登录研究生门户手动查看")
	}
	term, _ := cmd.Flags().GetString("term")
	refresh, _ := cmd.Flags().GetBool("refresh")
	if term == "" {
		term = app.Config.Term
	}
	if refresh {
		sess, err := mustSession()
		if err != nil {
			return err
		}
		ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
		defer cancel()
		jar, err := sess.Jar()
		if err != nil {
			return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
		}
		exams, err := jwc.New(jar).FetchExams(ctx, term)
		if err != nil {
			return mapJwcError(err)
		}
		if err := app.Paths.SaveExams(term, exams); err != nil {
			return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存考试缓存失败：%v", err)
		}
	}
	exams, err := app.Paths.LoadExams(term)
	if err != nil {
		return out.Wrap(out.ExitNoInput, "NO_EXAMS", err, "%v", err).
			WithHints("运行 njust-cli sync 或 njust-cli exam --refresh")
	}
	if term != "" {
		filtered := exams[:0]
		for _, e := range exams {
			if e.Term == "" || e.Term == term {
				filtered = append(filtered, e)
			}
		}
		exams = filtered
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"term": term, "exams": exams}, nil, nil)
	}
	if len(exams) == 0 {
		fmt.Fprintln(out.Stdout, "暂无考试安排。")
		return nil
	}
	t := &out.Table{Headers: []string{"日期", "时间", "课程", "考场", "座位"}}
	for _, e := range exams {
		t.Rows = append(t.Rows, []string{e.Date, examClock(e), e.Course, e.Location, e.Seat})
	}
	out.PrintTable(t)
	return nil
}

func examClock(e model.Exam) string {
	if e.StartMin == nil || e.EndMin == nil {
		return e.TimeText
	}
	return fmt.Sprintf("%s-%s", week.FormatMinute(*e.StartMin), week.FormatMinute(*e.EndMin))
}

func newScoreCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "score",
		Short: "查看成绩与 GPA",
		RunE:  runScore,
	}
	cmd.Flags().Bool("refresh", false, "先从教务刷新")
	cmd.Flags().Bool("all", false, "显示每次考试记录（而不是每门课最高分）")
	return cmd
}

func runScore(cmd *cobra.Command, args []string) error {
	refresh, _ := cmd.Flags().GetBool("refresh")
	showAll, _ := cmd.Flags().GetBool("all")
	if refresh {
		sess, err := mustSession()
		if err != nil {
			return err
		}
		if app.Config.Graduate {
			if err := refreshGraduateScores(sess); err != nil {
				return err
			}
		} else {
			ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
			defer cancel()
			jar, err := sess.Jar()
			if err != nil {
				return out.Wrap(out.ExitSoftware, "INTERNAL", err, "恢复登录会话失败：%v", err)
			}
			scores, err := jwc.New(jar).FetchScores(ctx)
			if err != nil {
				return mapJwcError(err)
			}
			if err := app.Paths.SaveScores(scores); err != nil {
				return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存成绩缓存失败：%v", err)
			}
		}
	}
	raw, err := app.Paths.LoadScores()
	if err != nil {
		return out.Wrap(out.ExitNoInput, "NO_SCORES", err, "%v", err).
			WithHints("运行 njust-cli sync 或 njust-cli score --refresh")
	}
	merged := stats.MergeScores(raw)
	summary := stats.Summarize(merged)
	display := merged
	if showAll {
		display = raw
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"records": display, "summary": summary, "all": showAll,
		}, nil, nil)
	}
	t := &out.Table{Headers: []string{"学期", "课程", "成绩", "学分", "性质"}}
	for _, s := range display {
		credit := ""
		if s.Credit > 0 {
			credit = fmt.Sprintf("%g", s.Credit)
		}
		note := s.CourseType
		if s.Retake {
			note = strings.TrimSpace(note + "（重修）")
		}
		t.Rows = append(t.Rows, []string{s.Term, s.Course, s.ScoreText, credit, note})
	}
	out.PrintTable(t)
	fmt.Fprintln(out.Stdout)
	fmt.Fprintf(out.Stdout, "课程 %d 门  总学分 %g", summary.CourseCount, summary.TotalCredits)
	if summary.AverageScore != nil {
		fmt.Fprintf(out.Stdout, "  均分 %.1f", *summary.AverageScore)
	}
	if summary.GPA != nil {
		fmt.Fprintf(out.Stdout, "  GPA %.2f", *summary.GPA)
	}
	fmt.Fprintln(out.Stdout)
	return nil
}
