package parse

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
	"unicode"

	"golang.org/x/net/html"

	"njust-cli/internal/week"
)

// TeacherRef 是教师名单下拉框（`select[name=jg0101id]`）里的一名教师。
//
// ID 是教务内部编号（GUID / 纯数字 / wjXXX 混用），**不是工号**；只用来发请求，
// 不向用户承诺含义。Department 是「教师所在院系」的编号（如 001），名单页不给，
// 由调用方查过课表后自行回填。
type TeacherRef struct {
	ID         string
	Name       string
	Department string
}

// DepartmentRef 是院系下拉框（`select[name=skyx]`）里的一项。
//
// Code 取选项文本里的 `[001]` 前缀而不是 option value：后来新增的院系 value
// 已换成随机串（如 `0VfOo4Byom`），只有文本里的编号才对得上教师课表的院系列。
type DepartmentRef struct {
	Code string
	Name string
}

// TeacherCourse 是教师课表 `#dataList` 的一行（12 列）解析结果。
//
// 列序：序号 / 上课班级 / 排课人数 / 开课编号 / 开课课程 / 授课教师 /
// 教师所在院系 / 开课时间 / 上课地点 / 上课周次 / 单双周 / 分组名。
// 其中上课班级、排课人数、开课编号不在本结构里——本结构面向「排进课表格子」，
// 需要的是课程名/教师/时间/地点/周次。
type TeacherCourse struct {
	CourseName string
	Teacher    string
	Department string

	// TimeRaw 是「开课时间」列原文（如 5080910），编码规则见解析函数。
	TimeRaw  string
	Location string

	// WeekRaw 是「上课周次」原文（如 7-11），WeekType 是「单双周」原文（全周/单周/双周）。
	WeekRaw   string
	WeekType  string
	GroupName string

	// 由 TimeRaw 解析出的第一个时段，StartSection 是 1 基小节号。
	DayIndex     int
	StartSection int
	SectionCount int

	// Weeks 是展开后的上课周次；空/未知周次按 1..20 处理，并按单双周过滤。
	Weeks []int
}

// findClasses 返回 root 下所有带任一给定 class 的元素。
func findClasses(root *html.Node, classes ...string) []*html.Node {
	var out []*html.Node
	EachNode(root, func(n *html.Node) {
		if n.Type != html.ElementNode {
			return
		}
		for _, class := range classes {
			if HasClass(n, class) {
				out = append(out, n)
				return
			}
		}
	})
	return out
}

// findSelectByName 找 name 匹配的 select（名字比较大小写不敏感）。
func findSelectByName(root *html.Node, name string) *html.Node {
	var found *html.Node
	EachNode(root, func(n *html.Node) {
		if found != nil || n.Type != html.ElementNode || n.Data != "select" {
			return
		}
		if strings.EqualFold(Attr(n, "name"), name) {
			found = n
		}
	})
	return found
}

// normalizeSpaces 把连续空白（含 &nbsp; 解出的 U+00A0、全角空格）压成单个空格并去首尾空白。
func normalizeSpaces(s string) string {
	var b strings.Builder
	pending := false
	for _, r := range s {
		if unicode.IsSpace(r) {
			if b.Len() > 0 {
				pending = true
			}
			continue
		}
		if pending {
			b.WriteByte(' ')
			pending = false
		}
		b.WriteRune(r)
	}
	return b.String()
}

var departmentOptionRe = regexp.MustCompile(`^\[([^\]]+)\]\s*(.+)$`)

