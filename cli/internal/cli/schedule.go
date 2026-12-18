package cli

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"njust-cli/internal/ics"
	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/parse"
	"njust-cli/internal/schedule"
	"njust-cli/internal/ui"
	"njust-cli/internal/week"
)

func newScheduleCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "schedule",
		Short: "查看与导入课表",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runScheduleView(cmd, false)
		},
	}
	cmd.Flags().Int("week", 0, "查看第几周（默认当前周）")
	cmd.Flags().String("date", "", "按日期查看（YYYY-MM-DD，默认今天）")
	cmd.Flags().String("term", "", "学期，如 2026-2027-1（默认取本地配置）")
	cmd.Flags().String("start-date", "", "第 1 周周一（YYYY-MM-DD）；本地没有校历时必须提供")
	cmd.Flags().Bool("refresh", false, "先从教务同步最新课表")

	weekCmd := &cobra.Command{Use: "week", Short: "查看指定周课表", RunE: func(cmd *cobra.Command, args []string) error {
		return runScheduleView(cmd, false)
	}}
	weekCmd.Flags().Int("week", 0, "查看第几周")
	weekCmd.Flags().String("date", "", "按日期查看")
	weekCmd.Flags().String("term", "", "学期")
	weekCmd.Flags().String("start-date", "", "第 1 周周一")

	dayCmd := &cobra.Command{Use: "day", Short: "查看某天课程", RunE: func(cmd *cobra.Command, args []string) error {
		return runScheduleView(cmd, true)
	}}
	dayCmd.Flags().Int("week", 0, "第几周（与 --date 二选一）")
	dayCmd.Flags().String("date", "", "日期（默认今天）")
	dayCmd.Flags().String("term", "", "学期")
	dayCmd.Flags().String("start-date", "", "第 1 周周一")

	listCmd := &cobra.Command{Use: "list", Short: "列出全部课程", RunE: runScheduleList}
	listCmd.Flags().String("term", "", "学期")
	listCmd.Flags().Int("week", 0, "只看某一周有课的课程")

	importCmd := &cobra.Command{
		Use:   "import <文件>",
		Short: "导入课表导出文件（.xls 或教务课表页 .html）",
		Long:  "导入教务「课表打印导出」下载的 .xls，或保存下来的课表页 HTML。\n加 --page 可同时提供课表页 HTML：打印导出给课程+周次，页面列表给精确节次。",
		Args:  cobra.ExactArgs(1),
		RunE:  runScheduleImport,
	}
	importCmd.Flags().String("type", "auto", "文件类型：auto|xls|html")
	importCmd.Flags().String("term", "", "覆盖解析出的学期")
	importCmd.Flags().String("page", "", "额外的课表页 HTML（用于给 xls 补精确节次/中午课）")
	importCmd.Flags().String("out", "", "把解析后的标准课表 JSON 写到指定文件")
	importCmd.Flags().String("start-date", "", "第 1 周周一（YYYY-MM-DD），导入时一并保存，后续导出 ICS 不再需要重复指定")

	icsCmd := &cobra.Command{
		Use:   "ics",
		Short: "导出 .ics 日历文件",
		RunE:  runScheduleICS,
	}
	icsCmd.Flags().String("input", "", "课表 JSON / xls / html（默认用本地缓存）")
	icsCmd.Flags().String("start-date", "", "第 1 周周一（YYYY-MM-DD）")
	icsCmd.Flags().String("out", "", "输出文件（默认打印到终端）")
	icsCmd.Flags().String("style", "newline", "描述样式：newline|inline")
	icsCmd.Flags().String("term", "", "学期")
	icsCmd.Flags().Int("max-week", 0, "最大教学周（默认取课表）")
	icsCmd.Flags().Int("remind", 15, "提前提醒分钟数（0 表示默认 15）")
	icsCmd.Flags().Bool("no-remind", false, "不写提前提醒")

	inspectCmd := &cobra.Command{
		Use:   "inspect-xls <文件>",
		Short: "调试：逐格打印 xls 内容",
		Args:  cobra.ExactArgs(1),
		RunE:  runInspectXLS,
	}

	cmd.AddCommand(weekCmd, dayCmd, listCmd, importCmd, icsCmd, inspectCmd)
	return cmd
}

