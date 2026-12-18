package parse

import (
	"encoding/json"
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"golang.org/x/net/html"
)

// Building 是教学楼（`getJxlByAjax` 返回的 `dm` / `dmmc`）。
type Building struct {
	ID   string
	Name string
}

// ParseBuildingsJSON 解析「按校区取教学楼」接口返回的 JSON 数组 `[{dm,dmmc}]`。
//
// dm 是查询教室课表用的楼栋编号，dmmc 是展示名。没有编号/名称的项跳过；
// 顶层不是数组或 JSON 非法时报错（正常响应不可能是别的形状）。
func ParseBuildingsJSON(body []byte) ([]Building, error) {
	if len(strings.TrimSpace(string(body))) == 0 {
		return nil, fmt.Errorf("教学楼列表为空（可能未登录或接口异常）")
	}
	var items []any
	if err := json.Unmarshal(body, &items); err != nil {
		return nil, fmt.Errorf("教学楼列表 JSON 解析失败：%w", err)
	}
	buildings := make([]Building, 0, len(items))
	for _, item := range items {
		m, ok := item.(map[string]any)
		if !ok {
			continue
		}
		id := jsonText(m["dm"])
		name := jsonText(m["dmmc"])
		if id == "" || name == "" {
			continue
		}
		buildings = append(buildings, Building{ID: id, Name: name})
	}
	return buildings, nil
}

// ClassroomCourse 是教室课表格子里的一个课程格（`#kbtable`，每行一间教室）。
//
// 单元格按 <br> 分段：课程名 / 教师 / (周次) / 班级代码；周次偶尔会和教师挤在
// 同一段，解析时一并兜住。StartSection 是 1 基小节号。
type ClassroomCourse struct {
	Room       string
	CourseName string
	Teacher    string
	WeekRaw    string
	ClassName  string

	DayIndex     int // 0=周一
	StartSection int // 1 基
	SectionCount int
	Weeks        []int
}

const (
	classroomDaysPerWeek  = 7
	classroomGroupsPerDay = 6
)

// classroomGroupSections 是节次组 0..5 对应的（起始小节 0 基, 小节数）：
// 010203 / 0405 / 0607 / 080910 / 111213 / 14。
var classroomGroupSections = [classroomGroupsPerDay][2]int{
	{0, 3}, {3, 2}, {5, 2}, {7, 3}, {10, 3}, {13, 1},
}

func classroomGroupRange(group int) (start0, count int) {
	if group < 0 || group >= classroomGroupsPerDay {
		return 0, 0
	}
	return classroomGroupSections[group][0], classroomGroupSections[group][1]
}

// splitBRSegments 按 <br> 把单元格内容切成若干段并逐段归一空白。
//
// 必须先把 <br> 当分隔符而不是按源码换行拆：教务在 <br> 之间也会写换行，
// 直接按行拆会把「谌瑞宇\n(4-5,7-15周)」拆成两段，导致教师/周次错位。
func splitBRSegments(content *html.Node) []string {
	var segments []string
	var buf strings.Builder
	flush := func() {
		if s := normalizeSpaces(buf.String()); s != "" {
			segments = append(segments, s)
		}
		buf.Reset()
	}
	var walk func(*html.Node)
	walk = func(n *html.Node) {
		switch n.Type {
		case html.TextNode:
			buf.WriteString(n.Data)
		case html.ElementNode:
			if n.Data == "br" {
				flush()
				return
			}
			for c := n.FirstChild; c != nil; c = c.NextSibling {
				walk(c)
			}
		}
	}
	walk(content)
	flush()
	return segments
}

var weeksInParensRe = regexp.MustCompile(`\(([^)]*周)\)`)

// ParseClassroomScheduleHTML 解析教室课表的 #kbtable 网格。
//
// 表头两行（第一行只有表头格、第二行首列是「教室\节次」）跳过；数据行首列是
// 教室名，其后 7 天 × 6 个节次组共 42 个数据列，列序 → 天 = 列序/6，
// 节次组 = 列序%6。只含**有排课**的教室——没有课的教室不会出现在响应里。
func ParseClassroomScheduleHTML(page []byte) ([]ClassroomCourse, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	table := ByID(doc, "kbtable")
	if table == nil {
		return nil, fmt.Errorf("教室课表页里没有课表网格 #kbtable（可能未登录或页面改版）")
	}
	var out []ClassroomCourse
	for _, row := range TableRows(table) {
		cells := RowCells(row)
		if len(cells) < 2 {
			continue
		}
		room := normalizeSpaces(Text(cells[0]))
		// 表头行（「教室\节次」之类）与空行跳过。
		if room == "" || strings.Contains(room, "教室") {
			continue
		}
		for column := 0; column < len(cells)-1; column++ {
			dayIndex := column / classroomGroupsPerDay
			if dayIndex >= classroomDaysPerWeek {
				break
			}
			group := column % classroomGroupsPerDay
			for _, content := range findClasses(cells[column+1], "kbcontent1", "kbcontent") {
				course, ok := parseClassroomCourseCell(room, dayIndex, group, content)
				if ok {
					out = append(out, course)
				}
			}
		}
	}
	return out, nil
}

