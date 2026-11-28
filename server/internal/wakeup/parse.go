package wakeup

// WakeUp 分享口令解出的课表文本解析。
//
// shareData 是 5 段用换行分隔的 JSON：
//
//	第 1 段 课表元信息  {courseLen,id,name,sameBreakLen,sameLen,theBreakLen}
//	第 2 段 节次时间表  [{node,startTime,endTime,timeTable}]
//	第 3 段 课表设置    {tableName,school,startDate,maxWeek,nodes,...}
//	第 4 段 课程列表    [{id,courseName,color,credit,note,tableId}]
//	第 5 段 课程块      [{id,day,startNode,step,startWeek,endWeek,type,weekNotes,...}]
//
// 第 5 段的 id 是第 4 段课程的下标（实测 6.1.70 导出的数据如此），不是课程块自身的编号。

import (
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strconv"
	"strings"

	"njshare/internal/schedule"
)

// TableMeta 对应第 1 段。
type TableMeta struct {
	CourseLen    int    `json:"courseLen"`
	ID           int    `json:"id"`
	Name         string `json:"name"`
	SameBreakLen bool   `json:"sameBreakLen"`
	SameLen      bool   `json:"sameLen"`
	TheBreakLen  int    `json:"theBreakLen"`
}

// Node 对应第 2 段的一节课时间。
type Node struct {
	Node      int    `json:"node"`
	StartTime string `json:"startTime"`
	EndTime   string `json:"endTime"`
	TimeTable int    `json:"timeTable"`
}

// TableConfig 对应第 3 段。
type TableConfig struct {
	TableName     string `json:"tableName"`
	School        string `json:"school"`
	StartDate     string `json:"startDate"`
	TermStartDate string `json:"termStartDate"`
	MaxWeek       int    `json:"maxWeek"`
	Nodes         int    `json:"nodes"`
	TimeTable     int    `json:"timeTable"`
}

// CourseItem 对应第 4 段。
type CourseItem struct {
	ID         int     `json:"id"`
	CourseName string  `json:"courseName"`
	Color      string  `json:"color"`
	Credit     float64 `json:"credit"`
	Note       string  `json:"note"`
	TableID    int     `json:"tableId"`
}

// Block 对应第 5 段。
type Block struct {
	ID         int               `json:"id"`
	Day        int               `json:"day"`
	StartNode  int               `json:"startNode"`
	Step       int               `json:"step"`
	StartWeek  int               `json:"startWeek"`
	EndWeek    int               `json:"endWeek"`
	Type       int               `json:"type"`
	Label      int               `json:"label"`
	Level      int               `json:"level"`
	Room       string            `json:"room"`
	Teacher    string            `json:"teacher"`
	CourseNote string            `json:"courseNote"`
	OwnTime    bool              `json:"ownTime"`
	StartTime  string            `json:"startTime"`
	EndTime    string            `json:"endTime"`
	WeekNotes  map[string]string `json:"weekNotes"`
}

// ShareData 是解析后的完整结果。
type ShareData struct {
	Meta     TableMeta
	Nodes    []Node
	Config   TableConfig
	Courses  []CourseItem
	Blocks   []Block
	RawLines []string
}

// ParseShareData 解析 5 段文本。
func ParseShareData(text string) (*ShareData, error) {
	lines := strings.Split(strings.TrimSpace(text), "\n")
	if len(lines) < 5 {
		return nil, fmt.Errorf("wakeup: shareData 段数不足（%d）", len(lines))
	}
	result := &ShareData{RawLines: lines}
	if err := json.Unmarshal([]byte(strings.TrimSpace(lines[0])), &result.Meta); err != nil {
		return nil, fmt.Errorf("wakeup: 第 1 段解析失败: %w", err)
	}
	if err := json.Unmarshal([]byte(strings.TrimSpace(lines[1])), &result.Nodes); err != nil {
		return nil, fmt.Errorf("wakeup: 第 2 段解析失败: %w", err)
	}
	if err := json.Unmarshal([]byte(strings.TrimSpace(lines[2])), &result.Config); err != nil {
		return nil, fmt.Errorf("wakeup: 第 3 段解析失败: %w", err)
	}
	if err := json.Unmarshal([]byte(strings.TrimSpace(lines[3])), &result.Courses); err != nil {
		return nil, fmt.Errorf("wakeup: 第 4 段解析失败: %w", err)
	}
	if err := json.Unmarshal([]byte(strings.TrimSpace(lines[4])), &result.Blocks); err != nil {
		return nil, fmt.Errorf("wakeup: 第 5 段解析失败: %w", err)
	}
	return result, nil
}

