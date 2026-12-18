package parse

import "testing"

const sampleTermsHTML = `<html><body>
<select name="xnxq01id">
  <option value="">请选择</option>
  <option value="2026-2027-1" selected>2026-2027-1</option>
  <option value="2025-2026-2">2025-2026-2</option>
</select></body></html>`

func TestParseSemesterOptions(t *testing.T) {
	terms, current, err := ParseSemesterOptions([]byte(sampleTermsHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(terms) != 2 {
		t.Fatalf("terms = %+v", terms)
	}
	if current != "2026-2027-1" {
		t.Fatalf("current = %q", current)
	}
	if !terms[0].Current {
		t.Fatalf("first term should be current: %+v", terms[0])
	}
}

const sampleExamsHTML = `<html><body>
<table id="dataList">
<tr><th>序号</th><th>学期</th><th>课程号</th><th>课程名</th><th>考试时间</th><th>考场</th><th>座位号</th></tr>
<tr><td>1</td><td>2026-2027-1</td><td>21420102</td><td>电机学</td><td>2027-01-12 09:00~11:00</td><td>Ⅳ-A201</td><td>15</td></tr>
<tr><td>2</td><td>2026-2027-1</td><td>21420103</td><td>高数</td><td>2027-01-05 14:00</td><td>Ⅱ-101</td><td></td></tr>
</table></body></html>`

func TestParseExamsHTML(t *testing.T) {
	exams, err := ParseExamsHTML([]byte(sampleExamsHTML), "2026-2027-1")
	if err != nil {
		t.Fatal(err)
	}
	if len(exams) != 2 {
		t.Fatalf("exams = %+v", exams)
	}
	if exams[0].Date != "2027-01-05" {
		t.Fatalf("sorted exams should start 2027-01-05, got %+v", exams[0])
	}
	var motor *int
	for i := range exams {
		if exams[i].Course == "电机学" {
			motor = &i
		}
	}
	if motor == nil {
		t.Fatal("电机学 missing")
	}
	e := exams[*motor]
	if e.Date != "2027-01-12" || e.StartMin == nil || *e.StartMin != 540 || e.EndMin == nil || *e.EndMin != 660 {
		t.Fatalf("exam time = %+v (%v, %v)", e, e.StartMin, e.EndMin)
	}
	if e.Location != "Ⅳ-A201" || e.Seat != "15" {
		t.Fatalf("exam detail = %+v", e)
	}
}

const sampleScoresHTML = `<html><body>
<table id="dataList">
<tr><th>序号</th><th>学期</th><th>课程号</th><th>课程名</th><th>成绩</th><th>成绩标识</th><th>学分</th><th>学时</th><th>考核方式</th><th>课程属性</th><th>课程性质</th><th>任课教师</th></tr>
<tr><td>1</td><td>2026-2027-1</td><td>21420102</td><td>电机学</td><td>85</td><td></td><td>3</td><td>48</td><td>考试</td><td>必修</td><td>专业教育课</td><td>耿伟伟</td></tr>
<tr><td>2</td><td>2026-2027-1</td><td>21420103</td><td>体育</td><td>合格</td><td></td><td>1</td><td>32</td><td>考查</td><td>必修</td><td>体育</td><td>张三</td></tr>
<tr><td>3</td><td>2025-2026-2</td><td>21420104</td><td>英语</td><td>优</td><td></td><td>2</td><td>32</td><td>考试</td><td>必修</td><td>外语</td><td>李四</td></tr>
</table></body></html>`

func TestParseScoresHTML(t *testing.T) {
	scores, err := ParseScoresHTML([]byte(sampleScoresHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(scores) != 3 {
		t.Fatalf("scores = %+v", scores)
	}
	byCourse := map[string]int{}
	for i, s := range scores {
		byCourse[s.Course] = i
	}
	motor := scores[byCourse["电机学"]]
	if motor.Score == nil || *motor.Score != 85 || motor.Credit != 3 || motor.CourseCode != "21420102" {
		t.Fatalf("motor score = %+v", motor)
	}
	pe := scores[byCourse["体育"]]
	if pe.Score != nil || pe.Passed == nil || !*pe.Passed {
		t.Fatalf("体育 should pass by 合格: %+v", pe)
	}
	english := scores[byCourse["英语"]]
	if english.Score == nil || *english.Score != 90 {
		t.Fatalf("英语 优 should be 90: %+v", english)
	}
}

func TestParseSemesterStart(t *testing.T) {
	page := []byte(`<html><body><table><tr><td>第1周</td><td title="2026年08月24">2026-08-24</td></tr></table></body></html>`)
	start, ok := ParseSemesterStart(page, "2026-2027-1")
	if !ok || start.Format("2006-01-02") != "2026-08-24" {
		t.Fatalf("start = %v, %v", start, ok)
	}
}

func TestParseSemesterStartFromWeekTable(t *testing.T) {
	page := []byte(`<html><body><table>
<tr><td>周次</td><td>星期一</td><td>星期二</td><td>星期三</td><td>星期四</td><td>星期五</td><td>星期六</td><td>星期日</td></tr>
<tr><td>1</td><td>24</td><td>25</td><td>26</td><td>27</td><td>28</td><td>08月29日</td><td>08月30日</td></tr>
<tr><td>2</td><td>31</td><td>01</td><td>02</td><td>03</td><td>04</td><td>09月05日</td><td>09月06日</td></tr>
</table></body></html>`)
	start, ok := ParseSemesterStart(page, "2026-2027-1")
	if !ok || start.Format("2006-01-02") != "2026-08-24" {
		t.Fatalf("start = %v, %v", start, ok)
	}
	// 第二学期：2 月属于学年后半段。
	page2 := []byte(`<table>
<tr><td>周次</td><td>星期一</td><td>星期二</td><td>星期三</td><td>星期四</td><td>星期五</td><td>星期六</td><td>星期日</td></tr>
<tr><td>1</td><td>23</td><td>24</td><td>25</td><td>26</td><td>27</td><td>02月28日</td><td>03月01日</td></tr>
</table>`)
	start2, ok2 := ParseSemesterStart(page2, "2025-2026-2")
	if !ok2 || start2.Format("2006-01-02") != "2026-02-23" {
		t.Fatalf("start2 = %v, %v", start2, ok2)
	}
}

func TestParseFormValues(t *testing.T) {
	page := []byte(`<html><body><form><input type="hidden" name="cj0701id" value=""><input type="text" name="demo" value="x"><select name="xnxq01id"><option value="a">A</option><option value="b" selected>B</option></select><input type="submit" name="go" value="1"></form></body></html>`)
	values, err := ParseFormValues(page)
	if err != nil {
		t.Fatal(err)
	}
	if values.Get("xnxq01id") != "b" || values.Get("demo") != "x" || values.Get("cj0701id") != "" {
		t.Fatalf("values = %v", values)
	}
	if values.Has("go") {
		t.Fatalf("submit button should be skipped")
	}
}
