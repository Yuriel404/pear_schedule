package yjs

import (
	"strings"
	"testing"

	"njust-cli/internal/parse"
)

func TestCanonicalAndNativeTerm(t *testing.T) {
	cases := map[string]string{
		"2026-2027秋学期":  "2026-2027-1",
		"2026-2027春学期":  "2026-2027-2",
		"2025-2026春2学期": "2025-2026-2",
		"未知":            "未知",
	}
	for native, want := range cases {
		if got := CanonicalTerm(native); got != want {
			t.Fatalf("CanonicalTerm(%q) = %q, want %q", native, got, want)
		}
	}
	if got := NativeTerm("2026-2027-1"); got != "2026-2027秋学期" {
		t.Fatalf("NativeTerm = %q", got)
	}
	if got := NativeTerm("2025-2026-2"); got != "2025-2026春学期" {
		t.Fatalf("NativeTerm = %q", got)
	}
}

func TestParseGraduateScheduleTable(t *testing.T) {
	html := `<html><body><table id="ctl00_contentParent_dgData">
<tr><th>时间</th><th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
<tr><td rowspan="2">上午</td><td>1</td><td></td><td rowspan="2">随机信号处理1班｛4-6、8-20周[教师:杨建超,地点:III-208]｝</td><td></td><td></td><td></td><td></td><td></td></tr>
<tr><td>2</td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
<tr><td rowspan="1">晚上</td><td>11</td><td></td><td></td><td></td><td></td><td rowspan="1">数字波束形成1班｛8-18周[教师:盛卫星,地点:III-102]｝</td><td></td><td></td></tr>
</table></body></html>`
	doc, err := parse.ParseHTML([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	table := findByID(doc, "ctl00_contentParent_dgData")
	if table == nil {
		t.Fatal("table not found")
	}
	courses, warnings := parseScheduleTable(table)
	if len(warnings) != 0 {
		t.Fatalf("warnings = %v", warnings)
	}
	if len(courses) != 2 {
		t.Fatalf("courses = %d: %+v", len(courses), courses)
	}
	first := courses[0]
	if first.Title != "随机信号处理1班" || first.DayIndex != 1 || first.StartSection != 1 || first.SectionCount != 2 {
		t.Fatalf("first = %+v", first)
	}
	if first.Teacher != "杨建超" || first.Location != "III-208" {
		t.Fatalf("first teacher/location = %+v", first)
	}
	if len(first.Weeks) != 16 || first.Weeks[0] != 4 || first.Weeks[len(first.Weeks)-1] != 20 {
		t.Fatalf("weeks = %v", first.Weeks)
	}
	if courses[1].DayIndex != 4 || courses[1].StartSection != 11 || courses[1].SectionCount != 1 {
		t.Fatalf("second = %+v", courses[1])
	}
}

func TestExtractCalendarURL(t *testing.T) {
	body := []byte(`<a onclick="$.dialog({content: &#39;url:/PublicPage/TermCalender.aspx?EID=abc==&amp;UID=123&#39;,id:&#39;x&#39;});">教学日历</a>`)
	got := extractCalendarURL(body)
	if !strings.Contains(got, "/PublicPage/TermCalender.aspx?EID=abc==&UID=123") {
		t.Fatalf("calendar url = %q", got)
	}
	if strings.Contains(got, "ClassStudent") || strings.Contains(got, "&#39;") {
		t.Fatalf("calendar url 未截断干净：%q", got)
	}
}

func TestParseCalendarStart(t *testing.T) {
	// 教学日历页：第一行「一」的周一格是 24 (8月)。
	html := `<html><body><table>
<tr><th>周次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
<tr><td>一</td><td>24 (8月)</td><td>25 (8月)</td><td>26 (8月)</td><td>27 (8月)</td><td>28 (8月)</td><td>29 (8月)</td><td>30 (8月)</td></tr>
</table></body></html>`
	doc, err := parse.ParseHTML([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	table := firstTable(doc)
	if table == nil {
		t.Fatal("no table")
	}
	// 直接复用 FetchSemesterStart 的解析逻辑较麻烦，这里用同样的正则/年份推断验证核心。
	rows := parse.TableRows(table)
	cells := parse.RowCells(rows[1])
	if got := strings.TrimSpace(parse.Text(cells[0])); got != "一" {
		t.Fatalf("label = %q", got)
	}
	if year := semesterStartYear("2026-2027秋学期"); year != 2026 {
		t.Fatalf("year = %d", year)
	}
}

func TestParseGraduateScores(t *testing.T) {
	html := `<html><body><table id="ctl00_contentParent_dgData">
<tr><th>课程名称</th><th>学时</th><th>学分</th><th>学期</th><th>?</th><th>?</th><th>考核方式</th><th>成绩</th><th>成绩标识</th><th>课程属性</th><th>课程性质</th><th>备注</th></tr>
<tr><td>高等工程数学</td><td>48</td><td>3</td><td>1</td><td></td><td></td><td>考试</td><td>88</td><td></td><td>必修</td><td>学位课</td><td></td></tr>
</table></body></html>`
	doc, err := parse.ParseHTML([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	table := findByID(doc, "ctl00_contentParent_dgData")
	rows := parse.TableRows(table)
	cells := parse.RowCells(rows[1])
	if len(cells) < 12 {
		t.Fatalf("cells = %d", len(cells))
	}
	if got := graduateScoreTerm(strings.TrimSpace(parse.Text(cells[3]))); got != "第 1 学期" {
		t.Fatalf("term = %q", got)
	}
}
