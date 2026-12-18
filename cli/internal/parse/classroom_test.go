package parse

import "testing"

func TestParseBuildingsJSON(t *testing.T) {
	buildings, err := ParseBuildingsJSON([]byte(`[
		{"dm":"01","dmmc":"第一教学楼"},
		{"dm":"","dmmc":"缺编号"},
		{"dm":"02"},
		{"dm":123,"dmmc":"数字编号"},
		{"dm":"03","dmmc":" 第三教学楼 "}
	]`))
	if err != nil {
		t.Fatal(err)
	}
	if len(buildings) != 3 {
		t.Fatalf("buildings = %+v, want 3", buildings)
	}
	if buildings[0] != (Building{ID: "01", Name: "第一教学楼"}) {
		t.Fatalf("buildings[0] = %+v", buildings[0])
	}
	// 数字编号按文本处理（教务偶尔把 dm 写成数字）。
	if buildings[1] != (Building{ID: "123", Name: "数字编号"}) {
		t.Fatalf("buildings[1] = %+v", buildings[1])
	}
	if buildings[2].Name != "第三教学楼" {
		t.Fatalf("buildings[2] = %+v", buildings[2])
	}
}

func TestParseBuildingsJSONErrors(t *testing.T) {
	if _, err := ParseBuildingsJSON([]byte(`{"dm":"01"}`)); err == nil {
		t.Fatal("want error for non-array top level")
	}
	if _, err := ParseBuildingsJSON([]byte(`not json`)); err == nil {
		t.Fatal("want error for invalid JSON")
	}
	if _, err := ParseBuildingsJSON([]byte("  \n ")); err == nil {
		t.Fatal("want error for empty body")
	}
}

// 教室课表样本：1 + 7 个数据列（覆盖第 0..6 列，含跨天与第 14 节）。
const sampleClassroomScheduleHTML = `<html><body>
<table id="kbtable">
<tr><th></th><th colspan="6">星期一</th><th colspan="6">星期二</th><th></th><th></th><th></th><th></th><th></th></tr>
<tr><td>教室\节次</td><td>010203</td><td>0405</td><td>0607</td><td>080910</td><td>111213</td><td>14</td><td>010203</td></tr>
<tr>
<td><nobr>I-201</nobr></td>
<td><nobr><div class="kbcontent1">高等数学<br>李鹏<br>(2-6,8-10周)<br>9231082601,9231082602</div></nobr></td>
<td><nobr>&nbsp;</nobr></td>
<td><nobr>&nbsp;</nobr></td>
<td><nobr><div class="kbcontent1">程序设计<br>赵六 (3-5周)<br>临班1</div></nobr></td>
<td><nobr>&nbsp;</nobr></td>
<td><nobr><div class="kbcontent1">体育<br>课程中心<br>(6周)</div></nobr></td>
<td><nobr><div class="kbcontent">英语<br>张三<br>(1-2周)<br>临班2</div></nobr></td>
</tr>
<tr><td>II-305</td><td> </td><td> </td><td> </td><td> </td><td> </td><td> </td><td> </td></tr>
</table>
</body></html>`

