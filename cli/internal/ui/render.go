// Package ui 负责把数据渲染成学生看得懂的终端内容。
package ui

import (
	"fmt"
	"strings"
	"time"

	"github.com/mattn/go-runewidth"

	"njust-cli/internal/model"
	"njust-cli/internal/out"
	"njust-cli/internal/week"
)

const cellWidth = 11

// RenderWeek 渲染第 week 周的课表网格。
//
// termStart 为零值时只显示周几，不显示日期。
func RenderWeek(s *model.Schedule, weekNo int, termStart time.Time) string {
	if s == nil {
		return "（没有课表数据）\n"
	}
	var b strings.Builder
	title := fmt.Sprintf("第 %d 周课表", weekNo)
	if s.Term != "" {
		title += "  " + s.Term
	}
	if !termStart.IsZero() {
		title += fmt.Sprintf("  %s ~ %s", week.FormatDate(week.DateForWeekDay(termStart, weekNo, 0)), week.FormatDate(week.DateForWeekDay(termStart, weekNo, 6)))
	}
	b.WriteString(out.Bold(title) + "\n\n")

	// 表头：周一 … 周日（附日期）。
	b.WriteString(padRight("", 9))
	for day := 0; day < 7; day++ {
		header := week.WeekdayNames[day]
		if !termStart.IsZero() {
			header += " " + week.DateForWeekDay(termStart, weekNo, day).Format("01-02")
		}
		b.WriteString(padRight(header, cellWidth+1))
	}
	b.WriteString("\n")

	for section := 1; section <= 14; section++ {
		label := fmt.Sprintf("%2d", section)
		if section == 14 {
			label = "网课"
		} else if start, ok := week.SectionStart(section); ok {
			label = start
		}
		b.WriteString(padRight(label, 9))
		for day := 0; day < 7; day++ {
			b.WriteString(padRight(cellText(s, day, section, weekNo), cellWidth))
			b.WriteString(" ")
		}
		b.WriteString("\n")
	}
	b.WriteString("\n")
	if len(s.Warnings) > 0 {
		b.WriteString(out.Yellow(fmt.Sprintf("提示：%d 条解析警告（课程可能缺周次/节次）\n", len(s.Warnings))))
	}
	b.WriteString(out.Dim("说明：格内为该节开始的课程；┆ 表示同一门课延续。\n"))
	return b.String()
}

func cellText(s *model.Schedule, day, section, weekNo int) string {
	var titles []string
	for _, c := range s.Courses {
		if c.DayIndex != day || !c.ActiveInWeek(weekNo) {
			continue
		}
		end := c.StartSection + c.SectionCount - 1
		if section < c.StartSection || section > end {
			continue
		}
		if section == c.StartSection {
			titles = append(titles, shortTitle(c.Title, cellWidth))
		} else {
			titles = append(titles, "┆")
		}
	}
	if len(titles) == 0 {
		return ""
	}
	outText := strings.Join(titles, "/")
	return runewidth.Truncate(outText, cellWidth, "…")
}

// RenderDay 渲染某天（0=周一）的课程列表。
func RenderDay(s *model.Schedule, weekNo int, dayIndex int, termStart time.Time) string {
	if s == nil {
		return "（没有课表数据）\n"
	}
	var b strings.Builder
	header := "第 " + fmt.Sprintf("%d", weekNo) + " 周 " + week.WeekdayNames[dayIndex]
	if !termStart.IsZero() {
		header += "  " + week.FormatDate(week.DateForWeekDay(termStart, weekNo, dayIndex))
	}
	b.WriteString(out.Bold(header) + "\n")
	var lines []string
	for _, c := range s.Courses {
		if c.DayIndex != dayIndex || !c.ActiveInWeek(weekNo) {
			continue
		}
		startClock := "网课"
		if st, ok := week.SectionStart(c.StartSection); ok && st != "" {
			startClock = st
		}
		endClock := ""
		if et, ok := week.SectionEnd(c.StartSection + c.SectionCount - 1); ok && et != "" {
			endClock = "-" + et
		}
		loc := ""
		if c.Location != "" {
			loc = "  @" + c.Location
		}
		teacher := ""
		if c.Teacher != "" {
			teacher = "  " + c.Teacher
		}
		lines = append(lines, fmt.Sprintf("%5s%s  %s%s%s", startClock, endClock, c.Title, teacher, loc))
	}
	if len(lines) == 0 {
		b.WriteString("今天没有课，休息一下吧。\n")
		return b.String()
	}
	for _, line := range lines {
		b.WriteString("  " + line + "\n")
	}
	return b.String()
}

// RenderCourses 渲染课程列表表格。
func RenderCourses(courses []model.Course, weekNo int) string {
	t := &out.Table{Headers: []string{"星期", "节次", "课程", "教师", "地点", "周次"}}
	for _, c := range courses {
		if weekNo > 0 && !c.ActiveInWeek(weekNo) {
			continue
		}
		day := "?"
		if c.DayIndex >= 0 && c.DayIndex < 7 {
			day = week.WeekdayNames[c.DayIndex]
		}
		section := fmt.Sprintf("%d-%d", c.StartSection, c.StartSection+c.SectionCount-1)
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
		t.Rows = append(t.Rows, []string{day, section, c.Title, c.Teacher, c.Location, weeks})
	}
	return t.Render()
}

// RenderTerms 渲染学期列表。
func RenderTerms(terms []model.Term) string {
	t := &out.Table{Headers: []string{"学期", "名称", "开学日期", "当前"}}
	for _, term := range terms {
		current := ""
		if term.Current {
			current = "★"
		}
		t.Rows = append(t.Rows, []string{term.ID, term.Name, term.StartDate, current})
	}
	return t.Render()
}

func padRight(s string, width int) string {
	gap := width - runewidth.StringWidth(s)
	if gap <= 0 {
		return s
	}
	return s + strings.Repeat(" ", gap)
}

func shortTitle(s string, width int) string {
	return runewidth.Truncate(s, width, "…")
}
