// Package week 提供周次、节次、日期与学期的纯计算。
package week

import (
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	_ "time/tzdata" // 嵌入时区数据，保证 Asia/Shanghai 可用

	"njust-cli/internal/model"
)

// 学校所在时区。
var Shanghai = mustLoadLocation("Asia/Shanghai")

func mustLoadLocation(name string) *time.Location {
	loc, err := time.LoadLocation(name)
	if err != nil {
		return time.FixedZone("CST", 8*3600)
	}
	return loc
}

// 每个小节的起止时刻（索引 0 对应第 1 节）。第 14 节是网课，没有钟点。
var sectionStarts = []string{
	"08:00", "08:50", "09:40", "10:40", "11:30",
	"14:00", "14:50", "15:50", "16:40", "17:30",
	"19:00", "19:50", "20:40",
}

var sectionEnds = []string{
	"08:45", "09:35", "10:25", "11:25", "12:15",
	"14:45", "15:35", "16:35", "17:25", "18:15",
	"19:45", "20:35", "21:25",
}

// WeekdayNames 是周一至周日的显示名。
var WeekdayNames = []string{"周一", "周二", "周三", "周四", "周五", "周六", "周日"}

// SectionStart 返回第 section 节（1 起）的开始时刻；第 14 节返回空串。
func SectionStart(section int) (string, bool) {
	if section >= 1 && section <= len(sectionStarts) {
		return sectionStarts[section-1], true
	}
	if section == 14 {
		return "", true
	}
	return "", false
}

// SectionEnd 返回第 section 节的结束时刻；第 14 节返回空串。
func SectionEnd(section int) (string, bool) {
	if section >= 1 && section <= len(sectionEnds) {
		return sectionEnds[section-1], true
	}
	if section == 14 {
		return "", true
	}
	return "", false
}

// SectionStartMinute 返回第 section 节开始距零点的分钟数（1..13）。
func SectionStartMinute(section int) (int, bool) {
	s, ok := SectionStart(section)
	if !ok || s == "" {
		return 0, false
	}
	return ClockMinutes(s)
}

// SectionEndMinute 返回第 section 节结束距零点的分钟数（1..13）。
func SectionEndMinute(section int) (int, bool) {
	s, ok := SectionEnd(section)
	if !ok || s == "" {
		return 0, false
	}
	return ClockMinutes(s)
}

// SectionTimes 返回 1..13 节的起止时刻。
func SectionTimes() []model.SectionTime {
	out := make([]model.SectionTime, 0, len(sectionStarts))
	for i := range sectionStarts {
		out = append(out, model.SectionTime{Section: i + 1, Start: sectionStarts[i], End: sectionEnds[i]})
	}
	return out
}

// ClockMinutes 把 "08:00" 转成分钟数。
func ClockMinutes(clock string) (int, bool) {
	parts := strings.Split(strings.TrimSpace(clock), ":")
	if len(parts) != 2 {
		return 0, false
	}
	h, err1 := strconv.Atoi(parts[0])
	m, err2 := strconv.Atoi(parts[1])
	if err1 != nil || err2 != nil || h < 0 || h > 23 || m < 0 || m > 59 {
		return 0, false
	}
	return h*60 + m, true
}

// FormatMinute 把分钟数格式化成 "08:45"。
func FormatMinute(minute int) string {
	if minute < 0 {
		return ""
	}
	return fmt.Sprintf("%02d:%02d", minute/60, minute%60)
}

// BigSectionRange 返回第 big 大节（1..5）覆盖的小节范围；big=6 表示中午（第 14 节）。
func BigSectionRange(big int) (start, count int) {
	switch big {
	case 1:
		return 1, 3
	case 2:
		return 4, 2
	case 3:
		return 6, 2
	case 4:
		return 8, 3
	case 5:
		return 11, 3
	case 6:
		return 14, 1
	}
	return 0, 0
}

// BigSectionOf 返回某小节属于第几大节（第 14 节返回 6）。
func BigSectionOf(section int) int {
	switch {
	case section >= 1 && section <= 3:
		return 1
	case section >= 4 && section <= 5:
		return 2
	case section >= 6 && section <= 7:
		return 3
	case section >= 8 && section <= 10:
		return 4
	case section >= 11 && section <= 13:
		return 5
	case section == 14:
		return 6
	}
	return 0
}

