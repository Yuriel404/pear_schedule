package parse

import (
	"os"
	"path/filepath"
	"testing"
)

func readFixture(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("..", "..", "testdata", name))
	if err != nil {
		t.Fatalf("read fixture %s: %v", name, err)
	}
	return data
}

func TestParseScheduleXLSAll(t *testing.T) {
	data := readFixture(t, "schedule_2026-2027-1_all.xls")
	result, err := ParseScheduleXLS(data)
	if err != nil {
		t.Fatalf("ParseScheduleXLS: %v", err)
	}
	if result.Term != "2026-2027-1" {
		t.Fatalf("term = %q", result.Term)
	}
	if len(result.Lessons) != 8 {
		t.Fatalf("lessons = %d, want 8: %+v", len(result.Lessons), result.Lessons)
	}
	if len(result.Practices) != 2 {
		t.Fatalf("practices = %d, want 2", len(result.Practices))
	}

	first := result.Lessons[0]
	if first.CourseName != "航天火工品技术" {
		t.Fatalf("first course = %q", first.CourseName)
	}
	if first.Teacher != "吴立志(副研究员)" {
		t.Fatalf("first teacher = %q", first.Teacher)
	}
	if first.Classroom != "Ⅳ-C102" {
		t.Fatalf("first classroom = %q", first.Classroom)
	}
	if first.DayIndex != 0 || first.BigSectionIndex != 0 {
		t.Fatalf("first position = day %d big %d", first.DayIndex, first.BigSectionIndex)
	}
	wantWeeks := []int{5, 6, 8, 9, 10, 11, 12}
	if len(first.Weeks) != len(wantWeeks) {
		t.Fatalf("first weeks = %v", first.Weeks)
	}
	for i := range wantWeeks {
		if first.Weeks[i] != wantWeeks[i] {
			t.Fatalf("first weeks = %v, want %v", first.Weeks, wantWeeks)
		}
	}

	// 单周调课：周四第四大节，只有第 11 周。
	var single *XlsLesson
	for i := range result.Lessons {
		l := result.Lessons[i]
		if l.DayIndex == 2 && l.BigSectionIndex == 3 && len(l.Weeks) == 1 && l.Weeks[0] == 11 {
			single = &l
			break
		}
	}
	if single == nil {
		t.Fatal("single-week lesson not found")
	}
	if single.Classroom != "Ⅳ-C206" {
		t.Fatalf("single-week classroom = %q", single.Classroom)
	}

	practice := result.Practices[0]
	if practice.Name != "高分子成型综合实验" || practice.Hours != 50 || practice.Teacher != "应宗荣" {
		t.Fatalf("practice = %+v", practice)
	}
	if len(practice.Weeks) != 2 || practice.Weeks[0] != 3 || practice.Weeks[1] != 4 {
		t.Fatalf("practice weeks = %v", practice.Weeks)
	}
	if practice.StudentID == "" {
		t.Fatal("practice student id empty")
	}
}

func TestParseScheduleXLSWeekViewIsSubset(t *testing.T) {
	all, err := ParseScheduleXLS(readFixture(t, "schedule_2026-2027-1_all.xls"))
	if err != nil {
		t.Fatal(err)
	}
	week11, err := ParseScheduleXLS(readFixture(t, "schedule_2026-2027-1_zc11.xls"))
	if err != nil {
		t.Fatal(err)
	}
	if len(week11.Lessons) >= len(all.Lessons) {
		t.Fatalf("zc=11 lessons (%d) should be fewer than all (%d)", len(week11.Lessons), len(all.Lessons))
	}
	// zc=11 的每个课块都应出现在全量结果里（按内容比对）。
	seen := map[string]bool{}
	for _, l := range all.Lessons {
		seen[l.CourseName+"|"+l.WeekRaw+"|"+l.Classroom] = true
	}
	for _, l := range week11.Lessons {
		key := l.CourseName + "|" + l.WeekRaw + "|" + l.Classroom
		if !seen[key] {
			t.Fatalf("zc=11 lesson %q not found in all", key)
		}
	}
}

func TestParseScheduleXLSRejectsNonXLS(t *testing.T) {
	if _, err := ParseScheduleXLS([]byte("<html>登录页</html>")); err == nil {
		t.Fatal("expected error for non-xls input")
	}
}

func TestInspectXLSCells(t *testing.T) {
	rows, err := InspectXLSCells(readFixture(t, "schedule_2026-2027-1_all.xls"))
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) < 10 {
		t.Fatalf("cells = %d", len(rows))
	}
}