func (a *App) loadCachedSchedule(term string) (*model.Schedule, error) {
	if term == "" {
		term = a.Config.Term
	}
	s, err := a.Paths.LoadSchedule(term)
	if err != nil {
		return nil, out.Wrap(out.ExitNoInput, "NO_SCHEDULE", err, "%v", err).
			WithHints("先运行 njust-cli sync 抓取", "或 njust-cli schedule import <课表.xls>")
	}
	return s, nil
}

// loadScheduleFromInput 读取 --input 指定的课表（JSON/xls/html）；空则读缓存。
func (a *App) loadScheduleFromInput(input, term string) (*model.Schedule, error) {
	if input == "" {
		return a.loadCachedSchedule(term)
	}
	data, name, err := readInput(input)
	if err != nil {
		return nil, err
	}
	if isJSON(data) {
		var s model.Schedule
		if err := json.Unmarshal(data, &s); err != nil {
			return nil, out.DataErr("课表 JSON 解析失败：%v", err)
		}
		if s.Schema == "" {
			s.Schema = model.SchemaSchedule
		}
		return &s, nil
	}
	return a.parseScheduleBytes(data, name, term, nil)
}

func (a *App) parseScheduleBytes(data []byte, name, term string, page []byte) (*model.Schedule, error) {
	var s *model.Schedule
	if isOLE2(data) {
		xlsData, err := parse.ParseScheduleXLS(data)
		if err != nil {
			return nil, out.Wrap(out.ExitData, "PARSE_FORMAT", err, "解析打印导出 xls 失败：%v", err).
				WithHints("确认文件是教务「课表打印导出」下载的 .xls", "若其实是网页，请另存为 HTML 后用 --type html 导入")
		}
		if page != nil {
			s, _, err = schedule.MergeXLSHTML(xlsData, page)
		} else {
			s = schedule.FromXLS(xlsData)
		}
		if err != nil {
			return nil, out.Wrap(out.ExitData, "PARSE_FORMAT", err, "融合课表失败：%v", err)
		}
	} else if looksLikeHTML(data) {
		var warnings []string
		var err error
		s, warnings, err = schedule.FromHTML(data)
		if err != nil {
			return nil, out.Wrap(out.ExitData, "PARSE_FORMAT", err, "解析课表页失败：%v", err).
				WithHints("确认保存的是登录后的教务课表页（含 #kbtable 或 #dataList）")
		}
		s.Warnings = append(s.Warnings, warnings...)
	} else {
		return nil, out.DataErr("无法识别文件类型 %q：既不是 xls 也不是 HTML", name)
	}
	if term != "" {
		s.Term = term
	}
	if s.Term == "" {
		s.Term = a.Config.Term
	}
	s.SectionTimes = week.SectionTimes()
	if s.SemesterStart == "" && app.Config.SemesterStart != "" && (app.Config.Term == "" || app.Config.Term == s.Term) {
		s.SemesterStart = app.Config.SemesterStart
	}
	return s, nil
}