// ParseTeacherDirectoryHTML 解析教师名单页的两个下拉框。
//
// 教师选项 value 为空（「全部」之类占位项）或姓名空时跳过，按 ID 去重；
// 院系下拉框缺失时不报错（教师名单仍然可用），只是 departments 为空。
func ParseTeacherDirectoryHTML(page []byte) (teachers []TeacherRef, departments []DepartmentRef, err error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	selectNode := findSelectByName(doc, "jg0101id")
	if selectNode == nil {
		return nil, nil, fmt.Errorf("教师名单页里没有教师下拉框 select[name=jg0101id]（可能未登录或页面改版）")
	}
	seenID := map[string]bool{}
	EachNode(selectNode, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "option" {
			return
		}
		id := strings.TrimSpace(Attr(n, "value"))
		name := normalizeSpaces(Text(n))
		if id == "" || name == "" || seenID[id] {
			return
		}
		seenID[id] = true
		teachers = append(teachers, TeacherRef{ID: id, Name: name})
	})

	if deptSelect := findSelectByName(doc, "skyx"); deptSelect != nil {
		seenCode := map[string]bool{}
		EachNode(deptSelect, func(n *html.Node) {
			if n.Type != html.ElementNode || n.Data != "option" {
				return
			}
			value := strings.TrimSpace(Attr(n, "value"))
			text := normalizeSpaces(Text(n))
			if value == "" || text == "" {
				return
			}
			code, name := value, text
			if m := departmentOptionRe.FindStringSubmatch(text); m != nil {
				code = strings.TrimSpace(m[1])
				name = strings.TrimSpace(m[2])
			}
			if code == "" || name == "" || seenCode[code] {
				return
			}
			seenCode[code] = true
			departments = append(departments, DepartmentRef{Code: code, Name: name})
		})
	}
	return teachers, departments, nil
}

// teacherScheduleColumnCount 是教师课表 #dataList 的列数（序号起，到分组名止）。
const teacherScheduleColumnCount = 12

func teacherScheduleCell(cells []*html.Node, index int) string {
	if index < 0 || index >= len(cells) {
		return ""
	}
	return normalizeSpaces(Text(cells[index]))
}

// ParseTeacherScheduleHTML 解析教师课表的 #dataList 表格。
//
// 列缺失/为空一律按空串处理——教务对网课、未排地点这类记录本来就留空，不能因为
// 某一列为空就丢掉整行。表头行（`序号` 开头或含「上课班级」「开课课程」）与
// 只有序号列的装饰行跳过。
func ParseTeacherScheduleHTML(page []byte) ([]TeacherCourse, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, fmt.Errorf("HTML 解析失败：%w", err)
	}
	table := ByID(doc, "dataList")
	if table == nil {
		return nil, fmt.Errorf("教师课表页里没有 #dataList 表格（可能未登录或页面改版）")
	}
	var out []TeacherCourse
	for _, row := range TableRows(table) {
		cells := RowCells(row)
		if len(cells) == 0 {
			continue
		}
		values := make([]string, teacherScheduleColumnCount)
		for i := range values {
			values[i] = teacherScheduleCell(cells, i)
		}
		if isTeacherHeaderRow(values) {
			continue
		}
		// 只有序号列有内容的行是分页/装饰行。
		empty := true
		for _, v := range values[1:] {
			if v != "" {
				empty = false
				break
			}
		}
		if empty {
			continue
		}
		course := TeacherCourse{
			CourseName: values[4],
			Teacher:    values[5],
			Department: values[6],
			TimeRaw:    values[7],
			Location:   values[8],
			WeekRaw:    values[9],
			WeekType:   values[10],
			GroupName:  values[11],
		}
		course.DayIndex, course.StartSection, course.SectionCount = teacherFirstSlot(values[7])
		course.Weeks = teacherActiveWeeks(values[9], values[10])
		out = append(out, course)
	}
	return out, nil
}

// isTeacherHeaderRow 判断一行是否为表头。
func isTeacherHeaderRow(values []string) bool {
	if len(values) == 0 {
		return false
	}
	if strings.Contains(values[0], "序号") {
		return true
	}
	joined := strings.Join(values, "|")
	return strings.Contains(joined, "上课班级") || strings.Contains(joined, "开课课程")
}

var (
	teacherTimeCodeRe = regexp.MustCompile(`^\d+$`)
	teacherPagerRe    = regexp.MustCompile(`共\s*(\d+)\s*页\s*(\d+)\s*条`)
)

// teacherFirstSlot 解析「开课时间」列里的第一个可用时段编码。
func teacherFirstSlot(raw string) (dayIndex, startSection, sectionCount int) {
	for _, token := range strings.Fields(raw) {
		if d, s, c, ok := parseTeacherTimeCode(token); ok {
			return d, s, c
		}
	}
	return 0, 0, 0
}

