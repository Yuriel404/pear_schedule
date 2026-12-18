package parse

import (
	"testing"

	"njust-cli/internal/model"
)

const sampleScheduleHTML = `<html><body>
<table id="kbtable">
<tr><th></th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
<tr><th>第一大节</th>
<td>
 <input type="hidden" name="jx0415zbdiv_1" value="a-4-1"/>
 <div id="a-4-1" class="kbcontent1">航天火工品技术<br/><font title='周次(节次)'>5-6,8-12(周)</font><br/></div>
 <div id="a-4-2" class="kbcontent">航天火工品技术<br/><font title='老师'>吴立志</font><br/><font title='周次(节次)'>5-6,8-12(周)</font><br/><font title='教室'>Ⅳ-C102</font><br/></div>
</td>
<td> </td><td> </td><td> </td><td> </td><td> </td><td> </td></tr>
<tr><th>第四大节</th>
<td> </td><td> </td><td>
 <div class="kbcontent">航天火工品技术<br/><font title='老师'>吴立志</font><br/><font title='周次(节次)'>11[单周]</font><br/><font title='教室'>Ⅳ-C206</font><br/></div>
</td><td> </td><td> </td><td> </td><td> </td></tr>
<tr><th>中午</th>
<td> </td><td> </td><td> </td>
<td>
 <div class="kbcontent">文化遗产与自然遗产<br/><font title='老师'>课程中心</font><br/><font title='周次(节次)'>6(周)</font><br/><font title='教室'>线上</font><br/></div>
</td><td> </td><td> </td><td> </td></tr>
</table>
<table id="dataList">
<tr><th>序号</th><th>课程号</th><th>课序号</th><th>课程名称</th><th>教师</th><th>时间</th><th>学分</th><th>地点</th><th>课程属性</th><th>选课阶段</th></tr>
<tr><td>1</td><td>36700002</td><td>11</td><td>航天火工品技术</td><td>吴立志</td><td>星期一(2-3小节)</td><td>0.2</td><td>Ⅳ-C102</td><td>必修</td><td>预置</td></tr>
<tr><td>2</td><td>36700003</td><td>12</td><td>文化遗产与自然遗产</td><td>课程中心</td><td>星期四(14-14小节)</td><td>0.1</td><td>线上</td><td>选修</td><td>预置</td></tr>
</table>
</body></html>`

func TestParseScheduleGridHTML(t *testing.T) {
	grid, err := ParseScheduleGridHTML([]byte(sampleScheduleHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(grid) != 3 {
		t.Fatalf("grid lessons = %d, want 3: %+v", len(grid), grid)
	}
	var monday *GridLesson
	for i := range grid {
		if grid[i].DayIndex == 0 {
			monday = &grid[i]
		}
	}
	if monday == nil {
		t.Fatal("monday lesson missing")
	}
	if monday.Title != "航天火工品技术" || monday.Teacher != "吴立志" || monday.Classroom != "Ⅳ-C102" {
		t.Fatalf("monday lesson = %+v", monday)
	}
	if len(monday.Weeks) != 7 || monday.BigSection != 0 {
		t.Fatalf("monday weeks = %v big = %d", monday.Weeks, monday.BigSection)
	}
}

func TestParseScheduleListHTML(t *testing.T) {
	list, err := ParseScheduleListHTML([]byte(sampleScheduleHTML))
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 2 {
		t.Fatalf("list courses = %d", len(list))
	}
	c := list[0]
	if c.Title != "航天火工品技术" || c.CourseCode != "36700002" || c.Credit != "0.2" {
		t.Fatalf("list course = %+v", c)
	}
	if len(c.Slots) != 1 || c.Slots[0].DayIndex != 0 || c.Slots[0].StartSection != 2 || c.Slots[0].SectionCount != 2 {
		t.Fatalf("slots = %+v", c.Slots)
	}
	midday := list[1]
	if len(midday.Slots) != 1 || midday.Slots[0].StartSection != 14 {
		t.Fatalf("midday slots = %+v", midday.Slots)
	}
}

func TestMergeHTMLSchedule(t *testing.T) {
	grid, list, err := ParseScheduleHTML([]byte(sampleScheduleHTML))
	if err != nil {
		t.Fatal(err)
	}
	courses, warnings := MergeHTMLSchedule(grid, list)
	if len(warnings) != 0 {
		t.Fatalf("warnings = %v", warnings)
	}
	if len(courses) != 3 {
		t.Fatalf("merged courses = %d, want 3: %+v", len(courses), courses)
	}
	// 列表把航天火工品技术定位到第 2-3 节，周次来自网格。
	var aero *model.Course
	for i := range courses {
		if courses[i].Title == "航天火工品技术" && courses[i].DayIndex == 0 {
			aero = &courses[i]
		}
	}
	if aero == nil {
		t.Fatal("merged aero course missing")
	}
	if aero.StartSection != 2 || aero.SectionCount != 2 {
		t.Fatalf("aero sections = %d+%d", aero.StartSection, aero.SectionCount)
	}
	if len(aero.Weeks) != 7 || aero.WeeksUnconfirmed {
		t.Fatalf("aero weeks = %v unconfirmed=%v", aero.Weeks, aero.WeeksUnconfirmed)
	}
	// 中午课补进第 14 节，周次来自网格。
	foundMidday := false
	for _, c := range courses {
		if c.Title == "文化遗产与自然遗产" && c.StartSection == 14 && c.SectionCount == 1 {
			foundMidday = true
			if len(c.Weeks) != 1 || c.Weeks[0] != 6 {
				t.Fatalf("midday weeks = %v", c.Weeks)
			}
		}
	}
	if !foundMidday {
		t.Fatal("midday course not merged")
	}
}
