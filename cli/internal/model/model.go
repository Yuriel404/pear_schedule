// Package model 定义 njust-cli 的跨包数据模型。
//
// 这些结构同时是 CLI 的 JSON 契约（njust.schedule/v1 等），
// 与 App 的 Dart 模型保持字段语义一致，但完全独立实现。
package model

// Source 课程来源。
const (
	SourceRemote = "remote"
	SourceCustom = "custom"
	SourceExam   = "exam"
)

// SchemaSchedule 是课表 JSON 的 schema 标识。
const SchemaSchedule = "njust.schedule/v1"

// SectionTime 描述一个节次的起止时刻。
type SectionTime struct {
	Section int    `json:"section"`
	Start   string `json:"start"`
	End     string `json:"end"`
}

// Course 是一个课块。DayIndex 0=周一；StartSection 从 1 起；Weeks 为显式周次。
type Course struct {
	ID       string `json:"id,omitempty"`
	Source   string `json:"source"`
	Title    string `json:"title"`
	Teacher  string `json:"teacher,omitempty"`
	Location string `json:"location,omitempty"`

	CourseCode string `json:"courseCode,omitempty"`
	Credit     string `json:"credit,omitempty"`
	ClassName  string `json:"className,omitempty"`
	GroupName  string `json:"groupName,omitempty"`

	DayIndex     int `json:"dayIndex"`
	StartSection int `json:"startSection"`
	SectionCount int `json:"sectionCount"`

	Weeks                   []int `json:"weeks"`
	WeeksUnconfirmed        bool  `json:"weeksUnconfirmed,omitempty"`
	SectionRangeUnconfirmed bool  `json:"sectionRangeUnconfirmed,omitempty"`

	Color     uint32            `json:"color,omitempty"`
	Note      string            `json:"note,omitempty"`
	WeekNotes map[string]string `json:"weekNotes,omitempty"`

	ExamTimeText     string `json:"examTimeText,omitempty"`
	ClockStartMinute *int   `json:"clockStartMinute,omitempty"`
	ClockEndMinute   *int   `json:"clockEndMinute,omitempty"`
}

// EndSection 返回结束节次（含）。
func (c Course) EndSection() int { return c.StartSection + c.SectionCount - 1 }

// ActiveInWeek 判断课程在第 week 周是否有课；Weeks 为空视为全学期。
func (c Course) ActiveInWeek(week int) bool {
	if len(c.Weeks) == 0 {
		return true
	}
	for _, w := range c.Weeks {
		if w == week {
			return true
		}
	}
	return false
}

// Schedule 是 CLI 的统一课表格式。
type Schedule struct {
	Schema        string            `json:"schema"`
	Term          string            `json:"term,omitempty"`
	School        string            `json:"school,omitempty"`
	SemesterStart string            `json:"semesterStart,omitempty"`
	MaxWeek       int               `json:"maxWeek"`
	SectionTimes  []SectionTime     `json:"sectionTimes,omitempty"`
	Courses       []Course          `json:"courses"`
	Warnings      []string          `json:"warnings,omitempty"`
	Meta          map[string]string `json:"meta,omitempty"`
}

// NewSchedule 返回带默认值的课表。
func NewSchedule() *Schedule {
	return &Schedule{Schema: SchemaSchedule, MaxWeek: 25}
}

// Exam 是考试安排。
type Exam struct {
	Term       string `json:"term,omitempty"`
	Course     string `json:"course"`
	CourseCode string `json:"courseCode,omitempty"`
	TimeText   string `json:"timeText,omitempty"`
	Date       string `json:"date,omitempty"` // YYYY-MM-DD
	StartMin   *int   `json:"startMinute,omitempty"`
	EndMin     *int   `json:"endMinute,omitempty"`
	Location   string `json:"location,omitempty"`
	Seat       string `json:"seat,omitempty"`
	Credit     string `json:"credit,omitempty"`
	Note       string `json:"note,omitempty"`
}

// Score 是一门课的成绩。
type Score struct {
	Term        string   `json:"term,omitempty"`
	Course      string   `json:"course"`
	CourseCode  string   `json:"courseCode,omitempty"`
	ScoreText   string   `json:"scoreText"`
	Score       *float64 `json:"score,omitempty"`
	Credit      float64  `json:"credit,omitempty"`
	CourseType  string   `json:"courseType,omitempty"`
	Passed      *bool    `json:"passed,omitempty"`
	Retake      bool     `json:"retake,omitempty"`
	RecordCount int      `json:"recordCount,omitempty"`
	Note        string   `json:"note,omitempty"`
}

// Term 是一个学期。
type Term struct {
	ID        string `json:"id"`
	Name      string `json:"name,omitempty"`
	StartDate string `json:"startDate,omitempty"` // 第 1 周周一，YYYY-MM-DD
	Current   bool   `json:"current,omitempty"`
}

// SemesterDate 是云端校历的一条。
type SemesterDate struct {
	Term      string `json:"term"`
	Name      string `json:"name,omitempty"`
	StartDate string `json:"startDate"`
}

// SemesterDates 是云端校历文件。
type SemesterDates struct {
	Schema    string         `json:"schema,omitempty"`
	UpdatedAt string         `json:"updatedAt,omitempty"`
	Semesters []SemesterDate `json:"semesters"`
}

// FreeSlot 是共同空闲时段。
type FreeSlot struct {
	DayIndex     int `json:"dayIndex"`
	StartSection int `json:"startSection"`
	SectionCount int `json:"sectionCount"`
	Week         int `json:"week,omitempty"`
	Members      int `json:"members,omitempty"`
}