// ToPayload 把 WakeUp 课表转换成本站载荷。
//
// 已知转换损失：
//   - WakeUp 的课表背景、字体、小组件配色、贴纸不进入载荷；
//   - 单双周按 type 判断（0 每周、1 单周、2 双周），未识别的取值按每周处理并记录告警；
//   - 节次起止时刻保留，但客户端会用自己的时间表覆盖。
func (d *ShareData) ToPayload() (*schedule.Payload, error) {
	if len(d.Courses) == 0 || len(d.Blocks) == 0 {
		return nil, errors.New("wakeup: 课表为空")
	}
	payload := &schedule.Payload{
		Version:       schedule.Version,
		App:           "pear_schedule",
		Title:         d.Config.TableName,
		School:        d.Config.School,
		SemesterStart: normalizeDate(firstNonEmpty(d.Config.StartDate, d.Config.TermStartDate)),
		MaxWeek:       d.Config.MaxWeek,
		Source:        "wakeup",
		SectionTimes:  make([]schedule.SectionTime, 0, len(d.Nodes)),
		Courses:       make([]schedule.Course, 0, len(d.Blocks)),
	}
	for _, node := range d.Nodes {
		if node.Node <= 0 || node.StartTime == "" {
			continue
		}
		payload.SectionTimes = append(payload.SectionTimes, schedule.SectionTime{
			Section: node.Node,
			Start:   node.StartTime,
			End:     node.EndTime,
		})
	}
	sort.Slice(payload.SectionTimes, func(i, j int) bool {
		return payload.SectionTimes[i].Section < payload.SectionTimes[j].Section
	})

	warnings := make([]string, 0, 4)
	leaked := make([]schedule.Course, 0, len(d.Blocks))
	for _, block := range d.Blocks {
		if block.ID < 0 || block.ID >= len(d.Courses) {
			warnings = append(warnings, fmt.Sprintf("课程块引用了不存在的课程下标 %d，已跳过", block.ID))
			continue
		}
		item := d.Courses[block.ID]
		if strings.TrimSpace(item.CourseName) == "" {
			warnings = append(warnings, "存在课程名为空的记录，已跳过")
			continue
		}
		if block.Day < 1 || block.Day > 7 {
			warnings = append(warnings, fmt.Sprintf("「%s」星期超出范围（%d），已跳过", item.CourseName, block.Day))
			continue
		}
		if block.StartNode < 1 || block.Step < 1 {
			warnings = append(warnings, fmt.Sprintf("「%s」节次不合法，已跳过", item.CourseName))
			continue
		}
		weeks, warn := weeksOf(block)
		if warn != "" {
			warnings = append(warnings, fmt.Sprintf("「%s」%s", item.CourseName, warn))
		}
		if len(weeks) == 0 {
			warnings = append(warnings, fmt.Sprintf("「%s」无有效周次，已跳过", item.CourseName))
			continue
		}
		note := block.CourseNote
		if strings.TrimSpace(note) == "" {
			note = item.Note
		}
		leaked = append(leaked, schedule.Course{
			Title:        strings.TrimSpace(item.CourseName),
			Teacher:      strings.TrimSpace(block.Teacher),
			Location:     strings.TrimSpace(block.Room),
			DayIndex:     block.Day - 1,
			StartSection: block.StartNode,
			SectionCount: block.Step,
			Weeks:        weeks,
			Color:        parseColor(item.Color),
			Note:         strings.TrimSpace(note),
			WeekNotes:    cleanWeekNotes(block.WeekNotes),
			Credit:       formatCredit(item.Credit),
			Source:       "remote",
		})
	}
	payload.Courses = mergeCourses(leaked)
	if payload.MaxWeek <= 0 {
		payload.MaxWeek = payload.WeekCount()
	}
	// WakeUp 的时间表默认带 60 个槽位，后半段是 00:00-00:00 的占位。
	// 只保留课表真正用到的节次，并丢掉占位时刻。
	usedMax := 0
	for _, course := range payload.Courses {
		if end := course.StartSection + course.SectionCount - 1; end > usedMax {
			usedMax = end
		}
	}
	filtered := payload.SectionTimes[:0]
	for _, section := range payload.SectionTimes {
		if section.Section > usedMax {
			continue
		}
		if section.Start == "00:00" && section.End == "00:00" {
			continue
		}
		filtered = append(filtered, section)
	}
	payload.SectionTimes = filtered
	payload.Warnings = warnings
	payload.Normalize()
	if err := payload.Validate(); err != nil {
		return nil, err
	}
	return payload, nil
}

