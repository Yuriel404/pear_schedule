// Package ics 把课表渲染成 iCalendar 文件，并管理短链的存储与过期。
package ics

import (
	"errors"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"njshare/internal/schedule"
)

// MaxEvents 限制单个文件的事件数，防止一次分享生成过大的日历。
const MaxEvents = 3000

// cst 是中国标准时间。中国不实行夏令时，用固定偏移即可，避免为 VTIMEZONE
// 引入不必要的复杂度；输出一律转成 UTC，接收方不需要解析时区定义。
var cst = time.FixedZone("CST", 8*3600)

// RenderOptions 是渲染所需的上下文。
type RenderOptions struct {
	// Code 用于生成稳定的 UID，同一份分享重复渲染不会让接收方重复导入。
	Code string
	// Title 是日历名称，通常取学期名。
	Title string
	// StartDate 是第 1 周周一。
	StartDate time.Time
	// Now 用于 DTSTAMP，零值取当前时间。
	Now time.Time
	// UIDDomain 是 UID 后缀，通常用服务域名。
	UIDDomain string
}

// RenderResult 是渲染结果。
type RenderResult struct {
	Data     []byte
	Events   int
	Warnings []string
}

// Render 把课表渲染成 iCalendar 文本。
//
// 每个「课程 × 周次」生成一条独立事件，不使用 RRULE：本站的周次是显式列表，
// 可能包含 1-3、5-10 这类不规则区间，用 RRULE 加 EXDATE 反而容易在第三方
// 客户端里算错。事件数量上限见 MaxEvents。
func Render(payload *schedule.Payload, options RenderOptions) (RenderResult, error) {
	if payload == nil || len(payload.Courses) == 0 {
		return RenderResult{}, errors.New("ics: 课表为空")
	}
	if options.StartDate.IsZero() {
		return RenderResult{}, errors.New("ics: 缺少开学日期，无法计算上课日期")
	}
	if options.Now.IsZero() {
		options.Now = time.Now()
	}
	if options.UIDDomain == "" {
		options.UIDDomain = "pear-schedule"
	}

	times := sectionTimesOf(payload)
	if len(times) == 0 {
		return RenderResult{}, errors.New("ics: 缺少节次时间，无法生成日历")
	}

	var builder strings.Builder
	writeLine(&builder, "BEGIN:VCALENDAR")
	writeLine(&builder, "VERSION:2.0")
	writeLine(&builder, "PRODID:-//Pear Schedule//Share//CN")
	writeLine(&builder, "CALSCALE:GREGORIAN")
	writeLine(&builder, "METHOD:PUBLISH")
	writeLine(&builder, "X-WR-CALNAME:"+escapeText(firstNonEmpty(options.Title, "课程表")))
	writeLine(&builder, "X-WR-TIMEZONE:Asia/Shanghai")

	semesterStart := time.Date(
		options.StartDate.Year(), options.StartDate.Month(), options.StartDate.Day(),
		0, 0, 0, 0, cst)
	now := options.Now.UTC()

	result := RenderResult{}
	index := 0
	for _, course := range payload.Courses {
		startSpan, ok := times[course.StartSection]
		if !ok {
			result.Warnings = append(result.Warnings,
				fmt.Sprintf("「%s」第 %d 节没有时间信息，已跳过", course.Title, course.StartSection))
			continue
		}
		endSection := course.StartSection + course.SectionCount - 1
		endSpan, ok := times[endSection]
		if !ok {
			result.Warnings = append(result.Warnings,
				fmt.Sprintf("「%s」第 %d 节没有时间信息，已跳过", course.Title, endSection))
			continue
		}
		if course.DayIndex < 0 || course.DayIndex > 6 {
			result.Warnings = append(result.Warnings,
				fmt.Sprintf("「%s」星期超出范围，已跳过", course.Title))
			continue
		}
		weeks := uniqueWeeks(course.Weeks)
		if len(weeks) == 0 {
			result.Warnings = append(result.Warnings,
				fmt.Sprintf("「%s」没有周次，已跳过", course.Title))
			continue
		}
		for _, week := range weeks {
			if result.Events >= MaxEvents {
				return RenderResult{}, fmt.Errorf("ics: 事件数超过上限 %d", MaxEvents)
			}
			day := semesterStart.AddDate(0, 0, (week-1)*7+course.DayIndex)
			startAt := time.Date(day.Year(), day.Month(), day.Day(),
				startSpan.startHour, startSpan.startMinute, 0, 0, cst).UTC()
			endAt := time.Date(day.Year(), day.Month(), day.Day(),
				endSpan.endHour, endSpan.endMinute, 0, 0, cst).UTC()
			if !endAt.After(startAt) {
				result.Warnings = append(result.Warnings,
					fmt.Sprintf("「%s」第 %d 周结束时间不晚于开始时间，已跳过", course.Title, week))
				continue
			}
			index++
			writeEvent(&builder, eventData{
				UID:         fmt.Sprintf("%s-%d@%s", firstNonEmpty(options.Code, "local"), index, options.UIDDomain),
				Stamp:       now,
				Start:       startAt,
				End:         endAt,
				Summary:     course.Title,
				Location:    course.Location,
				Description: descriptionOf(course, week),
			})
			result.Events++
		}
	}

	writeLine(&builder, "END:VCALENDAR")
	if result.Events == 0 {
		return RenderResult{}, errors.New("ics: 没有可用的事件")
	}
	result.Data = []byte(builder.String())
	return result, nil
}

