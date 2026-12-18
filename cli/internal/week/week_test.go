package week

import (
	"testing"
	"time"
)

func TestExpandWeekExpression(t *testing.T) {
	cases := []struct {
		raw  string
		want []int
	}{
		{"11[单周]", []int{11}},
		{"5-6,8-12[周]", []int{5, 6, 8, 9, 10, 11, 12}},
		{"1-15[单周]", []int{1, 3, 5, 7, 9, 11, 13, 15}},
		{"3-4周(50学时)", []int{3, 4}},
		{"1周(50学时)", []int{1}},
		{"全周", nil},
		{"", nil},
		{"10[双周]", []int{10}},
	}
	for _, c := range cases {
		got := ExpandWeekExpression(c.raw)
		if len(got) != len(c.want) {
			t.Fatalf("ExpandWeekExpression(%q) = %v, want %v", c.raw, got, c.want)
		}
		for i := range got {
			if got[i] != c.want[i] {
				t.Fatalf("ExpandWeekExpression(%q) = %v, want %v", c.raw, got, c.want)
			}
		}
	}
}

func TestParseSectionRange(t *testing.T) {
	cases := []struct {
		raw   string
		start int
		count int
		ok    bool
	}{
		{"1-3", 1, 3, true},
		{"02-03", 2, 2, true},
		{"14-14", 14, 1, true},
		{"5", 5, 1, true},
		{"0-3", 0, 0, false},
		{"4-2", 0, 0, false},
		{"", 0, 0, false},
	}
	for _, c := range cases {
		start, count, ok := ParseSectionRange(c.raw)
		if start != c.start || count != c.count || ok != c.ok {
			t.Fatalf("ParseSectionRange(%q) = (%d,%d,%v), want (%d,%d,%v)", c.raw, start, count, ok, c.start, c.count, c.ok)
		}
	}
}

func TestWeekMath(t *testing.T) {
	start, err := ParseDate("2026-08-24")
	if err != nil {
		t.Fatal(err)
	}
	if got := WeekForDate(start, mustDate(t, "2026-08-24")); got != 1 {
		t.Fatalf("week of term start = %d, want 1", got)
	}
	if got := WeekForDate(start, mustDate(t, "2026-11-18")); got != 13 {
		t.Fatalf("week of 2026-11-18 = %d, want 13", got)
	}
	if got := DateForWeekDay(start, 13, 2); FormatDate(got) != "2026-11-18" {
		t.Fatalf("date for week 13 day 2 = %s", FormatDate(got))
	}
	if got := WeekForDate(start, mustDate(t, "2026-08-20")); got != 0 {
		t.Fatalf("week before term = %d, want 0", got)
	}
}

func TestFormatWeeks(t *testing.T) {
	if got := FormatWeeks([]int{3, 4, 5, 7, 9, 10}); got != "3-5,7,9-10" {
		t.Fatalf("FormatWeeks = %q", got)
	}
	if got := FormatWeeks(nil); got != "" {
		t.Fatalf("FormatWeeks(nil) = %q", got)
	}
}

func TestParseWeekList(t *testing.T) {
	weeks, err := ParseWeekList("1,3-5，7", 1, 25)
	if err != nil {
		t.Fatal(err)
	}
	want := []int{1, 3, 4, 5, 7}
	if len(weeks) != len(want) {
		t.Fatalf("weeks = %v", weeks)
	}
	for i := range weeks {
		if weeks[i] != want[i] {
			t.Fatalf("weeks = %v", weeks)
		}
	}
	if _, err := ParseWeekList("0-3", 1, 25); err == nil {
		t.Fatal("expected error for out-of-range weeks")
	}
}

func TestSemesterDates(t *testing.T) {
	data := []byte(`{"schema":"njust-schedule/semester-dates/v1","semesters":[{"term":"2026-2027-1","name":"2026-2027 学年第 1 学期","startDate":"2026-08-24"}]}`)
	catalog, err := ParseSemesterDates(data)
	if err != nil {
		t.Fatal(err)
	}
	for _, term := range []string{"2026-2027-1", "2026-2027学年第1学期"} {
		start, ok := FindSemesterStart(catalog, term)
		if !ok || FormatDate(start) != "2026-08-24" {
			t.Fatalf("FindSemesterStart(%q) = %v %v", term, start, ok)
		}
	}
	if _, ok := FindSemesterStart(catalog, "2025-2026-2"); ok {
		t.Fatal("unexpected match")
	}
}

func TestSectionClock(t *testing.T) {
	if s, _ := SectionStart(1); s != "08:00" {
		t.Fatalf("section 1 start = %q", s)
	}
	if s, _ := SectionEnd(13); s != "21:25" {
		t.Fatalf("section 13 end = %q", s)
	}
	if s, ok := SectionStart(14); !ok || s != "" {
		t.Fatalf("section 14 start = %q %v", s, ok)
	}
	if start, count := BigSectionRange(1); start != 1 || count != 3 {
		t.Fatalf("big section 1 = %d,%d", start, count)
	}
	if start, count := BigSectionRange(6); start != 14 || count != 1 {
		t.Fatalf("big section 6 = %d,%d", start, count)
	}
}

func mustDate(t *testing.T, raw string) time.Time {
	t.Helper()
	d, err := ParseDate(raw)
	if err != nil {
		t.Fatal(err)
	}
	return d
}
