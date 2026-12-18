package stats

import (
	"math"
	"testing"

	"njust-cli/internal/model"
)

func ptr(v float64) *float64 { return &v }
func boolPtr(v bool) *bool   { return &v }

func TestMergeAndSummarize(t *testing.T) {
	in := []model.Score{
		{Term: "2026-2027-1", CourseCode: "C1", Course: "高数", ScoreText: "85", Score: ptr(85), Credit: 3, Passed: boolPtr(true)},
		{Term: "2026-2027-1", CourseCode: "C1", Course: "高数", ScoreText: "90", Score: ptr(90), Credit: 3, Passed: boolPtr(true)},
		{Term: "2025-2026-2", CourseCode: "C2", Course: "英语", ScoreText: "55", Score: ptr(55), Credit: 2, Passed: boolPtr(false)},
		{Term: "2026-2027-1", CourseCode: "C2", Course: "英语", ScoreText: "70", Score: ptr(70), Credit: 2, Passed: boolPtr(true)},
	}
	merged := MergeScores(in)
	if len(merged) != 3 {
		t.Fatalf("merged = %d, want 3（同学期合并、跨学期保留）: %+v", len(merged), merged)
	}
	var c1, c2 *model.Score
	for i := range merged {
		switch {
		case merged[i].CourseCode == "C1":
			c1 = &merged[i]
		case merged[i].CourseCode == "C2" && merged[i].Term == "2026-2027-1":
			c2 = &merged[i]
		}
	}
	if c1 == nil || c1.Score == nil || *c1.Score != 90 || c1.RecordCount != 2 {
		t.Fatalf("c1 = %+v", c1)
	}
	if c2 == nil || !c2.Retake {
		t.Fatalf("c2 should be marked retake: %+v", c2)
	}
	sum := Summarize(merged)
	if sum.CourseCount != 2 || math.Abs(sum.TotalCredits-5) > 1e-9 {
		t.Fatalf("summary = %+v", sum)
	}
	if sum.AverageScore == nil || math.Abs(*sum.AverageScore-82) > 1e-9 {
		t.Fatalf("average = %v, want 82", sum.AverageScore)
	}
	if sum.GPA == nil || math.Abs(*sum.GPA-3.2) > 1e-9 {
		t.Fatalf("gpa = %v, want 3.2", sum.GPA)
	}
}

func TestGPAFromScore(t *testing.T) {
	cases := map[float64]float64{59: 0, 60: 1, 63.9: 1, 64: 1.5, 71: 2, 74: 2.3, 77: 2.7, 81: 3, 84: 3.3, 89: 3.7, 90: 4, 100: 4}
	for score, want := range cases {
		if got := GPAFromScore(score); got != want {
			t.Fatalf("GPAFromScore(%v) = %v, want %v", score, got, want)
		}
	}
}

func TestCompareSemester(t *testing.T) {
	if c := CompareSemester("2026-2027-1", "2025-2026-2"); c >= 0 {
		t.Fatalf("2026-2027-1 should be later than 2025-2026-2, compare = %d", c)
	}
	if c := CompareSemester("第 2 学期", "第 1 学期"); c >= 0 {
		t.Fatalf("第 2 学期 should be later, compare = %d", c)
	}
}

func TestParseScoreNumberText(t *testing.T) {
	cases := map[string]float64{"优": 90, "良+": 83, "中-": 66, "及格": 60, "85.5": 85.5, "78,5": 78.5}
	for raw, want := range cases {
		got, ok := parseScoreNumberForTest(raw)
		if !ok || math.Abs(got-want) > 1e-9 {
			t.Fatalf("score %q = %v,%v want %v", raw, got, ok, want)
		}
	}
}