type span struct {
	startHour, startMinute int
	endHour, endMinute     int
}

func sectionTimesOf(payload *schedule.Payload) map[int]span {
	out := make(map[int]span, len(payload.SectionTimes))
	for _, item := range payload.SectionTimes {
		startHour, startMinute, ok := parseClock(item.Start)
		if !ok {
			continue
		}
		endHour, endMinute, ok := parseClock(item.End)
		if !ok {
			continue
		}
		out[item.Section] = span{
			startHour: startHour, startMinute: startMinute,
			endHour: endHour, endMinute: endMinute,
		}
	}
	return out
}

func parseClock(text string) (int, int, bool) {
	parts := strings.Split(strings.TrimSpace(text), ":")
	if len(parts) != 2 {
		return 0, 0, false
	}
	hour, err := strconv.Atoi(parts[0])
	if err != nil || hour < 0 || hour > 23 {
		return 0, 0, false
	}
	minute, err := strconv.Atoi(parts[1])
	if err != nil || minute < 0 || minute > 59 {
		return 0, 0, false
	}
	return hour, minute, true
}

func uniqueWeeks(weeks []int) []int {
	seen := make(map[int]struct{}, len(weeks))
	out := make([]int, 0, len(weeks))
	for _, week := range weeks {
		if week < 1 || week > schedule.MaxWeeks {
			continue
		}
		if _, ok := seen[week]; ok {
			continue
		}
		seen[week] = struct{}{}
		out = append(out, week)
	}
	sort.Ints(out)
	return out
}

func descriptionOf(course schedule.Course, week int) string {
	lines := make([]string, 0, 5)
	if course.Teacher != "" {
		lines = append(lines, "教师："+course.Teacher)
	}
	lines = append(lines, fmt.Sprintf("第 %d 周", week))
	if course.CourseCode != "" {
		lines = append(lines, "课程号："+course.CourseCode)
	}
	note := course.WeekNotes[strconv.Itoa(week)]
	if note == "" {
		note = course.Note
	}
	if note != "" {
		lines = append(lines, "备注："+note)
	}
	return strings.Join(lines, "\n")
}

type eventData struct {
	UID         string
	Stamp       time.Time
	Start       time.Time
	End         time.Time
	Summary     string
	Location    string
	Description string
}

func writeEvent(builder *strings.Builder, event eventData) {
	writeLine(builder, "BEGIN:VEVENT")
	writeLine(builder, "UID:"+escapeText(event.UID))
	writeLine(builder, "DTSTAMP:"+formatUTC(event.Stamp))
	writeLine(builder, "DTSTART:"+formatUTC(event.Start))
	writeLine(builder, "DTEND:"+formatUTC(event.End))
	writeLine(builder, "SUMMARY:"+escapeText(event.Summary))
	if event.Location != "" {
		writeLine(builder, "LOCATION:"+escapeText(event.Location))
	}
	if event.Description != "" {
		writeLine(builder, "DESCRIPTION:"+escapeText(event.Description))
	}
	writeLine(builder, "STATUS:CONFIRMED")
	writeLine(builder, "TRANSP:OPAQUE")
	writeLine(builder, "END:VEVENT")
}

func formatUTC(value time.Time) string {
	return value.UTC().Format("20060102T150405Z")
}

// escapeText 按 RFC 5545 转义反斜杠、分号、逗号与换行。
func escapeText(text string) string {
	replacer := strings.NewReplacer(
		"\\", "\\\\",
		";", "\\;",
		",", "\\,",
		"\r\n", "\\n",
		"\n", "\\n",
		"\r", "\\n",
	)
	return replacer.Replace(text)
}

// writeLine 写入一行并按 75 字节折行；折行后的续行以一个空格开头。
//
// 折行按字符边界切分而不是按字节：中文一个字占 3 字节，按字节切会把字符
// 劈成两半，生成非法的 UTF-8。单字符超过预算时单独成行，保证不死循环。
func writeLine(builder *strings.Builder, line string) {
	const budget = 73
	runes := []rune(line)
	current := 0
	for _, char := range runes {
		size := utf8.RuneLen(char)
		if size < 1 {
			size = 1
		}
		limit := budget
		if current > 0 {
			limit = budget - 1
		}
		if current+size > limit && current > 0 {
			builder.WriteString("\r\n")
			builder.WriteByte(' ')
			current = 1
		}
		builder.WriteRune(char)
		current += size
	}
	builder.WriteString("\r\n")
}
func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}
