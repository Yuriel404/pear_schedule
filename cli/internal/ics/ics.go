// Package ics 生成标准 iCalendar（.ics）文件。
//
// 规则与 App 的 lib/services/calendar_export_service.dart 对齐：
// 每门课 × 每个有效周一个 VEVENT，不用 RRULE；时间写 Asia/Shanghai 墙钟。
package ics

import (
	"fmt"
	"sort"
	"strings"
	"time"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

// Options 控制导出行为。
type Options struct {
	// Now 为 DTSTAMP 时间；零值取当前时间。
	Now time.Time
	// DescriptionStyle: newline（默认）| inline。
	DescriptionStyle string
	// RemindMinutes 提前提醒分钟数；默认 15，0 表示不提醒。
	RemindMinutes int
	// MaxEvents 事件上限，默认 3000。
	MaxEvents int
	ProductID string
	Owner     string
}

// Result 是导出结果。
type Result struct {
	Text     string
	Events   int
	Warnings []string
	Skipped  int
}

const (
	defaultProductID = "-//NJUST-OpenLib//PearSchedule//CN"
	maxWeek          = 25
)

// Build 把课表导出为 .ics 文本。termStart 是第 1 周周一。
func Build(s *model.Schedule, termStart time.Time, opts Options) (*Result, error) {
	if s == nil {
		return nil, fmt.Errorf("没有课表数据")
	}
	if termStart.IsZero() {
		return nil, fmt.Errorf("缺少开学日期，无法把周次换算成具体日期（用 --start-date 指定第 1 周周一）")
	}
	if opts.Now.IsZero() {
		opts.Now = time.Now()
	}
	if opts.MaxEvents <= 0 {
		opts.MaxEvents = 3000
	}
	if opts.ProductID == "" {
		opts.ProductID = defaultProductID
	}
	// 默认提前 15 分钟；-1 表示显式关闭提醒。
	if opts.RemindMinutes == 0 {
		opts.RemindMinutes = 15
	}
	if opts.RemindMinutes < 0 {
		opts.RemindMinutes = 0
	}
	style := opts.DescriptionStyle
	if style != "inline" {
		style = "newline"
	}

	type event struct {
		sortKey string
		lines   []string
	}
	var events []event
	var warnings []string
	skipped := 0
	for _, c := range s.Courses {
		if c.DayIndex < 0 || c.DayIndex > 6 {
			skipped++
			continue
		}
		weeks := effectiveWeeks(c)
		if len(weeks) == 0 {
			skipped++
			warnings = append(warnings, fmt.Sprintf("课程「%s」没有可导出的周次，已跳过", c.Title))
			continue
		}
		startMin, endMin, timed := courseMinutes(c)
		allDay := !timed
		for _, w := range weeks {
			day := week.DateForWeekDay(termStart, w, clampDay(c.DayIndex))
			summary := strings.TrimSpace(c.Title)
			if summary == "" {
				summary = "课程"
			}
			lines := []string{"BEGIN:VEVENT", "UID:" + uidOf(c, w), "DTSTAMP:" + opts.Now.UTC().Format("20060102T150405Z")}
			if allDay {
				lines = append(lines,
					"DTSTART;VALUE=DATE:"+day.Format("20060102"),
					"DTEND;VALUE=DATE:"+day.AddDate(0, 0, 1).Format("20060102"))
			} else {
				startTime := time.Date(day.Year(), day.Month(), day.Day(), startMin/60, startMin%60, 0, 0, week.Shanghai)
				endTime := time.Date(day.Year(), day.Month(), day.Day(), endMin/60, endMin%60, 0, 0, week.Shanghai)
				lines = append(lines,
					"DTSTART;TZID=Asia/Shanghai:"+startTime.Format("20060102T150405"),
					"DTEND;TZID=Asia/Shanghai:"+endTime.Format("20060102T150405"))
			}
			lines = append(lines, "SUMMARY:"+escapeText(summary, false))
			if c.Location != "" {
				lines = append(lines, "LOCATION:"+escapeText(c.Location, false))
			}
			lines = append(lines, "DESCRIPTION:"+escapeText(describe(c, w, startMin, endMin, timed, style), true))
			lines = append(lines, "TRANSP:OPAQUE")
			if opts.RemindMinutes > 0 && !allDay {
				lines = append(lines,
					"BEGIN:VALARM",
					"ACTION:DISPLAY",
					"DESCRIPTION:"+escapeText(summary+" 即将开始", false),
					fmt.Sprintf("TRIGGER:-PT%dM", opts.RemindMinutes),
					"END:VALARM")
			}
			lines = append(lines, "END:VEVENT")
			events = append(events, event{sortKey: fmt.Sprintf("%s%05d", day.Format("20060102"), startMin), lines: lines})
		}
	}
	if len(events) > opts.MaxEvents {
		return nil, fmt.Errorf("事件过多（%d 条，上限 %d 条），请缩小导出范围", len(events), opts.MaxEvents)
	}
	sort.SliceStable(events, func(i, j int) bool { return events[i].sortKey < events[j].sortKey })

	var b strings.Builder
	writeLine(&b, "BEGIN:VCALENDAR")
	writeLine(&b, "VERSION:2.0")
	writeLine(&b, "PRODID:"+opts.ProductID)
	writeLine(&b, "CALSCALE:GREGORIAN")
	writeLine(&b, "METHOD:PUBLISH")
	writeLine(&b, "X-WR-CALNAME:"+escapeText(calendarName(s, opts.Owner), false))
	writeLine(&b, "X-WR-TIMEZONE:Asia/Shanghai")
	writeLine(&b, "BEGIN:VTIMEZONE")
	writeLine(&b, "TZID:Asia/Shanghai")
	writeLine(&b, "BEGIN:STANDARD")
	writeLine(&b, "DTSTART:19700101T000000")
	writeLine(&b, "TZOFFSETFROM:+0800")
	writeLine(&b, "TZOFFSETTO:+0800")
	writeLine(&b, "TZNAME:CST")
	writeLine(&b, "END:STANDARD")
	writeLine(&b, "END:VTIMEZONE")
	for _, e := range events {
		for _, line := range e.lines {
			writeLine(&b, line)
		}
	}
	writeLine(&b, "END:VCALENDAR")
	return &Result{Text: b.String(), Events: len(events), Warnings: warnings, Skipped: skipped}, nil
}

// effectiveWeeks 过滤 1..25 的周次；空周次按全学期（1..maxWeek）。
func effectiveWeeks(c model.Course) []int {
	if len(c.Weeks) == 0 {
		out := make([]int, 0, maxWeek)
		for w := 1; w <= maxWeek; w++ {
			out = append(out, w)
		}
		return out
	}
	seen := map[int]bool{}
	var out []int
	for _, w := range c.Weeks {
		if w < 1 || w > maxWeek || seen[w] {
			continue
		}
		seen[w] = true
		out = append(out, w)
	}
	sort.Ints(out)
	return out
}

// courseMinutes 返回起止分钟；timed=false 表示全天（第 14 节网课或跨入网课）。
func courseMinutes(c model.Course) (start, end int, timed bool) {
	if c.ClockStartMinute != nil && c.ClockEndMinute != nil && *c.ClockEndMinute > *c.ClockStartMinute {
		return *c.ClockStartMinute, *c.ClockEndMinute, true
	}
	startSection := c.StartSection
	if startSection < 1 {
		startSection = 1
	}
	if startSection > 13 {
		startSection = 13
	}
	last := c.StartSection + c.SectionCount - 1
	if last < startSection {
		last = startSection
	}
	if last > 13 {
		return 0, 0, false
	}
	s, ok1 := week.SectionStartMinute(startSection)
	e, ok2 := week.SectionEndMinute(last)
	if !ok1 || !ok2 {
		return 0, 0, false
	}
	return s, e, true
}

func describe(c model.Course, w, startMin, endMin int, timed bool, style string) string {
	var parts []string
	parts = append(parts, fmt.Sprintf("第 %d 周 %s", w, week.WeekdayNames[clampDay(c.DayIndex)]))
	parts = append(parts, sectionLabel(c, timed, startMin, endMin))
	if c.Teacher != "" {
		parts = append(parts, "教师："+c.Teacher)
	}
	if c.Location != "" {
		parts = append(parts, "地点："+c.Location)
	}
	if note := noteForWeek(c, w); note != "" {
		parts = append(parts, "备注："+note)
	}
	if style == "inline" {
		return strings.Join(parts, "  ")
	}
	return strings.Join(parts, "\n")
}

func sectionLabel(c model.Course, timed bool, startMin, endMin int) string {
	start := c.StartSection
	if start < 1 {
		start = 1
	}
	last := c.StartSection + c.SectionCount - 1
	if last < start {
		last = start
	}
	if !timed {
		return fmt.Sprintf("第 %d 节", start)
	}
	if start > 13 {
		start = 13
	}
	if last > 13 {
		last = 13
	}
	return fmt.Sprintf("第 %d-%d 节", start, last)
}

func noteForWeek(c model.Course, w int) string {
	if c.WeekNotes != nil {
		if note, ok := c.WeekNotes[fmt.Sprintf("%d", w)]; ok {
			return strings.TrimSpace(note)
		}
	}
	return strings.TrimSpace(c.Note)
}

func calendarName(s *model.Schedule, owner string) string {
	name := "梨课程课表"
	if s.Term != "" {
		name += " " + s.Term
	}
	if owner != "" {
		name += "（" + owner + "）"
	}
	return name
}

// uidOf 与 App 一致：<清洗后的课程标识>-w<周次>@njust-schedule。
func uidOf(c model.Course, weekNo int) string {
	body := sanitizeUID(c.ID)
	if body == "" {
		body = sanitizeUID(strings.TrimSpace(c.Title))
	}
	if body == "" || body == "-" {
		body = "course"
	}
	return fmt.Sprintf("%s-w%d@njust-schedule", body, weekNo)
}

func sanitizeUID(s string) string {
	var b strings.Builder
	for _, r := range s {
		if (r >= 'A' && r <= 'Z') || (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '.' || r == '_' || r == '-' {
			b.WriteRune(r)
		} else {
			b.WriteRune('-')
		}
	}
	return b.String()
}

// escapeText 按 RFC 5545 转义：先处理换行，再转义反斜杠、分号、逗号。
func escapeText(s string, multiline bool) string {
	s = strings.ReplaceAll(s, "\r\n", "\n")
	s = strings.ReplaceAll(s, "\r", "\n")
	if multiline {
		s = strings.ReplaceAll(s, "\n", "\x00")
	} else {
		s = strings.ReplaceAll(s, "\n", " ")
	}
	replacer := strings.NewReplacer("\\", "\\\\", ";", "\\;", ",", "\\,")
	s = replacer.Replace(s)
	if multiline {
		s = strings.ReplaceAll(s, "\x00", "\\n")
	}
	return s
}

func writeLine(b *strings.Builder, line string) {
	b.WriteString(foldLine(line))
	b.WriteString("\r\n")
}

// foldLine 按 75 字节折行：首行最多 75 字节，续行总长最多 75 字节（含行首空格）。
func foldLine(line string) string {
	const limit = 75
	if len(line) <= limit {
		return line
	}
	var b strings.Builder
	lineBytes := 0
	first := true
	for _, r := range line {
		size := runeBytes(r)
		max := limit
		if !first {
			max = limit - 1 // 续行行首还要放一个空格
		}
		if lineBytes+size > max {
			b.WriteString("\r\n ")
			lineBytes = 0
			first = false
		}
		b.WriteRune(r)
		lineBytes += size
	}
	return b.String()
}

func runeBytes(r rune) int {
	switch {
	case r < 0x80:
		return 1
	case r < 0x800:
		return 2
	case r < 0x10000:
		return 3
	default:
		return 4
	}
}

func clampDay(d int) int {
	if d < 0 {
		return 0
	}
	if d > 6 {
		return 6
	}
	return d
}