// parseTeacherTimeCode 解析单个「开课时间」编码（样本验证：`5080910` = 周五 8-10 节）。
//
// 格式：首位是星期（1=周一…7=周日），其余每两位一节，列出占用的每一节；
// 取最小/最大节号还原连续的一段。非纯数字（教务若改回「星期五 8-10 节」）
// 一律解析失败而不是猜，错开一格比不显示更难发现。
func parseTeacherTimeCode(token string) (dayIndex, startSection, sectionCount int, ok bool) {
	token = strings.TrimSpace(token)
	if !teacherTimeCodeRe.MatchString(token) {
		return 0, 0, 0, false
	}
	// 首位星期 + 若干两位节号 ⇒ 长度为奇数；长度 1 或偶数都不合法。
	if len(token) < 3 || len(token)%2 == 0 {
		return 0, 0, 0, false
	}
	day, err := strconv.Atoi(token[:1])
	if err != nil || day < 1 || day > 7 {
		return 0, 0, 0, false
	}
	minSection, maxSection := 0, 0
	rest := token[1:]
	for i := 0; i+2 <= len(rest); i += 2 {
		section, err := strconv.Atoi(rest[i : i+2])
		if err != nil || section < 1 || section > 14 {
			return 0, 0, 0, false
		}
		if minSection == 0 || section < minSection {
			minSection = section
		}
		if section > maxSection {
			maxSection = section
		}
	}
	if minSection == 0 {
		return 0, 0, 0, false
	}
	return day - 1, minSection, maxSection - minSection + 1, true
}

// stripWeekDecorations 归一化周次文本：全角括号转半角、去掉「周次」「周」字样。
func stripWeekDecorations(raw string) string {
	s := strings.TrimSpace(raw)
	s = strings.ReplaceAll(s, "（", "(")
	s = strings.ReplaceAll(s, "）", ")")
	s = strings.ReplaceAll(s, "周次", "")
	s = strings.ReplaceAll(s, "周", "")
	return s
}

// expandWeekText 把周次文本展开成周次列表；解析不出来时返回 nil（不是 1..20）。
func expandWeekText(raw string) []int {
	normalized := stripWeekDecorations(raw)
	if normalized == "" {
		return nil
	}
	return week.ExpandWeekExpression(normalized)
}

// defaultTeachingWeeks 是「周次未知」时采用的兜底周次（1..20）。
func defaultTeachingWeeks() []int {
	out := make([]int, 0, 20)
	for w := 1; w <= 20; w++ {
		out = append(out, w)
	}
	return out
}

// teacherActiveWeeks 展开「上课周次」并按「单双周」过滤。
//
// 周次为空/未知时按 1..20 处理（教务没给周次的课仍要能排进课表）。
func teacherActiveWeeks(weekRaw, weekType string) []int {
	weeks := expandWeekText(weekRaw)
	if len(weeks) == 0 {
		weeks = defaultTeachingWeeks()
	}
	odd := strings.Contains(weekType, "单")
	even := strings.Contains(weekType, "双")
	if !odd && !even {
		return weeks
	}
	out := make([]int, 0, len(weeks))
	for _, w := range weeks {
		if (odd && w%2 == 1) || (even && w%2 == 0) {
			out = append(out, w)
		}
	}
	return out
}

// ParseTeacherPageInfo 解析教师课表分页文案「共 N 页 M 条」。
//
// 拿不到（文案改版 / 只有一页且无分页文案）时 ok = false，由调用方按
// 「靠下一页空或重复收尾」处理。
func ParseTeacherPageInfo(page []byte) (pages, count int, ok bool) {
	doc, err := ParseHTML(page)
	if err != nil {
		return 0, 0, false
	}
	text := normalizeSpaces(Text(doc))
	m := teacherPagerRe.FindStringSubmatch(text)
	if m == nil {
		return 0, 0, false
	}
	pages, _ = strconv.Atoi(m[1])
	count, _ = strconv.Atoi(m[2])
	return pages, count, true
}
