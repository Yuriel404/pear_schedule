// Package parse 把教务系统返回的原始内容解析成 CLI 数据模型。
package parse

import (
	"bytes"
	"fmt"
	"regexp"
	"sort"
	"strings"

	"github.com/extrame/xls"

	"njust-cli/internal/week"
)

// OLE2 复合文档魔数：真正的 .xls 文件头。
var ole2Magic = []byte{0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1}

// XlsLesson 是打印导出解析出的一节课块。
type XlsLesson struct {
	CourseName      string
	Teacher         string
	WeekRaw         string
	Classroom       string
	Weeks           []int
	DayIndex        int // 0=周一
	BigSectionIndex int // 0=第一大节 … 4=第五大节
}

// XlsPractice 是集中实践课。
type XlsPractice struct {
	Name      string
	WeekRaw   string
	Weeks     []int
	Hours     int
	Teacher   string
	StudentID string
}

// XlsScheduleData 是整份打印导出的解析结果。
type XlsScheduleData struct {
	Lessons      []XlsLesson
	Practices    []XlsPractice
	SemesterLine string
	Term         string
}

var termInLineRe = regexp.MustCompile(`学年学期[：:]\s*([0-9]{4}-[0-9]{4}-[12])`)

// ErrNotXLS 表示输入不是 BIFF8 .xls（常见于会话失效返回登录页 HTML）。
var ErrNotXLS = fmt.Errorf("不是 xls 二进制（可能是登录页或错误页）")

// ParseScheduleXLS 解析「课表打印导出」（xskb_print.do）返回的 BIFF8 .xls。
//
// 结构（0-based 行列）：
//
//	(0,0) 标题；(1,0) 学年学期等信息；(2,1..7) 星期一..星期日；
//	(3..7,0) 第一..第五大节；(3..7,1..7) 课程格；第 8 行备注；
//	(9..,1..7) 集中实践课。
func ParseScheduleXLS(data []byte) (result *XlsScheduleData, err error) {
	defer func() {
		if r := recover(); r != nil {
			result = nil
			err = fmt.Errorf("xls 解析失败：%v", r)
		}
	}()
	if len(data) < 8 || !bytes.Equal(data[:8], ole2Magic) {
		return nil, ErrNotXLS
	}
	wb, err := xls.OpenReader(bytes.NewReader(data), "utf-8")
	if err != nil {
		return nil, fmt.Errorf("xls 解析失败：%w", err)
	}
	if wb.NumSheets() == 0 {
		return nil, fmt.Errorf("xls 中没有工作表")
	}
	sheet := wb.GetSheet(0)
	if sheet == nil {
		return nil, fmt.Errorf("xls 工作表为空")
	}
	if err := verifyWeekdayHeader(sheet); err != nil {
		return nil, err
	}

	out := &XlsScheduleData{}
	out.SemesterLine = cellText(sheet, 1, 0)
	if m := termInLineRe.FindStringSubmatch(out.SemesterLine); m != nil {
		out.Term = m[1]
	}

	// 课程网格：第 3..7 行对应第一..第五大节，第 1..7 列对应周一..周日。
	for row := 3; row <= 7 && row <= int(sheet.MaxRow); row++ {
		bigSection := row - 3
		for col := 1; col <= 7; col++ {
			text := cellText(sheet, row, col)
			if strings.TrimSpace(text) == "" {
				continue
			}
			for _, paragraph := range splitParagraphs(text) {
				lesson, ok := parseLessonParagraph(paragraph)
				if !ok {
					continue
				}
				lesson.DayIndex = col - 1
				lesson.BigSectionIndex = bigSection
				out.Lessons = append(out.Lessons, lesson)
			}
		}
	}

	// 集中实践课：从第 9 行开始。
	for row := 9; row <= int(sheet.MaxRow); row++ {
		name := strings.TrimSpace(cellText(sheet, row, 1))
		if name == "" || strings.HasPrefix(name, "备注") {
			continue
		}
		weekRaw := strings.TrimSpace(cellText(sheet, row, 3))
		practice := XlsPractice{
			Name:      name,
			WeekRaw:   weekRaw,
			Weeks:     week.ExpandWeekExpression(weekRaw),
			Hours:     parseHours(weekRaw),
			Teacher:   cleanJoined(cellText(sheet, row, 4)),
			StudentID: strings.TrimSpace(cellText(sheet, row, 6)),
		}
		out.Practices = append(out.Practices, practice)
	}
	return out, nil
}

// InspectXLSCells 返回全部非空单元格（用于 schedule inspect-xls 调试）。
func InspectXLSCells(data []byte) (rows []string, err error) {
	defer func() {
		if r := recover(); r != nil {
			rows = nil
			err = fmt.Errorf("xls 读取失败：%v", r)
		}
	}()
	if len(data) < 8 || !bytes.Equal(data[:8], ole2Magic) {
		return nil, ErrNotXLS
	}
	wb, err := xls.OpenReader(bytes.NewReader(data), "utf-8")
	if err != nil {
		return nil, fmt.Errorf("xls 解析失败：%w", err)
	}
	if wb.NumSheets() == 0 {
		return nil, fmt.Errorf("xls 中没有工作表")
	}
	sheet := wb.GetSheet(0)
	for row := 0; row <= int(sheet.MaxRow); row++ {
		r := sheet.Row(row)
		if r == nil {
			continue
		}
		for col := r.FirstCol(); col <= r.LastCol(); col++ {
			text := strings.TrimSpace(r.Col(col))
			if text == "" {
				continue
			}
			rows = append(rows, fmt.Sprintf("[%d,%d] %s", row, col, strings.ReplaceAll(text, "\n", `\n`)))
		}
	}
	return rows, nil
}

