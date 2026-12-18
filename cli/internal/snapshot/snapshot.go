// Package snapshot 实现离线分享快照码（NJSC1:<base64url>）与共同空闲计算。
package snapshot

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"njust-cli/internal/model"
)

// Prefix 是快照码前缀。
const Prefix = "NJSC1:"

// Course 是快照里的一门课（startSection 从 0 起，与 App 一致）。
type Course struct {
	Title        string `json:"t"`
	DayIndex     int    `json:"d"`
	StartSection int    `json:"s"`
	SectionCount int    `json:"c"`
	Weeks        []int  `json:"w"`
}

// Snapshot 是可分享的课表快照。
type Snapshot struct {
	Owner     string   `json:"n"`
	CreatedAt int64    `json:"a"`
	Courses   []Course `json:"c"`
}

// FromSchedule 从课表生成快照（只保留算空闲需要的字段）。
func FromSchedule(s *model.Schedule, owner string, now time.Time) (*Snapshot, error) {
	if s == nil || len(s.Courses) == 0 {
		return nil, fmt.Errorf("课表没有课程，无法生成快照")
	}
	sn := &Snapshot{Owner: strings.TrimSpace(owner), CreatedAt: now.UnixMilli()}
	for _, c := range s.Courses {
		if c.StartSection < 1 || c.StartSection > 14 || c.DayIndex < 0 || c.DayIndex > 6 {
			continue
		}
		sn.Courses = append(sn.Courses, Course{
			Title:        c.Title,
			DayIndex:     c.DayIndex,
			StartSection: c.StartSection - 1,
			SectionCount: c.SectionCount,
			Weeks:        c.Weeks,
		})
	}
	if len(sn.Courses) == 0 {
		return nil, fmt.Errorf("课表没有可分享的课程")
	}
	return sn, nil
}

// Encode 编码成可粘贴的文本码。
func (s *Snapshot) Encode() (string, error) {
	payload, err := json.Marshal(s)
	if err != nil {
		return "", err
	}
	return Prefix + base64.RawURLEncoding.EncodeToString(payload), nil
}

// Decode 解析文本码。
func Decode(raw string) (*Snapshot, error) {
	text := strings.TrimSpace(raw)
	if !strings.HasPrefix(text, Prefix) {
		return nil, fmt.Errorf("不是梨课程分享快照（应以 %s 开头）", Prefix)
	}
	text = strings.TrimPrefix(text, Prefix)
	text = strings.Join(strings.Fields(text), "")
	payload, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(text, "="))
	if err != nil {
		return nil, fmt.Errorf("快照码内容损坏：%w", err)
	}
	var sn Snapshot
	if err := json.Unmarshal(payload, &sn); err != nil {
		return nil, fmt.Errorf("快照 JSON 解析失败：%w", err)
	}
	if len(sn.Courses) == 0 {
		return nil, fmt.Errorf("快照里没有课程")
	}
	for i := range sn.Courses {
		if sn.Courses[i].StartSection < 0 || sn.Courses[i].StartSection > 13 || sn.Courses[i].SectionCount <= 0 {
			return nil, fmt.Errorf("快照第 %d 门课的节次不合法", i+1)
		}
	}
	return &sn, nil
}

// ToSchedule 把快照转回课表模型（用于渲染/导出）。
func (s *Snapshot) ToSchedule() *model.Schedule {
	out := model.NewSchedule()
	out.SectionTimes = sectionTimes
	out.Meta = map[string]string{"parsedFrom": "snapshot", "owner": s.Owner}
	for _, c := range s.Courses {
		out.Courses = append(out.Courses, model.Course{
			Source:       model.SourceRemote,
			Title:        c.Title,
			DayIndex:     c.DayIndex,
			StartSection: c.StartSection + 1,
			SectionCount: c.SectionCount,
			Weeks:        c.Weeks,
			Color:        colorFor(c.Title),
		})
	}
	return out
}

// CommonFreeSlots 计算多份课表在第 week 周的共同空闲时段（0-based 节次）。
func CommonFreeSlots(snapshots []*Snapshot, weekNo int, totalSections int) []model.FreeSlot {
	if len(snapshots) == 0 {
		return nil
	}
	if totalSections <= 0 {
		totalSections = 13
	}
	if weekNo < 1 {
		weekNo = 1
	}
	busy := make([][]bool, 7)
	for i := range busy {
		busy[i] = make([]bool, totalSections)
	}
	for _, sn := range snapshots {
		if sn == nil {
			continue
		}
		for _, c := range sn.Courses {
			if len(c.Weeks) > 0 && !containsWeek(c.Weeks, weekNo) {
				continue
			}
			if c.StartSection < 0 || c.StartSection >= totalSections {
				continue
			}
			end := c.StartSection + c.SectionCount
			if end > totalSections {
				end = totalSections
			}
			for sec := c.StartSection; sec < end; sec++ {
				busy[c.DayIndex][sec] = true
			}
		}
	}
	var slots []model.FreeSlot
	for day := 0; day < 7; day++ {
		for sec := 0; sec < totalSections; {
			if busy[day][sec] {
				sec++
				continue
			}
			start := sec
			for sec < totalSections && !busy[day][sec] {
				sec++
			}
			slots = append(slots, model.FreeSlot{DayIndex: day, StartSection: start + 1, SectionCount: sec - start})
		}
	}
	return slots
}

func containsWeek(weeks []int, target int) bool {
	for _, w := range weeks {
		if w == target {
			return true
		}
	}
	return false
}

var sectionTimes = []model.SectionTime{
	{Section: 1, Start: "08:00", End: "08:45"},
	{Section: 2, Start: "08:50", End: "09:35"},
	{Section: 3, Start: "09:40", End: "10:25"},
	{Section: 4, Start: "10:40", End: "11:25"},
	{Section: 5, Start: "11:30", End: "12:15"},
	{Section: 6, Start: "14:00", End: "14:45"},
	{Section: 7, Start: "14:50", End: "15:35"},
	{Section: 8, Start: "15:50", End: "16:35"},
	{Section: 9, Start: "16:40", End: "17:25"},
	{Section: 10, Start: "17:30", End: "18:15"},
	{Section: 11, Start: "19:00", End: "19:45"},
	{Section: 12, Start: "19:50", End: "20:35"},
	{Section: 13, Start: "20:40", End: "21:25"},
}

var palette = []uint32{0xFF8FD3C7, 0xFFF6C177, 0xFF8DB6F7, 0xFFA9D18E, 0xFFB39DDB, 0xFFF4A7A7}

func colorFor(s string) uint32 {
	var h uint32 = 2166136261
	for _, r := range s {
		h ^= uint32(r)
		h *= 16777619
	}
	return palette[h%uint32(len(palette))]
}