func TestParseClassroomScheduleHTML(t *testing.T) {
	courses, err := ParseClassroomScheduleHTML([]byte(sampleClassroomScheduleHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(courses) != 4 {
		t.Fatalf("courses = %d: %+v", len(courses), courses)
	}

	mathCourse := courses[0]
	if mathCourse.Room != "I-201" || mathCourse.CourseName != "高等数学" || mathCourse.Teacher != "李鹏" {
		t.Fatalf("course[0] = %+v", mathCourse)
	}
	if mathCourse.WeekRaw != "2-6,8-10周" || !equalInts(mathCourse.Weeks, []int{2, 3, 4, 5, 6, 8, 9, 10}) {
		t.Fatalf("course[0] weeks = %q %v", mathCourse.WeekRaw, mathCourse.Weeks)
	}
	if mathCourse.ClassName != "9231082601,9231082602" {
		t.Fatalf("course[0].ClassName = %q", mathCourse.ClassName)
	}
	if mathCourse.DayIndex != 0 || mathCourse.StartSection != 1 || mathCourse.SectionCount != 3 {
		t.Fatalf("course[0] slot = day %d start %d count %d",
			mathCourse.DayIndex, mathCourse.StartSection, mathCourse.SectionCount)
	}

	// 第 3 个数据列 = 周一第 4 组（8-10 节）；周次和教师挤在同一段。
	programming := courses[1]
	if programming.CourseName != "程序设计" || programming.Teacher != "赵六" {
		t.Fatalf("course[1] = %+v", programming)
	}
	if programming.WeekRaw != "3-5周" || programming.ClassName != "临班1" {
		t.Fatalf("course[1] weeks/class = %q/%q", programming.WeekRaw, programming.ClassName)
	}
	if programming.DayIndex != 0 || programming.StartSection != 8 || programming.SectionCount != 3 {
		t.Fatalf("course[1] slot = %+v", programming)
	}

	// 第 5 组是中午第 14 节；缺班级段时为空。
	peClass := courses[2]
	if peClass.DayIndex != 0 || peClass.StartSection != 14 || peClass.SectionCount != 1 {
		t.Fatalf("course[2] slot = %+v", peClass)
	}
	if peClass.ClassName != "" {
		t.Fatalf("course[2].ClassName = %q, want empty", peClass.ClassName)
	}

	// 第 6 个数据列 = 周二第 1 组。
	english := courses[3]
	if english.DayIndex != 1 || english.StartSection != 1 || english.SectionCount != 3 {
		t.Fatalf("course[3] slot = %+v", english)
	}
}

func TestParseClassroomScheduleHTMLMissingTable(t *testing.T) {
	if _, err := ParseClassroomScheduleHTML([]byte(`<html><body>err</body></html>`)); err == nil {
		t.Fatal("want error when #kbtable is missing")
	}
}

func TestParseClassroomScheduleHTMLEmptyGrid(t *testing.T) {
	courses, err := ParseClassroomScheduleHTML([]byte(`<html><body><table id="kbtable">
<tr><th></th><th>星期一</th></tr>
<tr><td>教室\节次</td><td>010203</td></tr>
</table></body></html>`))
	if err != nil {
		t.Fatal(err)
	}
	if len(courses) != 0 {
		t.Fatalf("courses = %+v, want empty", courses)
	}
}

const sampleFreeClassroomsHTML = `<html><body>
<table id="dataList">
<tr><td colspan="4">第 5 周 星期一 空闲教室</td></tr>
<tr><td>教室</td><td>第一大节</td><td>第二大节</td><td>中午</td></tr>
<tr jsbh="101"><td>I-201(60/30)</td><td></td><td>有课</td><td>&nbsp;</td></tr>
<tr jsbh="102"><td>I-202</td><td>有课</td><td>有课</td><td>有课</td></tr>
<tr jsbh="103"><td>I-203(30/5)</td><td></td></tr>
<tr><td>（分页装饰行，没有 jsbh）</td><td></td><td></td><td></td></tr>
</table>
</body></html>`

func TestParseFreeClassroomsHTML(t *testing.T) {
	rooms, err := ParseFreeClassroomsHTML([]byte(sampleFreeClassroomsHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(rooms) != 2 {
		t.Fatalf("rooms = %d: %+v", len(rooms), rooms)
	}
	first := rooms[0]
	if first.Room != "I-201" || first.Capacity != 60 || first.Borrowed != 30 {
		t.Fatalf("rooms[0] = %+v", first)
	}
	if !equalStrings(first.FreeSections, []string{"第一大节", "中午"}) {
		t.Fatalf("rooms[0].FreeSections = %v", first.FreeSections)
	}
	// 没有 (容量/借用人次) 后缀时容量与借用人次为 0；全占满时 FreeSections 为空。
	second := rooms[1]
	if second.Room != "I-202" || second.Capacity != 0 || second.Borrowed != 0 || len(second.FreeSections) != 0 {
		t.Fatalf("rooms[1] = %+v", second)
	}
}

func TestParseFreeClassroomsHTMLMissingTable(t *testing.T) {
	if _, err := ParseFreeClassroomsHTML([]byte(`<html><body>err</body></html>`)); err == nil {
		t.Fatal("want error when #dataList is missing")
	}
}

func TestParseFreeClassroomsHTMLTooShort(t *testing.T) {
	rooms, err := ParseFreeClassroomsHTML([]byte(`<html><body><table id="dataList">
<tr><td>教室</td><td>第一大节</td></tr>
</table></body></html>`))
	if err != nil {
		t.Fatal(err)
	}
	if len(rooms) != 0 {
		t.Fatalf("rooms = %+v, want empty", rooms)
	}
}

func equalStrings(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}
