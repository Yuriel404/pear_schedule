package ics

import (
	"strings"
	"testing"
	"time"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

func testSchedule() *model.Schedule {
	s := model.NewSchedule()
	s.Term = "2026-2027-1"
	s.Courses = []model.Course{
		{
			Source:       model.SourceRemote,
			Title:        "航天火工品技术",
			Teacher:      "吴立志",
			Location:     "Ⅳ-C102",
			DayIndex:     0,
			StartSection: 1,
			SectionCount: 2,
			Weeks:        []int{1, 2},
		},
		{
			Source:       model.SourceRemote,
			Title:        "网课, 测试",
			DayIndex:     2,
			StartSection: 14,
			SectionCount: 1,
			Weeks:        []int{1},
		},
	}
	return s
}

func TestBuildICS(t *testing.T) {
	termStart, _ := week.ParseDate("2026-08-24")
	res, err := Build(testSchedule(), termStart, Options{
		Now: time.Date(2026, 8, 1, 12, 0, 0, 0, week.Shanghai),
	})
	if err != nil {
		t.Fatal(err)
	}
	if res.Events != 3 {
		t.Fatalf("events = %d, want 3", res.Events)
	}
	if !strings.Contains(res.Text, "BEGIN:VCALENDAR\r\n") || !strings.HasSuffix(res.Text, "END:VCALENDAR\r\n") {
		t.Fatal("missing calendar envelope")
	}
	if !strings.Contains(res.Text, "DTSTART;TZID=Asia/Shanghai:20260824T080000") {
		t.Fatal("missing timed DTSTART for week 1")
	}
	if !strings.Contains(res.Text, "DTEND;TZID=Asia/Shanghai:20260824T093500") {
		t.Fatal("missing timed DTEND (section 2 ends 09:35)")
	}
	if !strings.Contains(res.Text, "DTSTART;VALUE=DATE:20260826") {
		t.Fatal("net course should be all-day event on week 1 Wednesday")
	}
	if !strings.Contains(res.Text, "SUMMARY:网课\\, 测试") {
		t.Fatalf("comma not escaped: %q", firstLine(res.Text, "SUMMARY:"))
	}
	if !strings.Contains(res.Text, "UID:") || !strings.Contains(res.Text, "-w1@njust-schedule") {
		t.Fatal("missing UID in App format")
	}
	if !strings.Contains(res.Text, "TRANSP:OPAQUE") {
		t.Fatal("missing TRANSP:OPAQUE")
	}
	if got := strings.Count(res.Text, "BEGIN:VALARM"); got != 2 {
		t.Fatalf("VALARM count = %d, want 2 (timed events only)", got)
	}
	// RFC 5545：每行不超过 75 字节（折行续行以空格开头）。
	for _, line := range strings.Split(res.Text, "\r\n") {
		if len([]byte(line)) > 75 {
			t.Fatalf("line too long (%d bytes): %q", len([]byte(line)), line)
		}
	}
}

func TestBuildICSRequiresStartDate(t *testing.T) {
	if _, err := Build(testSchedule(), time.Time{}, Options{}); err == nil {
		t.Fatal("expected error without semester start date")
	}
}

func TestDescriptionInline(t *testing.T) {
	termStart, _ := week.ParseDate("2026-08-24")
	res, err := Build(testSchedule(), termStart, Options{DescriptionStyle: "inline"})
	if err != nil {
		t.Fatal(err)
	}
	desc := firstLine(unfold(res.Text), "DESCRIPTION:")
	if strings.Contains(desc, "\\n") {
		t.Fatalf("inline description should not contain newline escape: %q", desc)
	}
	if !strings.Contains(desc, "教师：吴立志") || !strings.Contains(desc, "地点：Ⅳ-C102") {
		t.Fatalf("inline description missing fields: %q", desc)
	}
	if strings.Contains(desc, "；") {
		t.Fatalf("inline description should join with two spaces, got %q", desc)
	}
}

// unfold 把 RFC 5545 折行还原成单行，便于断言。
func unfold(text string) string {
	return strings.ReplaceAll(strings.ReplaceAll(text, "\r\n ", ""), "\r\n\t", "")
}

func TestNoReminder(t *testing.T) {
	termStart, _ := week.ParseDate("2026-08-24")
	res, err := Build(testSchedule(), termStart, Options{RemindMinutes: -1})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(res.Text, "BEGIN:VALARM") {
		t.Fatal("VALARM should be disabled")
	}
}

func firstLine(text, prefix string) string {
	for _, line := range strings.Split(text, "\r\n") {
		if strings.HasPrefix(line, prefix) {
			return line
		}
	}
	return ""
}