func verifyWeekdayHeader(sheet *xls.WorkSheet) error {
	want := []string{"星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期日"}
	for i, name := range want {
		got := strings.TrimSpace(cellText(sheet, 2, i+1))
		if got != name {
			return fmt.Errorf("表头不是「星期一…星期日」：第 %d 列为 %q", i+1, got)
		}
	}
	return nil
}

func cellText(sheet *xls.WorkSheet, row, col int) string {
	if sheet == nil || row < 0 || row > int(sheet.MaxRow) {
		return ""
	}
	r := sheet.Row(row)
	if r == nil || col < r.FirstCol() || col > r.LastCol() {
		return ""
	}
	return r.Col(col)
}

// splitParagraphs 按空行把单元格文本切成若干段（一格多门课/多次排课）。
func splitParagraphs(text string) []string {
	text = strings.ReplaceAll(text, "\r\n", "\n")
	text = strings.ReplaceAll(text, "\r", "\n")
	var out []string
	var current []string
	flush := func() {
		if len(current) > 0 {
			out = append(out, strings.Join(current, "\n"))
			current = nil
		}
	}
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			flush()
			continue
		}
		current = append(current, line)
	}
	flush()
	return out
}

var (
	bracketRe     = regexp.MustCompile(`\[[^\]]*\]`)
	weekNoiseRe   = regexp.MustCompile(`[单双周\s]`)
	weekAllowedRe = regexp.MustCompile(`^[0-9,\-]+$`)
)

// looksLikeWeekLine 判断一行是否像周次行。
//
// 规则：去掉 [...] 标注与「单/双/周」字样后，剩余只由数字、连字符、逗号组成，
// 且至少含一个数字。
func looksLikeWeekLine(line string) bool {
	s := bracketRe.ReplaceAllString(line, "")
	s = weekNoiseRe.ReplaceAllString(s, "")
	s = strings.TrimSpace(s)
	if s == "" || !weekAllowedRe.MatchString(s) {
		return false
	}
	for _, r := range s {
		if r >= '0' && r <= '9' {
			return true
		}
	}
	return false
}

// parseLessonParagraph 解析一个课程段落：
//
//	课程名
//	教师(职称)   ← 可缺省、可多行
//	周次[周]
//	教室         ← 可缺省、可多行
func parseLessonParagraph(paragraph string) (XlsLesson, bool) {
	lines := strings.Split(paragraph, "\n")
	if len(lines) < 2 {
		return XlsLesson{}, false
	}
	name := strings.TrimSpace(lines[0])
	if name == "" {
		return XlsLesson{}, false
	}
	weekIdx := -1
	for i := 1; i < len(lines); i++ {
		if looksLikeWeekLine(lines[i]) {
			weekIdx = i
			break
		}
	}
	if weekIdx < 0 {
		return XlsLesson{}, false
	}
	var teachers []string
	for _, line := range lines[1:weekIdx] {
		if t := cleanTeacher(line); t != "" {
			teachers = append(teachers, t)
		}
	}
	var classrooms []string
	for _, line := range lines[weekIdx+1:] {
		if c := strings.TrimSpace(line); c != "" {
			classrooms = append(classrooms, c)
		}
	}
	raw := strings.TrimSpace(lines[weekIdx])
	return XlsLesson{
		CourseName: name,
		Teacher:    strings.Join(teachers, "、"),
		WeekRaw:    raw,
		Classroom:  strings.Join(classrooms, "、"),
		Weeks:      week.ExpandWeekExpression(raw),
	}, true
}

// cleanTeacher 去掉末尾的空职称括号（赵梓含() → 赵梓含），保留有内容的职称。
func cleanTeacher(raw string) string {
	s := strings.TrimSpace(raw)
	s = strings.TrimSuffix(s, "()")
	s = strings.TrimSuffix(s, "（）")
	return strings.TrimSpace(s)
}

func cleanJoined(raw string) string {
	parts := strings.Split(strings.ReplaceAll(raw, "\r\n", "\n"), "\n")
	var out []string
	for _, p := range parts {
		if v := strings.TrimSpace(p); v != "" {
			out = append(out, v)
		}
	}
	return strings.Join(out, "、")
}

var hoursRe = regexp.MustCompile(`(\d+)\s*学时`)

func parseHours(raw string) int {
	if m := hoursRe.FindStringSubmatch(raw); m != nil {
		n := 0
		fmt.Sscanf(m[1], "%d", &n)
		return n
	}
	return 0
}

// SortWeeks 升序去重（工具函数）。
func SortWeeks(in []int) []int {
	set := map[int]struct{}{}
	for _, w := range in {
		set[w] = struct{}{}
	}
	out := make([]int, 0, len(set))
	for w := range set {
		out = append(out, w)
	}
	sort.Ints(out)
	return out
}
