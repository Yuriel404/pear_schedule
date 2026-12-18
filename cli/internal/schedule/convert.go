// Package schedule 把各解析来源装配成统一课表模型。
package schedule

import (
	"fmt"
	"hash/fnv"
	"sort"

	"njust-cli/internal/model"
	"njust-cli/internal/parse"
	"njust-cli/internal/week"
)

// 课程配色（ARGB），与 App 的柔和配色风格一致；按课程名稳定取色。
var palette = []uint32{
	0xFF8FD3C7, 0xFFF6C177, 0xFF8DB6F7, 0xFFA9D18E,
	0xFFB39DDB, 0xFFF4A7A7, 0xFF9CC5E7, 0xFFE8B4D8,
	0xFFFFD166, 0xFF90C9A9, 0xFFC9B8F0, 0xFFF3A683,
	0xFF7EC8E3, 0xFFD6C6A8, 0xFFB0D8A0, 0xFFE0A3C0,
}

// ColorFor 按课程名稳定分配颜色。
func ColorFor(title string) uint32 {
	h := fnv.New32a()
	_, _ = h.Write([]byte(title))
	return palette[h.Sum32()%uint32(len(palette))]
}

// AssignColors 给没有颜色的课程补色。
func AssignColors(s *model.Schedule) {
	for i := range s.Courses {
		if s.Courses[i].Color == 0 {
			s.Courses[i].Color = ColorFor(s.Courses[i].Title)
		}
	}
}

// FromXLS 把打印导出解析结果转成课表（节次先按大节近似，标记待确认）。
func FromXLS(data *parse.XlsScheduleData) *model.Schedule {
	s := model.NewSchedule()
	s.Term = data.Term
	s.SectionTimes = week.SectionTimes()
	s.Meta = map[string]string{"parsedFrom": "xls-print"}
	for _, l := range data.Lessons {
		start, count := week.BigSectionRange(l.BigSectionIndex + 1)
		if count == 0 {
			continue
		}
		course := model.Course{
			Source:                  model.SourceRemote,
			Title:                   l.CourseName,
			Teacher:                 l.Teacher,
			Location:                l.Classroom,
			DayIndex:                l.DayIndex,
			StartSection:            start,
			SectionCount:            count,
			Weeks:                   l.Weeks,
			WeeksUnconfirmed:        len(l.Weeks) == 0,
			SectionRangeUnconfirmed: true,
			Color:                   ColorFor(l.CourseName),
		}
		if course.WeeksUnconfirmed {
			s.Warnings = append(s.Warnings, fmt.Sprintf("课程「%s」周次无法确认（原文 %q）", l.CourseName, l.WeekRaw))
		}
		s.Courses = append(s.Courses, course)
	}
	for _, p := range data.Practices {
		s.Meta["practice:"+p.Name] = week.FormatWeeks(p.Weeks)
	}
	s.Courses = mergeDuplicateBlocks(s.Courses)
	sortCourses(s.Courses)
	return s
}

// FromHTML 解析教务课表页（网格 + 列表）并融合。
func FromHTML(page []byte) (*model.Schedule, []string, error) {
	grid, list, err := parse.ParseScheduleHTML(page)
	if err != nil {
		return nil, nil, err
	}
	courses, warnings := parse.MergeHTMLSchedule(grid, list)
	s := model.NewSchedule()
	s.SectionTimes = week.SectionTimes()
	s.Courses = mergeDuplicateBlocks(courses)
	s.Warnings = append(s.Warnings, warnings...)
	s.Meta = map[string]string{"parsedFrom": "html"}
	AssignColors(s)
	return s, warnings, nil
}

