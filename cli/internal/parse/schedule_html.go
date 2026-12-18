package parse

import (
	"fmt"
	"sort"
	"strings"

	"golang.org/x/net/html"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

// ListSlot 是列表页给出的一个精确时段。
type ListSlot struct {
	DayIndex     int
	StartSection int
	SectionCount int
	Raw          string
}

// GridLesson 是课表网格（#kbtable）解析出的课块。
type GridLesson struct {
	Title      string
	Teacher    string
	WeekRaw    string
	Classroom  string
	GroupName  string
	Weeks      []int
	DayIndex   int
	BigSection int // 0=第一大节 … 4=第五大节，5=中午
}

// ListCourse 是列表（#dataList）解析出的一门课。
type ListCourse struct {
	Title      string
	Teacher    string
	Location   string
	CourseCode string
	Credit     string
	ClassType  string
	Slots      []ListSlot
}

var bigSectionNames = map[string]int{
	"第一大节": 0, "第二大节": 1, "第三大节": 2, "第四大节": 3, "第五大节": 4, "中午": 5,
}

// ParseScheduleGridHTML 解析教务课表页的网格表（#kbtable）。
func ParseScheduleGridHTML(data []byte) ([]GridLesson, error) {
	doc, err := ParseHTML(data)
	if err != nil {
		return nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	table := ByID(doc, "kbtable")
	if table == nil {
		return nil, fmt.Errorf("页面里没有课表网格 #kbtable（可能是登录页或改版）")
	}
	rows := TableRows(table)
	if len(rows) < 2 {
		return nil, fmt.Errorf("课表网格为空")
	}
	// 表头：位置 → 星期几。
	dayForPos := map[int]int{}
	header := RowCells(rows[0])
	for pos, cell := range header {
		text := strings.TrimSpace(Text(cell))
		if len(text) >= 3 && strings.HasPrefix(text, "星期") {
			if day, ok := weekdayIndex[text[2:3]]; ok {
				dayForPos[pos] = day
			}
		}
	}
	var lessons []GridLesson
	for _, row := range rows[1:] {
		cells := RowCells(row)
		if len(cells) < 2 {
			continue
		}
		bigName := strings.TrimSpace(Text(cells[0]))
		big, ok := bigSectionNames[bigName]
		if !ok {
			continue
		}
		for pos := 1; pos < len(cells); pos++ {
			day, ok := dayForPos[pos]
			if !ok {
				day = pos - 1
			}
			if day < 0 || day > 6 {
				continue
			}
			for _, l := range parseGridCell(cells[pos]) {
				l.DayIndex = day
				l.BigSection = big
				lessons = append(lessons, l)
			}
		}
	}
	return lessons, nil
}

type gridSegment struct {
	lines     []string
	teacher   string
	weekRaw   string
	classroom string
	group     string
}

func parseGridCell(cell *html.Node) []GridLesson {
	content := FindClass(cell, "kbcontent")
	if content == nil {
		content = FindClass(cell, "kbcontent1")
	}
	if content == nil {
		return nil
	}
	var segments []gridSegment
	cur := gridSegment{}
	var line strings.Builder
	flushLine := func() {
		s := strings.TrimSpace(line.String())
		line.Reset()
		if s == "" {
			return
		}
		if isCourseSeparator(s) {
			segments = append(segments, cur)
			cur = gridSegment{}
			return
		}
		cur.lines = append(cur.lines, s)
	}
	var walk func(*html.Node)
	walk = func(x *html.Node) {
		switch x.Type {
		case html.TextNode:
			line.WriteString(x.Data)
		case html.ElementNode:
			switch x.Data {
			case "br":
				flushLine()
			case "font":
				flushLine()
				val := strings.TrimSpace(Text(x))
				if val == "" {
					return
				}
				switch Attr(x, "title") {
				case "老师", "教师":
					cur.teacher = joinNonEmpty(cur.teacher, val, "、")
				case "周次(节次)", "周次":
					cur.weekRaw = val
				case "教室":
					cur.classroom = joinNonEmpty(cur.classroom, val, "、")
				case "分组名":
					cur.group = val
				case "课程名":
					cur.lines = append(cur.lines, val)
				default:
					cur.lines = append(cur.lines, val)
				}
			default:
				for c := x.FirstChild; c != nil; c = c.NextSibling {
					walk(c)
				}
			}
		}
	}
	walk(content)
	flushLine()
	if len(cur.lines) > 0 || cur.weekRaw != "" {
		segments = append(segments, cur)
	}

	var out []GridLesson
	for _, seg := range segments {
		if len(seg.lines) == 0 {
			continue
		}
		title := strings.TrimSpace(seg.lines[0])
		if title == "" {
			continue
		}
		weekIdx := -1
		for i := 1; i < len(seg.lines); i++ {
			if looksLikeWeekLine(seg.lines[i]) {
				weekIdx = i
				break
			}
		}
		weekRaw := seg.weekRaw
		if weekRaw == "" && weekIdx >= 0 {
			weekRaw = seg.lines[weekIdx]
		}
		teachers := seg.teacher
		if teachers == "" && weekIdx > 1 {
			var parts []string
			for _, line := range seg.lines[1:weekIdx] {
				if t := cleanTeacher(line); t != "" {
					parts = append(parts, t)
				}
			}
			teachers = strings.Join(parts, "、")
		}
		classroom := seg.classroom
		if classroom == "" && weekIdx >= 0 && weekIdx+1 < len(seg.lines) {
			classroom = strings.Join(seg.lines[weekIdx+1:], "、")
		}
		out = append(out, GridLesson{
			Title:     title,
			Teacher:   teachers,
			WeekRaw:   weekRaw,
			Classroom: classroom,
			GroupName: seg.group,
			Weeks:     week.ExpandWeekExpression(weekRaw),
		})
	}
	return out
}

// ParseScheduleListHTML 解析教务课表页的明细列表（#dataList）。
func ParseScheduleListHTML(data []byte) ([]ListCourse, error) {
	doc, err := ParseHTML(data)
	if err != nil {
		return nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	table := ByID(doc, "dataList")
	if table == nil {
		return nil, fmt.Errorf("页面里没有课程列表 #dataList（可能是登录页或改版）")
	}
	rows := TableRows(table)
	var result []ListCourse
	for _, row := range rows {
		cells := RowCells(row)
		if len(cells) == 0 {
			continue
		}
		texts := make([]string, len(cells))
		for i, c := range cells {
			texts[i] = strings.TrimSpace(Text(c))
		}
		if strings.Contains(texts[0], "序号") || strings.Contains(strings.Join(texts, ""), "课程名称") {
			continue
		}
		if len(cells) >= 10 {
			title := texts[3]
			if title == "" {
				continue
			}
			lc := ListCourse{
				Title:      title,
				Teacher:    texts[4],
				CourseCode: texts[1],
				Credit:     texts[6],
				Location:   texts[7],
				ClassType:  texts[8],
			}
			lc.Slots = ParseTimeSlots(strings.Join(texts, " "))
			result = append(result, lc)
			continue
		}
		// 行合并（rowspan）导致的续行：只有时间/地点，挂到上一门课。
		slots := ParseTimeSlots(strings.Join(texts, " "))
		if len(slots) > 0 && len(result) > 0 {
			result[len(result)-1].Slots = append(result[len(result)-1].Slots, slots...)
		}
	}
	if len(result) == 0 {
		return nil, fmt.Errorf("课程列表为空")
	}
	return result, nil
}

// ParseScheduleHTML 解析整页（网格 + 列表）。两者都没有时返回错误。
func ParseScheduleHTML(data []byte) (grid []GridLesson, list []ListCourse, err error) {
	grid, gridErr := ParseScheduleGridHTML(data)
	list, listErr := ParseScheduleListHTML(data)
	if gridErr != nil && listErr != nil {
		return nil, nil, fmt.Errorf("既没有 #kbtable 也没有 #dataList：%v / %v", gridErr, listErr)
	}
	return grid, list, nil
}

// MergeHTMLSchedule 按 App 的规则融合网格与列表：节次以列表为准，网格补周次/教师/教室。
func MergeHTMLSchedule(grid []GridLesson, list []ListCourse) ([]model.Course, []string) {
	var warnings []string
	covered := make([]bool, len(grid))
	gridByTitle := map[string][]int{}
	for i, g := range grid {
		gridByTitle[NormalizeCourseName(g.Title)] = append(gridByTitle[NormalizeCourseName(g.Title)], i)
	}
	var out []model.Course
	for _, lc := range list {
		if len(lc.Slots) == 0 {
			warnings = append(warnings, fmt.Sprintf("课程「%s」在列表中没有可识别的时段，已跳过", lc.Title))
			continue
		}
		for _, slot := range lc.Slots {
			var matched []int
			var weeks []int
			teacher, location := lc.Teacher, lc.Location
			for _, idx := range gridByTitle[NormalizeCourseName(lc.Title)] {
				g := grid[idx]
				gs, gc := week.BigSectionRange(g.BigSection + 1)
				if g.DayIndex != slot.DayIndex || gc == 0 {
					continue
				}
				ge := gs + gc - 1
				se := slot.StartSection + slot.SectionCount - 1
				if se < gs || slot.StartSection > ge {
					continue
				}
				matched = append(matched, idx)
				covered[idx] = true
				if teacher == "" {
					teacher = g.Teacher
				}
				if location == "" {
					location = g.Classroom
				}
				weeks = append(weeks, g.Weeks...)
			}
			weeks = SortWeeks(weeks)
			course := model.Course{
				Source:                  model.SourceRemote,
				Title:                   lc.Title,
				Teacher:                 teacher,
				Location:                location,
				CourseCode:              lc.CourseCode,
				Credit:                  lc.Credit,
				DayIndex:                slot.DayIndex,
				StartSection:            slot.StartSection,
				SectionCount:            slot.SectionCount,
				Weeks:                   weeks,
				WeeksUnconfirmed:        len(weeks) == 0,
				SectionRangeUnconfirmed: false,
			}
			if len(matched) == 0 {
				warnings = append(warnings, fmt.Sprintf("课程「%s」%s 在网格中没有匹配到周次", lc.Title, slot.Raw))
			}
			out = append(out, course)
		}
	}
	for i, g := range grid {
		if covered[i] {
			continue
		}
		start, count := week.BigSectionRange(g.BigSection + 1)
		if count == 0 {
			continue
		}
		out = append(out, model.Course{
			Source:                  model.SourceRemote,
			Title:                   g.Title,
			Teacher:                 g.Teacher,
			Location:                g.Classroom,
			GroupName:               g.GroupName,
			DayIndex:                g.DayIndex,
			StartSection:            start,
			SectionCount:            count,
			Weeks:                   g.Weeks,
			WeeksUnconfirmed:        len(g.Weeks) == 0,
			SectionRangeUnconfirmed: true,
		})
	}
	out = dedupeCourses(out)
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].DayIndex != out[j].DayIndex {
			return out[i].DayIndex < out[j].DayIndex
		}
		if out[i].StartSection != out[j].StartSection {
			return out[i].StartSection < out[j].StartSection
		}
		return out[i].Title < out[j].Title
	})
	return out, warnings
}

func dedupeCourses(in []model.Course) []model.Course {
	seen := map[string]bool{}
	var out []model.Course
	for _, c := range in {
		key := fmt.Sprintf("%s|%d|%d|%d|%v|%s", NormalizeCourseName(c.Title), c.DayIndex, c.StartSection, c.SectionCount, c.Weeks, c.Location)
		if seen[key] {
			continue
		}
		seen[key] = true
		out = append(out, c)
	}
	return out
}

func joinNonEmpty(a, b, sep string) string {
	if a == "" {
		return b
	}
	if b == "" {
		return a
	}
	return a + sep + b
}
