// Package schedule 定义课表分享载荷。
//
// 该结构是「本站分享码」的存档格式，也是导入 WakeUp 口令后的统一中间表示。
// 字段命名与客户端 lib/models/course_block_data.dart 保持一致，客户端可直接反序列化。
package schedule

import (
	"errors"
	"fmt"
	"sort"
)

// Version 是当前载荷版本。增加字段不必升版本；改动既有字段含义必须升版本。
const Version = 1

// MaxCourses 限制单次分享的课程条目数，防止超大载荷。
const MaxCourses = 500

// MaxWeeks 限制周次上限。
const MaxWeeks = 60

// SectionTime 是某一节课的起止时刻，形如 "08:00"。
type SectionTime struct {
	Section int    `json:"section"`
	Start   string `json:"start"`
	End     string `json:"end"`
}

// Course 是一门课在一次时间槽上的安排。
//
// 同一门课有多个上课时段时会出现多条记录，这是客户端既有的表示方式。
type Course struct {
	Title            string            `json:"title"`
	Teacher          string            `json:"teacher"`
	Location         string            `json:"location"`
	DayIndex         int               `json:"dayIndex"`     // 0 = 周一
	StartSection     int               `json:"startSection"` // 1 起
	SectionCount     int               `json:"sectionCount"`
	Weeks            []int             `json:"weeks"`
	Color            int64             `json:"color,omitempty"` // ARGB
	Note             string            `json:"note,omitempty"`
	WeekNotes        map[string]string `json:"weekNotes,omitempty"`
	CourseCode       string            `json:"courseCode,omitempty"`
	Credit           string            `json:"credit,omitempty"`
	Source           string            `json:"source,omitempty"` // remote / custom / imported
	WeeksUnconfirmed bool              `json:"weeksUnconfirmed,omitempty"`
}

// Payload 是一次分享的完整内容。
type Payload struct {
	Version       int           `json:"v"`
	App           string        `json:"app"`
	Owner         string        `json:"owner,omitempty"`
	Title         string        `json:"title,omitempty"`
	School        string        `json:"school,omitempty"`
	SemesterStart string        `json:"semesterStart,omitempty"`
	MaxWeek       int           `json:"maxWeek,omitempty"`
	SectionTimes  []SectionTime `json:"sectionTimes,omitempty"`
	Courses       []Course      `json:"courses"`
	CreatedAt     int64         `json:"createdAt,omitempty"`
	Source        string        `json:"source,omitempty"` // wakeup / pear
	Warnings      []string      `json:"warnings,omitempty"`
}

// Normalize 补齐默认值、排序周次并去重，保证同一份课表序列化结果稳定。
func (p *Payload) Normalize() {
	if p.Version == 0 {
		p.Version = Version
	}
	if p.App == "" {
		p.App = "pear_schedule"
	}
	for i := range p.Courses {
		course := &p.Courses[i]
		course.Weeks = uniqueSorted(course.Weeks)
		if course.SectionCount <= 0 {
			course.SectionCount = 1
		}
		if course.Source == "" {
			course.Source = "remote"
		}
	}
	sort.SliceStable(p.Courses, func(i, j int) bool {
		left, right := p.Courses[i], p.Courses[j]
		if left.DayIndex != right.DayIndex {
			return left.DayIndex < right.DayIndex
		}
		if left.StartSection != right.StartSection {
			return left.StartSection < right.StartSection
		}
		if left.Title != right.Title {
			return left.Title < right.Title
		}
		return left.Location < right.Location
	})
}

func uniqueSorted(values []int) []int {
	if len(values) == 0 {
		return values
	}
	seen := make(map[int]struct{}, len(values))
	out := make([]int, 0, len(values))
	for _, value := range values {
		if _, ok := seen[value]; ok {
			continue
		}
		seen[value] = struct{}{}
		out = append(out, value)
	}
	sort.Ints(out)
	return out
}

// Validate 检查载荷是否可接受。错误信息面向运营，不面向终端用户。
func (p *Payload) Validate() error {
	if len(p.Courses) == 0 {
		return errors.New("课表为空")
	}
	if len(p.Courses) > MaxCourses {
		return fmt.Errorf("课程条目过多：%d，上限 %d", len(p.Courses), MaxCourses)
	}
	for index, course := range p.Courses {
		where := fmt.Sprintf("第 %d 条", index+1)
		if course.Title == "" {
			return fmt.Errorf("%s：课程名为空", where)
		}
		if course.DayIndex < 0 || course.DayIndex > 6 {
			return fmt.Errorf("%s：星期超出范围（%d）", where, course.DayIndex)
		}
		if course.StartSection < 1 {
			return fmt.Errorf("%s：开始节次必须从 1 起", where)
		}
		if course.SectionCount < 1 || course.SectionCount > 20 {
			return fmt.Errorf("%s：节数超出范围（%d）", where, course.SectionCount)
		}
		if len(course.Weeks) == 0 {
			return fmt.Errorf("%s：周次为空", where)
		}
		for _, week := range course.Weeks {
			if week < 1 || week > MaxWeeks {
				return fmt.Errorf("%s：周次超出范围（%d）", where, week)
			}
		}
	}
	return nil
}

// WeekCount 返回出现过的最大周次。
func (p *Payload) WeekCount() int {
	max := 0
	for _, course := range p.Courses {
		for _, week := range course.Weeks {
			if week > max {
				max = week
			}
		}
	}
	return max
}