var weekRangeRe = regexp.MustCompile(`(\d+)\s*(?:-\s*(\d+))?`)

// ExpandWeekExpression 解析教务风格的周次表达式（如 "5-6,8-12[周]" / "11[单周]"）。
//
// 规则（与 App 一致）：先展开数字区间，再按「单/双」过滤，最后过滤 1..maxWeek。
func ExpandWeekExpression(raw string) []int {
	s := strings.TrimSpace(raw)
	if s == "" {
		return nil
	}
	replacer := strings.NewReplacer("（", "(", "）", ")", "，", ",", "－", "-", "—", "-")
	s = replacer.Replace(s)
	onlyOdd := strings.Contains(s, "单")
	onlyEven := strings.Contains(s, "双")
	set := map[int]struct{}{}
	for _, m := range weekRangeRe.FindAllStringSubmatch(s, -1) {
		start, _ := strconv.Atoi(m[1])
		end := start
		if m[2] != "" {
			end, _ = strconv.Atoi(m[2])
		}
		if end < start {
			start, end = end, start
		}
		for w := start; w <= end; w++ {
			if w < 1 || w > 25 {
				continue
			}
			if onlyOdd && w%2 == 0 {
				continue
			}
			if onlyEven && w%2 == 1 {
				continue
			}
			set[w] = struct{}{}
		}
	}
	out := make([]int, 0, len(set))
	for w := range set {
		out = append(out, w)
	}
	sort.Ints(out)
	return out
}

// ParseWeekList 解析备注用的周次表达式（如 "1,3-5,7-12"）。
// 空串返回 nil（表示全学期）。
func ParseWeekList(raw string, minWeek, maxWeek int) ([]int, error) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return nil, nil
	}
	s = strings.NewReplacer("，", ",", " ", "", "\t", "").Replace(s)
	set := map[int]struct{}{}
	for _, part := range strings.Split(s, ",") {
		if part == "" {
			continue
		}
		if strings.Contains(part, "-") {
			bounds := strings.Split(part, "-")
			if len(bounds) != 2 {
				return nil, fmt.Errorf("“%s”格式不正确", part)
			}
			start, err1 := strconv.Atoi(strings.TrimSpace(bounds[0]))
			end, err2 := strconv.Atoi(strings.TrimSpace(bounds[1]))
			if err1 != nil || err2 != nil {
				return nil, fmt.Errorf("“%s”不是有效范围", part)
			}
			if start > end {
				return nil, fmt.Errorf("“%s”起始周大于结束周", part)
			}
			if start < minWeek || end > maxWeek {
				return nil, fmt.Errorf("周次需在 %d-%d 之间", minWeek, maxWeek)
			}
			for w := start; w <= end; w++ {
				set[w] = struct{}{}
			}
			continue
		}
		w, err := strconv.Atoi(part)
		if err != nil {
			return nil, fmt.Errorf("“%s”不是有效周次", part)
		}
		if w < minWeek || w > maxWeek {
			return nil, fmt.Errorf("周次需在 %d-%d 之间", minWeek, maxWeek)
		}
		set[w] = struct{}{}
	}
	out := make([]int, 0, len(set))
	for w := range set {
		out = append(out, w)
	}
	sort.Ints(out)
	return out, nil
}

// FormatWeeks 把周次集合格式化回 "1,3-5" 形式。
func FormatWeeks(weeks []int) string {
	if len(weeks) == 0 {
		return ""
	}
	sorted := append([]int(nil), weeks...)
	sort.Ints(sorted)
	var parts []string
	start, prev := sorted[0], sorted[0]
	flush := func(a, b int) {
		if a == b {
			parts = append(parts, strconv.Itoa(a))
		} else {
			parts = append(parts, fmt.Sprintf("%d-%d", a, b))
		}
	}
	for _, w := range sorted[1:] {
		if w == prev+1 {
			prev = w
			continue
		}
		flush(start, prev)
		start, prev = w, w
	}
	flush(start, prev)
	return strings.Join(parts, ",")
}

