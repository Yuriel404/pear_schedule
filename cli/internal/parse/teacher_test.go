package parse

import "testing"

const sampleTeacherDirectoryHTML = `<html><body>
<form>
<select name="jg0101id">
  <option value="">-请选择-</option>
  <option value="30047">宗士增</option>
  <option value="4328BDEA112C4D418CBDF59B59408BF5">谌瑞宇</option>
  <option value="30047">宗士增（重复项）</option>
  <option value="wj001">&nbsp;</option>
  <option value="30048">   </option>
</select>
<select name="skyx">
  <option value="">-请选择-</option>
  <option value="001">[001]机械工程学院</option>
  <option value="0VfOo4Byom">[065]中法工程师学院</option>
  <option value="003">003 化学与化工学院</option>
  <option value="KeL">[065]中法工程师学院（重复编号）</option>
</select>
</form>
</body></html>`

func TestParseTeacherDirectoryHTML(t *testing.T) {
	teachers, departments, err := ParseTeacherDirectoryHTML([]byte(sampleTeacherDirectoryHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(teachers) != 2 {
		t.Fatalf("teachers = %+v, want 2", teachers)
	}
	if teachers[0] != (TeacherRef{ID: "30047", Name: "宗士增"}) {
		t.Fatalf("teachers[0] = %+v", teachers[0])
	}
	if teachers[1].ID != "4328BDEA112C4D418CBDF59B59408BF5" || teachers[1].Name != "谌瑞宇" {
		t.Fatalf("teachers[1] = %+v", teachers[1])
	}
	// 占位项 / 空姓名跳过，重复 ID 只保留第一次。
	for _, teacher := range teachers {
		if teacher.ID == "" || teacher.Name == "" {
			t.Fatalf("empty teacher kept: %+v", teacher)
		}
	}
	if len(departments) != 3 {
		t.Fatalf("departments = %+v, want 3", departments)
	}
	if departments[1].Code != "065" || departments[1].Name != "中法工程师学院" {
		t.Fatalf("departments[1] = %+v", departments[1])
	}
	// 文本里没有 [编号] 前缀时退回用 value 当编号。
	if departments[2].Code != "003" || departments[2].Name != "003 化学与化工学院" {
		t.Fatalf("departments[2] = %+v", departments[2])
	}
}

func TestParseTeacherDirectoryHTMLTolerant(t *testing.T) {
	// 缺院系下拉框不算错：教师名单仍然可用。
	teachers, departments, err := ParseTeacherDirectoryHTML([]byte(
		`<html><body><select name="jg0101id"><option value="1">甲</option></select></body></html>`))
	if err != nil {
		t.Fatal(err)
	}
	if len(teachers) != 1 || len(departments) != 0 {
		t.Fatalf("teachers=%+v departments=%+v", teachers, departments)
	}
	// 缺教师下拉框必须明确报错。
	if _, _, err := ParseTeacherDirectoryHTML([]byte(`<html><body></body></html>`)); err == nil {
		t.Fatal("want error when jg0101id select is missing")
	}
}

const sampleTeacherScheduleHTML = `<html><body>
<table id="dataList">
<tr><th>序号</th><th>上课班级</th><th>排课人数</th><th>开课编号</th><th>开课课程</th><th>授课教师</th><th>教师所在院系</th><th>开课时间</th><th>上课地点</th><th>上课周次</th><th>单双周</th><th>分组名</th></tr>
<tr><td>1</td><td>临班1</td><td>30</td><td>YT000105-0</td><td>装备防护技术</td><td>宗士增</td><td>000</td><td>5080910</td><td>江阴致源B107</td><td>7-11</td><td>全周</td><td></td></tr>
<tr><td>2</td><td>临班2</td><td>20</td><td>11123301-1</td><td>高等数学</td><td>张三</td><td>071</td><td>2111213</td><td>Ⅳ-C212</td><td>4-6,8-15</td><td>单周</td><td>分组A</td></tr>
<tr><td>3</td><td>临班3</td><td>10</td><td>X-0</td><td>周次未知课</td><td>李四</td><td>001</td><td>10505</td><td></td><td></td><td></td><td></td></tr>
<tr><td>4</td><td>临班4</td><td>10</td><td>Y-0</td><td>多时段课</td><td>王五</td><td>002</td><td>5080910 2111213</td><td>线上</td><td>未知</td><td>双周</td><td></td></tr>
<tr><td>5</td><td>临班5</td><td>10</td><td>Z-0</td><td>缺列课</td><td>赵六</td></tr>
<tr><td>6</td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
</table>
</body></html>`

func TestParseTeacherScheduleHTML(t *testing.T) {
	courses, err := ParseTeacherScheduleHTML([]byte(sampleTeacherScheduleHTML))
	if err != nil {
		t.Fatal(err)
	}
	// 表头、只有序号列的行、以及后面全空的行都跳过。
	if len(courses) != 5 {
		t.Fatalf("courses = %d: %+v", len(courses), courses)
	}

	daily := courses[0]
	if daily.CourseName != "装备防护技术" || daily.Teacher != "宗士增" || daily.Department != "000" {
		t.Fatalf("course[0] = %+v", daily)
	}
	if daily.DayIndex != 4 || daily.StartSection != 8 || daily.SectionCount != 3 {
		t.Fatalf("course[0] slot = day %d start %d count %d", daily.DayIndex, daily.StartSection, daily.SectionCount)
	}
	if daily.WeekRaw != "7-11" || daily.WeekType != "全周" {
		t.Fatalf("course[0] weeks = %q/%q", daily.WeekRaw, daily.WeekType)
	}
	if want := []int{7, 8, 9, 10, 11}; !equalInts(daily.Weeks, want) {
		t.Fatalf("course[0].Weeks = %v, want %v", daily.Weeks, want)
	}

	// 单双周是独立一列，要在展开周次后再过滤。
	mathCourse := courses[1]
	if mathCourse.DayIndex != 1 || mathCourse.StartSection != 11 || mathCourse.SectionCount != 3 {
		t.Fatalf("course[1] slot = %+v", mathCourse)
	}
	if want := []int{5, 9, 11, 13, 15}; !equalInts(mathCourse.Weeks, want) {
		t.Fatalf("course[1].Weeks = %v, want %v", mathCourse.Weeks, want)
	}
	if mathCourse.GroupName != "分组A" {
		t.Fatalf("course[1].GroupName = %q", mathCourse.GroupName)
	}

	// 周次为空/未知 → 1..20。
	unknown := courses[2]
	if len(unknown.Weeks) != 20 || unknown.Weeks[0] != 1 || unknown.Weeks[19] != 20 {
		t.Fatalf("course[2].Weeks = %v", unknown.Weeks)
	}

	// 多个时段编码时取第一个；未知周次再按双周过滤。
	multi := courses[3]
	if multi.DayIndex != 4 || multi.StartSection != 8 || multi.SectionCount != 3 {
		t.Fatalf("course[3] slot = day %d start %d count %d", multi.DayIndex, multi.StartSection, multi.SectionCount)
	}
	if len(multi.Weeks) != 10 || multi.Weeks[0] != 2 || multi.Weeks[9] != 20 {
		t.Fatalf("course[3].Weeks = %v", multi.Weeks)
	}

	// 缺列的行不能整行丢掉。
	short := courses[4]
	if short.CourseName != "缺列课" || short.Teacher != "赵六" {
		t.Fatalf("course[4] = %+v", short)
	}
	if short.DayIndex != 0 || short.StartSection != 0 || short.SectionCount != 0 {
		t.Fatalf("course[4] slot = %+v", short)
	}
}

func TestParseTeacherScheduleHTMLRaggedRows(t *testing.T) {
	// 只有序号的行是分页/装饰行，跳过；缺列的行照样保留（课程名可能为空）。
	html := `<html><body><table id="dataList">
<tr><td>1</td></tr>
<tr><td>2</td><td>临班2</td><td>30</td></tr>
<tr><td>3</td><td>临班3</td><td>30</td><td>C1</td><td>课程A</td></tr>
</table></body></html>`
	courses, err := ParseTeacherScheduleHTML([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	if len(courses) != 2 {
		t.Fatalf("courses = %+v, want 2", courses)
	}
	if courses[0].CourseName != "" || courses[0].TimeRaw != "" {
		t.Fatalf("courses[0] = %+v", courses[0])
	}
	if courses[1].CourseName != "课程A" || courses[1].Location != "" {
		t.Fatalf("courses[1] = %+v", courses[1])
	}
}

func TestParseTeacherScheduleHTMLMissingTable(t *testing.T) {
	if _, err := ParseTeacherScheduleHTML([]byte(`<html><body>请先登录系统</body></html>`)); err == nil {
		t.Fatal("want error when #dataList is missing")
	}
}

func TestParseTeacherScheduleHTMLEmptyTable(t *testing.T) {
	courses, err := ParseTeacherScheduleHTML([]byte(
		`<html><body><table id="dataList"><tr><th>序号</th><th>上课班级</th></tr></table></body></html>`))
	if err != nil {
		t.Fatal(err)
	}
	if len(courses) != 0 {
		t.Fatalf("courses = %+v, want empty", courses)
	}
}

func TestParseTeacherTimeCode(t *testing.T) {
	cases := []struct {
		token      string
		ok         bool
		day, start int
		count      int
	}{
		{"5080910", true, 4, 8, 3},
		{"2111213", true, 1, 11, 3},
		{"10505", true, 0, 5, 1},
		{"714", true, 6, 14, 1},
		{"", false, 0, 0, 0},
		{"123", false, 0, 0, 0},     // 节号 23 越界
		{"508091", false, 0, 0, 0},  // 偶数长度（两位分节不完整）
		{"8080910", false, 0, 0, 0}, // 星期 8 不存在
		{"星期五 8-10 节", false, 0, 0, 0},
	}
	for _, c := range cases {
		day, start, count, ok := parseTeacherTimeCode(c.token)
		if ok != c.ok || day != c.day || start != c.start || count != c.count {
			t.Errorf("parseTeacherTimeCode(%q) = (%d,%d,%d,%v), want (%d,%d,%d,%v)",
				c.token, day, start, count, ok, c.day, c.start, c.count, c.ok)
		}
	}
	// 多时段文本取第一个可解析的编码。
	if day, start, count := teacherFirstSlot("xx 2111213"); day != 1 || start != 11 || count != 3 {
		t.Fatalf("teacherFirstSlot = %d,%d,%d", day, start, count)
	}
}

func TestParseTeacherPageInfo(t *testing.T) {
	pages, count, ok := ParseTeacherPageInfo([]byte(
		`<html><body><table id="dataList"></table><div class="pager">共 2 页 51 条</div></body></html>`))
	if !ok || pages != 2 || count != 51 {
		t.Fatalf("page info = %d,%d,%v", pages, count, ok)
	}
	if _, _, ok := ParseTeacherPageInfo([]byte(`<html><body>没有分页文案</body></html>`)); ok {
		t.Fatal("want ok=false when pager text is missing")
	}
}

func equalInts(a, b []int) bool {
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