// weeksOf 把 startWeek/endWeek/type 展开成显式周次列表。
func weeksOf(block Block) ([]int, string) {
	if block.StartWeek < 1 || block.EndWeek < block.StartWeek {
		return nil, "周次范围不合法"
	}
	weeks := make([]int, 0, block.EndWeek-block.StartWeek+1)
	warning := ""
	for week := block.StartWeek; week <= block.EndWeek; week++ {
		switch block.Type {
		case 0:
			weeks = append(weeks, week)
		case 1:
			if week%2 == 1 {
				weeks = append(weeks, week)
			}
		case 2:
			if week%2 == 0 {
				weeks = append(weeks, week)
			}
		default:
			weeks = append(weeks, week)
			warning = fmt.Sprintf("单双周标记 type=%d 未识别，按每周处理", block.Type)
		}
	}
	return weeks, warning
}

func cleanWeekNotes(raw map[string]string) map[string]string {
	if len(raw) == 0 {
		return nil
	}
	out := make(map[string]string, len(raw))
	for key, value := range raw {
		week, err := strconv.Atoi(strings.TrimSpace(key))
		if err != nil || week < 1 || strings.TrimSpace(value) == "" {
			continue
		}
		out[strconv.Itoa(week)] = value
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

// mergeCourses 合并除周次外完全相同的课程块，避免同一门课被拆成十几条。
func mergeCourses(courses []schedule.Course) []schedule.Course {
	type key struct {
		Title, Teacher, Location, Note string
		Day, Start, Count, Color       int
	}
	index := make(map[key]int, len(courses))
	out := make([]schedule.Course, 0, len(courses))
	for _, course := range courses {
		k := key{
			Title: course.Title, Teacher: course.Teacher, Location: course.Location,
			Note: course.Note, Day: course.DayIndex, Start: course.StartSection,
			Count: course.SectionCount, Color: int(course.Color),
		}
		position, ok := index[k]
		if !ok {
			index[k] = len(out)
			out = append(out, course)
			continue
		}
		merged := &out[position]
		merged.Weeks = append(merged.Weeks, course.Weeks...)
		if len(course.WeekNotes) > 0 {
			if merged.WeekNotes == nil {
				merged.WeekNotes = make(map[string]string, len(course.WeekNotes))
			}
			for week, text := range course.WeekNotes {
				if _, exists := merged.WeekNotes[week]; !exists {
					merged.WeekNotes[week] = text
				}
			}
		}
		if merged.Credit == "" {
			merged.Credit = course.Credit
		}
	}
	return out
}

// parseColor 把 "#AARRGGBB" 转成 ARGB 整数；无法解析时返回 0，由客户端使用主题色。
func parseColor(text string) int64 {
	text = strings.TrimSpace(text)
	text = strings.TrimPrefix(text, "#")
	if len(text) == 6 {
		text = "ff" + text
	}
	if len(text) != 8 {
		return 0
	}
	value, err := strconv.ParseUint(text, 16, 32)
	if err != nil {
		return 0
	}
	return int64(value)
}

func formatCredit(credit float64) string {
	if credit <= 0 {
		return ""
	}
	return strconv.FormatFloat(credit, 'f', -1, 64)
}

func normalizeDate(text string) string {
	text = strings.TrimSpace(text)
	if text == "" {
		return ""
	}
	parts := strings.Split(strings.ReplaceAll(text, "/", "-"), "-")
	if len(parts) != 3 {
		return text
	}
	year, month, day := parts[0], parts[1], parts[2]
	if len(month) == 1 {
		month = "0" + month
	}
	if len(day) == 1 {
		day = "0" + day
	}
	return year + "-" + month + "-" + day
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}