// parseClassroomCourseCell 解析一个 kbcontent 课程格。
func parseClassroomCourseCell(room string, dayIndex, group int, content *html.Node) (ClassroomCourse, bool) {
	segments := splitBRSegments(content)
	if len(segments) == 0 {
		return ClassroomCourse{}, false
	}
	courseName := segments[0]
	if courseName == "" {
		return ClassroomCourse{}, false
	}
	var teacher, weekRaw, classSegment string
	if len(segments) > 1 {
		teacher = segments[1]
	}
	if len(segments) > 2 {
		if m := weeksInParensRe.FindStringSubmatch(segments[2]); m != nil {
			weekRaw = strings.TrimSpace(m[1])
			if len(segments) > 3 {
				classSegment = segments[3]
			}
		} else {
			classSegment = segments[2]
		}
	}
	// 周次偶尔会和教师挤在同一段（如「李鹏 (2-6,8-10周)」）。
	if weekRaw == "" && teacher != "" {
		if m := weeksInParensRe.FindStringSubmatch(teacher); m != nil {
			weekRaw = strings.TrimSpace(m[1])
			teacher = strings.TrimSpace(strings.Replace(teacher, m[0], " ", 1))
		}
	}
	start0, count := classroomGroupRange(group)
	return ClassroomCourse{
		Room:         room,
		CourseName:   courseName,
		Teacher:      teacher,
		WeekRaw:      weekRaw,
		ClassName:    classSegment,
		DayIndex:     dayIndex,
		StartSection: start0 + 1,
		SectionCount: count,
		Weeks:        expandWeekText(weekRaw),
	}, true
}

// FreeClassroom 是空闲教室表里的一个教室。
//
// Room 已剥掉尾部的 `(容量/借用人次)`，容量与借用人次分别放在
// Capacity / Borrowed（缺失时为 0）；FreeSections 是空闲的节次表头文本
// （第一大节 … 中午）。
type FreeClassroom struct {
	Room         string
	Capacity     int
	Borrowed     int
	FreeSections []string
}

var freeRoomRe = regexp.MustCompile(`^(.*?)(?:\((\d+)\s*/\s*(\d+)\))?$`)

// hasAttr 判断元素是否带某个属性（大小写不敏感）。
func hasAttr(n *html.Node, key string) bool {
	if n == nil {
		return false
	}
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return true
		}
	}
	return false
}

// ParseFreeClassroomsHTML 解析空闲教室页的 #dataList。
//
// 第 1 行是表头，第 2 行是节次表头（第一大节…中午），数据行必须带 jsbh 属性；
// 首列形如「I-201(60/30)」——括号里是容量/借用人次。数据行里空单元格表示该
// 节空闲，其文本取对应节次表头。
func ParseFreeClassroomsHTML(page []byte) ([]FreeClassroom, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	table := ByID(doc, "dataList")
	if table == nil {
		return nil, fmt.Errorf("空闲教室页里没有 #dataList 表格（可能未登录或页面改版）")
	}
	rows := TableRows(table)
	// 至少需要表头行 + 节次表头行；没有数据行是正常结果（该时段全占满）。
	if len(rows) < 3 {
		return nil, nil
	}
	headerCells := RowCells(rows[1])
	var sections []string
	for i, cell := range headerCells {
		if i == 0 {
			continue
		}
		if text := normalizeSpaces(Text(cell)); text != "" {
			sections = append(sections, text)
		}
	}
	if len(sections) == 0 {
		return nil, nil
	}
	var out []FreeClassroom
	for _, row := range rows[2:] {
		if !hasAttr(row, "jsbh") {
			continue
		}
		cells := RowCells(row)
		if len(cells) < len(sections)+1 {
			continue
		}
		roomText := normalizeSpaces(Text(cells[0]))
		if roomText == "" {
			continue
		}
		roomName := roomText
		capacity, borrowed := 0, 0
		if m := freeRoomRe.FindStringSubmatch(roomText); m != nil {
			roomName = normalizeSpaces(m[1])
			if m[2] != "" {
				capacity, _ = strconv.Atoi(m[2])
			}
			if m[3] != "" {
				borrowed, _ = strconv.Atoi(m[3])
			}
		}
		if roomName == "" {
			continue
		}
		freeSections := make([]string, 0, len(sections))
		for i := 0; i < len(sections); i++ {
			if normalizeSpaces(Text(cells[i+1])) == "" {
				freeSections = append(freeSections, sections[i])
			}
		}
		out = append(out, FreeClassroom{
			Room:         roomName,
			Capacity:     capacity,
			Borrowed:     borrowed,
			FreeSections: freeSections,
		})
	}
	return out, nil
}