// MergeXLSHTML 按 App 的规则融合打印导出与课表页：xls 为主，列表给精确节次。
func MergeXLSHTML(xls *parse.XlsScheduleData, page []byte) (*model.Schedule, []string, error) {
	s := FromXLS(xls)
	var warnings []string
	grid, list, err := parse.ParseScheduleHTML(page)
	if err != nil {
		warnings = append(warnings, fmt.Sprintf("课表页解析失败，仅使用打印导出：%v", err))
		s.Warnings = append(s.Warnings, warnings...)
		return s, warnings, nil
	}
	s.Meta["parsedFrom"] = "xls+html"

	listByTitle := map[string][]parse.ListCourse{}
	for _, lc := range list {
		key := parse.NormalizeCourseName(lc.Title)
		listByTitle[key] = append(listByTitle[key], lc)
	}
	usedSlot := map[string]bool{}
	for i := range s.Courses {
		c := &s.Courses[i]
		key := parse.NormalizeCourseName(c.Title)
		best := -1
		bestOverlap := 0
		var bestCourse *parse.ListCourse
		for li := range listByTitle[key] {
			lc := &listByTitle[key][li]
			for si, slot := range lc.Slots {
				if slot.DayIndex != c.DayIndex {
					continue
				}
				se, ce := slot.StartSection+slot.SectionCount-1, c.EndSection()
				overlap := min(se, ce) - max(slot.StartSection, c.StartSection) + 1
				if overlap <= 0 {
					continue
				}
				slotKey := fmt.Sprintf("%s|%d|%d|%d", key, slot.DayIndex, slot.StartSection, si)
				if usedSlot[slotKey] {
					continue
				}
				if overlap > bestOverlap {
					best, bestOverlap, bestCourse = si, overlap, lc
				}
			}
		}
		if best >= 0 && bestCourse != nil {
			slot := bestCourse.Slots[best]
			c.StartSection = slot.StartSection
			c.SectionCount = slot.SectionCount
			c.SectionRangeUnconfirmed = false
			if c.Teacher == "" {
				c.Teacher = bestCourse.Teacher
			}
			if c.Location == "" {
				c.Location = bestCourse.Location
			}
			if c.CourseCode == "" {
				c.CourseCode = bestCourse.CourseCode
			}
			if c.Credit == "" {
				c.Credit = bestCourse.Credit
			}
			if bestCourse.ClassType != "" {
				c.GroupName = bestCourse.ClassType
			}
			usedSlot[fmt.Sprintf("%s|%d|%d|%d", key, slot.DayIndex, slot.StartSection, best)] = true
		}
	}

	// 列表里有、xls 里没有的时段（典型：中午第 14 节）：用网格补周次后补进来。
	for _, lc := range list {
		key := parse.NormalizeCourseName(lc.Title)
		for si, slot := range lc.Slots {
			slotKey := fmt.Sprintf("%s|%d|%d|%d", key, slot.DayIndex, slot.StartSection, si)
			if usedSlot[slotKey] {
				continue
			}
			weeks := weeksFromGrid(grid, lc.Title, slot.DayIndex, slot.StartSection)
			course := model.Course{
				Source:           model.SourceRemote,
				Title:            lc.Title,
				Teacher:          lc.Teacher,
				Location:         lc.Location,
				CourseCode:       lc.CourseCode,
				Credit:           lc.Credit,
				DayIndex:         slot.DayIndex,
				StartSection:     slot.StartSection,
				SectionCount:     slot.SectionCount,
				Weeks:            weeks,
				WeeksUnconfirmed: len(weeks) == 0,
				Color:            ColorFor(lc.Title),
			}
			if len(weeks) == 0 {
				warnings = append(warnings, fmt.Sprintf("课程「%s」%s 的周次无法从网格确认", lc.Title, slot.Raw))
			}
			s.Courses = append(s.Courses, course)
		}
	}
	s.Warnings = append(s.Warnings, warnings...)
	s.Courses = mergeDuplicateBlocks(s.Courses)
	sortCourses(s.Courses)
	AssignColors(s)
	return s, warnings, nil
}

// weeksFromGrid 在网格里找同名、同天、与给定小节有交集的课块周次。
func weeksFromGrid(grid []parse.GridLesson, title string, dayIndex, startSection int) []int {
	key := parse.NormalizeCourseName(title)
	var weeks []int
	for _, g := range grid {
		if parse.NormalizeCourseName(g.Title) != key || g.DayIndex != dayIndex {
			continue
		}
		gs, gc := week.BigSectionRange(g.BigSection + 1)
		if gc == 0 {
			continue
		}
		ge := gs + gc - 1
		if startSection < gs || startSection > ge {
			continue
		}
		weeks = append(weeks, g.Weeks...)
	}
	return parse.SortWeeks(weeks)
}

func sortCourses(courses []model.Course) {
	sort.SliceStable(courses, func(i, j int) bool {
		if courses[i].DayIndex != courses[j].DayIndex {
			return courses[i].DayIndex < courses[j].DayIndex
		}
		if courses[i].StartSection != courses[j].StartSection {
			return courses[i].StartSection < courses[j].StartSection
		}
		return courses[i].Title < courses[j].Title
	})
}

// mergeDuplicateBlocks 合并同一门课、同一天、同一节次、同一教室/教师的多个周次块。
func mergeDuplicateBlocks(courses []model.Course) []model.Course {
	type blockKey struct {
		Title, Teacher, Location string
		Day, Start, Count        int
	}
	index := map[blockKey]int{}
	var out []model.Course
	for _, c := range courses {
		key := blockKey{c.Title, c.Teacher, c.Location, c.DayIndex, c.StartSection, c.SectionCount}
		if pos, ok := index[key]; ok {
			merged := append(append([]int{}, out[pos].Weeks...), c.Weeks...)
			out[pos].Weeks = parse.SortWeeks(merged)
			out[pos].WeeksUnconfirmed = out[pos].WeeksUnconfirmed || c.WeeksUnconfirmed
			if out[pos].CourseCode == "" {
				out[pos].CourseCode = c.CourseCode
			}
			if out[pos].Credit == "" {
				out[pos].Credit = c.Credit
			}
			continue
		}
		index[key] = len(out)
		out = append(out, c)
	}
	return out
}

func min(a, b int) int {
	if a < b {
		return a
	}
	return b
}

func max(a, b int) int {
	if a > b {
		return a
	}
	return b
}