// ParseSectionRange 解析列表页的节次范围（如 "1-3"、"5"、"14-14"、"02-03"）。
func ParseSectionRange(raw string) (start, count int, ok bool) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return 0, 0, false
	}
	if !strings.Contains(s, "-") {
		n, err := strconv.Atoi(s)
		if err != nil || n < 1 || n > 14 {
			return 0, 0, false
		}
		return n, 1, true
	}
	bounds := strings.Split(s, "-")
	if len(bounds) != 2 {
		return 0, 0, false
	}
	a, err1 := strconv.Atoi(strings.TrimSpace(bounds[0]))
	b, err2 := strconv.Atoi(strings.TrimSpace(bounds[1]))
	if err1 != nil || err2 != nil || a < 1 || b > 14 || a > b {
		return 0, 0, false
	}
	return a, b - a + 1, true
}

// ParseDate 解析 2026-08-24 / 2026/8/24 两种写法。
func ParseDate(raw string) (time.Time, error) {
	s := strings.TrimSpace(raw)
	for _, layout := range []string{"2006-01-02", "2006/1/2", "2006/01/02", "2006-1-2"} {
		if t, err := time.ParseInLocation(layout, s, Shanghai); err == nil {
			return t, nil
		}
	}
	return time.Time{}, fmt.Errorf("无法解析日期 %q（应为 YYYY-MM-DD）", raw)
}

// FormatDate 输出 YYYY-MM-DD。
func FormatDate(t time.Time) string { return t.In(Shanghai).Format("2006-01-02") }

// WeekForDate 计算 date 属于第几周（termStart 是第 1 周周一）。
func WeekForDate(termStart time.Time, date time.Time) int {
	start := beginningOfDay(termStart)
	d := beginningOfDay(date)
	days := int(d.Sub(start).Hours() / 24)
	return floorDiv(days, 7) + 1
}

// DateForWeekDay 返回第 week 周 dayIndex（0=周一）的日期。
func DateForWeekDay(termStart time.Time, week, dayIndex int) time.Time {
	return beginningOfDay(termStart).AddDate(0, 0, (week-1)*7+dayIndex)
}

func beginningOfDay(t time.Time) time.Time {
	t = t.In(Shanghai)
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, Shanghai)
}

func floorDiv(a, b int) int {
	q := a / b
	if a%b != 0 && (a < 0) != (b < 0) {
		q--
	}
	return q
}

// ParseSemesterDates 解析云端校历 JSON。
func ParseSemesterDates(data []byte) (*model.SemesterDates, error) {
	var out model.SemesterDates
	if err := json.Unmarshal(data, &out); err != nil {
		return nil, fmt.Errorf("校历 JSON 解析失败：%w", err)
	}
	if len(out.Semesters) == 0 {
		return nil, fmt.Errorf("校历中没有 semesters")
	}
	for i := range out.Semesters {
		if _, err := ParseDate(out.Semesters[i].StartDate); err != nil {
			return nil, fmt.Errorf("第 %d 个学期开学日期无效：%w", i+1, err)
		}
	}
	return &out, nil
}

// FindSemesterStart 按学期 ID（或可读名称）在云端校历中查开学日期。
func FindSemesterStart(catalog *model.SemesterDates, term string) (time.Time, bool) {
	if catalog == nil {
		return time.Time{}, false
	}
	key := normalizeTermKey(term)
	for _, sem := range catalog.Semesters {
		if normalizeTermKey(sem.Term) == key || normalizeTermKey(sem.Name) == key {
			t, err := ParseDate(sem.StartDate)
			if err != nil {
				return time.Time{}, false
			}
			return t, true
		}
	}
	return time.Time{}, false
}

var termKeyRe = regexp.MustCompile(`(\d{4})\s*[-—]\s*(\d{4})\s*(?:学年)?\s*(?:第)?\s*([12])\s*(?:学期)?`)

// normalizeTermKey 把 "2026-2027-1" / "2026-2027学年第1学期" 归一成 "2026-2027-1"。
func normalizeTermKey(raw string) string {
	s := strings.TrimSpace(raw)
	if m := termKeyRe.FindStringSubmatch(s); m != nil {
		return fmt.Sprintf("%s-%s-%s", m[1], m[2], m[3])
	}
	return s
}
