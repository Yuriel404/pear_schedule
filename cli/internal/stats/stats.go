// Package stats 提供成绩合并与 GPA/均分统计（与 App 口径一致）。
package stats

import (
	"math"
	"sort"
	"strings"

	"njust-cli/internal/model"
)

// Summary 是成绩统计结果。
type Summary struct {
	CourseCount  int      `json:"courseCount"`
	TotalCredits float64  `json:"totalCredits"`
	AverageScore *float64 `json:"averageScore,omitempty"`
	GPA          *float64 `json:"gpa,omitempty"`
}

// GPAFromScore 按学校换算表把百分制成绩转成绩点。
func GPAFromScore(score float64) float64 {
	switch {
	case score < 60:
		return 0
	case score < 64:
		return 1.0
	case score < 68:
		return 1.5
	case score < 72:
		return 2.0
	case score < 75:
		return 2.3
	case score < 78:
		return 2.7
	case score < 82:
		return 3.0
	case score < 85:
		return 3.3
	case score < 90:
		return 3.7
	default:
		return 4.0
	}
}

// CourseKey 返回统计口径的课程身份：优先课程号，否则学期+课名。
func CourseKey(s model.Score) string {
	code := strings.TrimSpace(s.CourseCode)
	if code != "" {
		return "code:" + code
	}
	return "semester:" + strings.TrimSpace(s.Term) + "|name:" + strings.TrimSpace(s.Course)
}

func groupKey(s model.Score) string {
	code := strings.TrimSpace(s.CourseCode)
	if code != "" {
		return strings.TrimSpace(s.Term) + "|" + code
	}
	return strings.TrimSpace(s.Term) + "|name:" + strings.TrimSpace(s.Course)
}

// MergeScores 做「学期内合并 + 跨学期去重 + 重修标记」，输出用于展示与统计的记录。
func MergeScores(in []model.Score) []model.Score {
	// 1) 同一学期同一门课合并：保留最高分，记录条数。
	groups := map[string][]model.Score{}
	var order []string
	for _, s := range in {
		key := groupKey(s)
		if _, ok := groups[key]; !ok {
			order = append(order, key)
		}
		groups[key] = append(groups[key], s)
	}
	var records []model.Score
	for _, key := range order {
		group := groups[key]
		best := group[0]
		for _, s := range group[1:] {
			if betterScore(s, best) {
				best = s
			}
		}
		best.RecordCount = len(group)
		records = append(records, best)
	}
	// 2) 重修标记：通过且更早学期同一门课有不及格记录。
	for i := range records {
		if records[i].Passed != nil && *records[i].Passed {
			for j := range records {
				if i == j || CourseKey(records[i]) != CourseKey(records[j]) {
					continue
				}
				if records[j].Passed != nil && !*records[j].Passed &&
					CompareSemester(records[j].Term, records[i].Term) > 0 { // j 更早
					records[i].Retake = true
					break
				}
			}
		}
	}
	sort.SliceStable(records, func(i, j int) bool {
		if c := CompareSemester(records[i].Term, records[j].Term); c != 0 {
			return c < 0
		}
		return records[i].Course < records[j].Course
	})
	return records
}

func betterScore(a, b model.Score) bool {
	if a.Score != nil && b.Score != nil {
		return *a.Score > *b.Score
	}
	if a.Score != nil {
		return true
	}
	if b.Score != nil {
		return false
	}
	return false
}

// Summarize 计算均分与 GPA（只统计能折算成分数的课程，学分<=0 时按 1 计权）。
func Summarize(records []model.Score) Summary {
	var out Summary
	seen := map[string]bool{}
	var totalWeight, weightedScore, weightedGPA float64
	for _, s := range records {
		key := CourseKey(s)
		if seen[key] {
			continue
		}
		seen[key] = true
		out.CourseCount++
		if s.Score == nil {
			continue
		}
		weight := s.Credit
		if weight <= 0 {
			weight = 1
		}
		if s.Credit > 0 {
			out.TotalCredits += s.Credit
		}
		totalWeight += weight
		weightedScore += *s.Score * weight
		weightedGPA += GPAFromScore(*s.Score) * weight
	}
	if totalWeight > 0 {
		avg := weightedScore / totalWeight
		gpa := weightedGPA / totalWeight
		out.AverageScore = &avg
		out.GPA = &gpa
	}
	out.TotalCredits = math.Round(out.TotalCredits*100) / 100
	return out
}

// CompareSemester 比较两个学期名：负数表示 a 更晚（与 App 的降序语义一致）。
func CompareSemester(a, b string) int {
	na, oka := semesterIndex(a)
	nb, okb := semesterIndex(b)
	if oka && okb {
		if na != nb {
			return nb - na
		}
		return strings.Compare(b, a)
	}
	pa := semesterParts(a)
	pb := semesterParts(b)
	for i := 0; i < 3; i++ {
		if pa[i] != pb[i] {
			return pb[i] - pa[i]
		}
	}
	return strings.Compare(b, a)
}

func semesterIndex(name string) (int, bool) {
	s := strings.TrimSpace(name)
	s = strings.TrimPrefix(s, "第")
	s = strings.TrimSuffix(s, "学期")
	s = strings.TrimSpace(s)
	if s == "" {
		return 0, false
	}
	n := 0
	for _, r := range s {
		if r < '0' || r > '9' {
			return 0, false
		}
		n = n*10 + int(r-'0')
	}
	return n, true
}

func semesterParts(name string) [3]int {
	var out [3]int
	parts := strings.Split(strings.TrimSpace(name), "-")
	for i := 0; i < 3 && i < len(parts); i++ {
		n := 0
		for _, r := range parts[i] {
			if r < '0' || r > '9' {
				break
			}
			n = n*10 + int(r-'0')
		}
		out[i] = n
	}
	return out
}