func runScheduleImport(cmd *cobra.Command, args []string) error {
	input := args[0]
	typ, _ := cmd.Flags().GetString("type")
	term, _ := cmd.Flags().GetString("term")
	pagePath, _ := cmd.Flags().GetString("page")
	outPath, _ := cmd.Flags().GetString("out")
	startRaw, _ := cmd.Flags().GetString("start-date")

	data, name, err := readInput(input)
	if err != nil {
		return err
	}
	actualType := typ
	if actualType == "auto" {
		switch {
		case isOLE2(data):
			actualType = "xls"
		case looksLikeHTML(data):
			actualType = "html"
		case isJSON(data):
			actualType = "json"
		default:
			return out.DataErr("无法识别 %q 的类型（既不是 xls、HTML，也不是课表 JSON）", name)
		}
	}
	if actualType == "json" {
		return out.Usage("--type json 请直接用 njust-cli schedule ics --input <json>")
	}
	var page []byte
	if pagePath != "" {
		page, _, err = readInput(pagePath)
		if err != nil {
			return err
		}
	}
	if page != nil && actualType != "xls" {
		return out.Usage("--page 只能与 xls 一起用：打印导出给周次，页面列表给精确节次")
	}
	s, err := app.parseScheduleBytes(data, name, term, page)
	if err != nil {
		return err
	}
	if s.Term == "" {
		return out.DataErr("无法从文件中读出学期，请用 --term 指定（例如 --term 2026-2027-1）")
	}
	if strings.TrimSpace(startRaw) != "" {
		start, err := week.ParseDate(startRaw)
		if err != nil {
			return out.Usage("--start-date 格式不正确：%v", err)
		}
		s.SemesterStart = week.FormatDate(start)
	}
	if err := app.Paths.SaveSchedule(s); err != nil {
		return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "保存课表缓存失败：%v", err)
	}
	if s.SemesterStart != "" {
		if err := app.Paths.SaveSemesterStart(s.Term, s.SemesterStart); err != nil {
			fmt.Fprintln(out.Stderr, out.Yellow("  ! 校历缓存保存失败："+err.Error()))
		}
	}
	// 学期变了就顺手更新配置，后续命令不用再带 --term。
	if app.Config.Term != s.Term {
		app.Config.Term = s.Term
	}
	if app.Config.Term == s.Term && s.SemesterStart != "" {
		app.Config.SemesterStart = s.SemesterStart
	}
	_ = app.Paths.SaveConfig(app.Config)
	if outPath != "" {
		payload, err := json.MarshalIndent(s, "", "  ")
		if err != nil {
			return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "序列化课表失败")
		}
		if err := os.WriteFile(outPath, append(payload, '\n'), 0o644); err != nil {
			return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "写入 %s 失败：%v", outPath, err)
		}
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), s, s.Warnings, map[string]any{"out": outPath})
	}
	fmt.Fprintf(out.Stdout, "%s 已导入课表：%s，%d 门课\n", out.Green("✓"), s.Term, len(s.Courses))
	if len(s.Warnings) > 0 {
		for _, w := range s.Warnings {
			fmt.Fprintln(out.Stdout, out.Yellow("  ! "+w))
		}
	}
	fmt.Fprintln(out.Stdout)
	out.PrintTable(&out.Table{Headers: []string{"星期", "节次", "课程", "教师", "地点", "周次"}, Rows: courseRows(s.Courses)})
	if outPath != "" {
		fmt.Fprintf(out.Stdout, "\n标准课表 JSON 已写入 %s\n", outPath)
	}
	return nil
}

func courseRows(courses []model.Course) [][]string {
	var rows [][]string
	for _, c := range courses {
		section := fmt.Sprintf("%d-%d", c.StartSection, c.EndSection())
		if c.SectionCount <= 1 {
			section = fmt.Sprintf("%d", c.StartSection)
		}
		weeks := week.FormatWeeks(c.Weeks)
		if weeks == "" {
			weeks = "每周"
		}
		if c.WeeksUnconfirmed {
			weeks = "待确认"
		}
		if c.SectionRangeUnconfirmed {
			section = "约" + section
		}
		rows = append(rows, []string{week.WeekdayNames[c.DayIndex], section, c.Title, c.Teacher, c.Location, weeks})
	}
	return rows
}

func runScheduleView(cmd *cobra.Command, showDay bool) error {
	term, _ := cmd.Flags().GetString("term")
	weekNo, _ := cmd.Flags().GetInt("week")
	dateRaw, _ := cmd.Flags().GetString("date")
	startRaw, _ := cmd.Flags().GetString("start-date")
	refresh, _ := cmd.Flags().GetBool("refresh")
	if refresh {
		if err := runSync(cmd); err != nil {
			return err
		}
	}
	s, err := app.loadCachedSchedule(term)
	if err != nil {
		return err
	}
	start, err := resolveStartDate(s, startRaw)
	if err != nil {
		return err
	}
	var date time.Time
	if dateRaw != "" {
		date, err = week.ParseDate(dateRaw)
		if err != nil {
			return out.Usage("%v", err)
		}
	} else {
		date = time.Now().In(week.Shanghai)
	}
	if weekNo == 0 {
		weekNo = week.WeekForDate(start, date)
	}
	if weekNo < 1 {
		return out.New(out.ExitData, "NOT_IN_TERM", "按开学日期 %s 计算，%s 不在学期内（第 %d 周）", week.FormatDate(start), week.FormatDate(date), weekNo).
			WithHints("用 --start-date 指定第 1 周周一", "用 --week 直接指定周次")
	}
	if out.JSONMode {
		active := make([]model.Course, 0)
		for _, c := range s.Courses {
			if c.ActiveInWeek(weekNo) {
				active = append(active, c)
			}
		}
		data := map[string]any{
			"term": s.Term, "week": weekNo, "semesterStart": week.FormatDate(start),
			"courses": active, "warnings": s.Warnings,
		}
		if showDay {
			dayIndex := int(date.Weekday()+6) % 7
			dayCourses := make([]model.Course, 0)
			for _, c := range active {
				if c.DayIndex == dayIndex {
					dayCourses = append(dayCourses, c)
				}
			}
			data["date"] = week.FormatDate(date)
			data["dayIndex"] = dayIndex
			data["courses"] = dayCourses
		}
		return out.EmitSuccess(cmd.CommandPath(), data, s.Warnings, nil)
	}
	if showDay {
		dayIndex := int(date.Weekday()+6) % 7
		fmt.Fprint(out.Stdout, ui.RenderDay(s, weekNo, dayIndex, start))
		return nil
	}
	fmt.Fprint(out.Stdout, ui.RenderWeek(s, weekNo, start))
	if len(s.Courses) == 0 {
		fmt.Fprintln(out.Stdout, out.Dim("（本学期课表为空：教务系统里没有排课记录）"))
	}
	return nil
}

func resolveStartDate(s *model.Schedule, flagValue string) (time.Time, error) {
	candidates := []string{flagValue, s.SemesterStart}
	if app.Config != nil && (s.Term == "" || app.Config.Term == s.Term) {
		candidates = append(candidates, app.Config.SemesterStart)
	}
	for _, c := range candidates {
		if strings.TrimSpace(c) == "" {
			continue
		}
		t, err := week.ParseDate(c)
		if err != nil {
			return time.Time{}, out.Usage("%v", err)
		}
		return t, nil
	}
	// 最后尝试本地云端校历缓存。
	if catalog, err := app.Paths.LoadSemesterDates(); err == nil && catalog != nil {
		if t, ok := week.FindSemesterStart(catalog, s.Term); ok {
			return t, nil
		}
	}
	return time.Time{}, out.New(out.ExitConfig, "SEMESTER_START_MISSING", "缺少开学日期，无法把周次换算成日期").
		WithHints("用 --start-date YYYY-MM-DD 指定第 1 周周一（例如 2026-08-24）", "或 njust-cli config set semesterStart YYYY-MM-DD")
}

func runScheduleList(cmd *cobra.Command, args []string) error {
	term, _ := cmd.Flags().GetString("term")
	weekNo, _ := cmd.Flags().GetInt("week")
	s, err := app.loadCachedSchedule(term)
	if err != nil {
		return err
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), s, s.Warnings, nil)
	}
	fmt.Fprintf(out.Stdout, "%s  %d 门课\n\n", s.Term, len(s.Courses))
	t := &out.Table{Headers: []string{"星期", "节次", "课程", "教师", "地点", "周次"}, Rows: courseRows(s.Courses)}
	if weekNo > 0 {
		t = &out.Table{Headers: []string{"星期", "节次", "课程", "教师", "地点", "周次"}}
		for _, c := range s.Courses {
			if !c.ActiveInWeek(weekNo) {
				continue
			}
			row := courseRows([]model.Course{c})
			t.Rows = append(t.Rows, row...)
		}
	}
	out.PrintTable(t)
	return nil
}

func runScheduleICS(cmd *cobra.Command, args []string) error {
	input, _ := cmd.Flags().GetString("input")
	startRaw, _ := cmd.Flags().GetString("start-date")
	outPath, _ := cmd.Flags().GetString("out")
	style, _ := cmd.Flags().GetString("style")
	term, _ := cmd.Flags().GetString("term")
	maxWeek, _ := cmd.Flags().GetInt("max-week")
	remind, _ := cmd.Flags().GetInt("remind")
	noRemind, _ := cmd.Flags().GetBool("no-remind")
	s, err := app.loadScheduleFromInput(input, term)
	if err != nil {
		return err
	}
	start, err := resolveStartDate(s, startRaw)
	if err != nil {
		return err
	}
	if maxWeek > 0 {
		s.MaxWeek = maxWeek
	}
	if noRemind {
		remind = -1
	}
	res, err := ics.Build(s, start, ics.Options{DescriptionStyle: style, RemindMinutes: remind})
	if err != nil {
		return out.Wrap(out.ExitData, "ICS_BUILD_FAILED", err, "%v", err)
	}
	if outPath != "" {
		if err := os.WriteFile(outPath, []byte(res.Text), 0o644); err != nil {
			return out.Wrap(out.ExitIO, "SAVE_FAILED", err, "写入 %s 失败：%v", outPath, err)
		}
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{
			"events": res.Events, "skipped": res.Skipped, "out": outPath, "startDate": week.FormatDate(start),
		}, res.Warnings, nil)
	}
	if outPath != "" {
		fmt.Fprintf(out.Stdout, "%s 已生成 %s（%d 个日程）\n", out.Green("✓"), outPath, res.Events)
	} else {
		fmt.Fprint(out.Stdout, res.Text)
	}
	for _, w := range res.Warnings {
		fmt.Fprintln(out.Stderr, out.Yellow("提示："+w))
	}
	return nil
}

func runInspectXLS(cmd *cobra.Command, args []string) error {
	data, name, err := readInput(args[0])
	if err != nil {
		return err
	}
	rows, err := parse.InspectXLSCells(data)
	if err != nil {
		return out.Wrap(out.ExitData, "PARSE_FORMAT", err, "读取 %s 失败：%v", name, err)
	}
	if out.JSONMode {
		return out.EmitSuccess(cmd.CommandPath(), map[string]any{"file": name, "cells": rows}, nil, nil)
	}
	for _, row := range rows {
		fmt.Fprintln(out.Stdout, row)
	}
	return nil
}

func readInput(path string) ([]byte, string, error) {
	if path == "-" {
		data, err := io.ReadAll(os.Stdin)
		if err != nil {
			return nil, "stdin", out.Wrap(out.ExitIO, "READ_FAILED", err, "读取 stdin 失败：%v", err)
		}
		return data, "stdin", nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, path, out.NoInput("文件不存在：%s", path)
		}
		return nil, path, out.Wrap(out.ExitIO, "READ_FAILED", err, "读取 %s 失败：%v", path, err)
	}
	return data, path, nil
}

func isOLE2(data []byte) bool {
	return len(data) >= 8 && data[0] == 0xD0 && data[1] == 0xCF && data[2] == 0x11 && data[3] == 0xE0 &&
		data[4] == 0xA1 && data[5] == 0xB1 && data[6] == 0x1A && data[7] == 0xE1
}

func looksLikeHTML(data []byte) bool {
	head := strings.ToLower(string(data))
	if len(head) > 4096 {
		head = head[:4096]
	}
	return strings.Contains(head, "<html") || strings.Contains(head, "<!doctype html") ||
		strings.Contains(head, "<table") || strings.Contains(head, "kbtable") || strings.Contains(head, "datalist")
}

func isJSON(data []byte) bool {
	trimmed := strings.TrimSpace(string(data))
	return strings.HasPrefix(trimmed, "{") || strings.HasPrefix(trimmed, "[")
}
