// Package report 把 App 的「学期报告」计算移植为 Go。
//
// 唯一权威来源是 lib/services/semester_report.dart 与
// lib/services/course_category_catalog.dart：六维阈值、档位、星级，称号候选池、
// 徽章、换算事实与结语文案都按那份实现逐条对齐，不另造规则。
//
// 输入是 CLI 的 model.Schedule（Course.StartSection 为 1 基，Dart 里是 0 基），
// 输出是面向 CLI JSON 契约的 Report；契约之外的 Dart 派生数据（教师数、据点、
// 课程构成等）放在 Details() 里，不污染 JSON。
package report

import (
	"sort"
	"strconv"
	"strings"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

// Schema 是学期报告 JSON 的 schema 标识。
const Schema = "njust.report/v1"

// RulesVersion 是评分规则版本（年月）。
//
// 阈值、称号池、徽章条件一改，同一份课表算出来的分数就会变；报告会被截图
// 转发，隔一学期再翻出来对比时必须能看出这是哪一版规则算的。
// **改阈值 / 权重 / 档位时同步改这里。**
const RulesVersion = "2026-11"

// 六个「受苦」维度，顺序即界面里的展示顺序，改动顺序会改变「最强项」的判定
// 优先级（同分时靠前者胜出）。与 Dart 的 ReportAxis 枚举同名同序。
const (
	AxisEarly   = "early"
	AxisChain   = "chain"
	AxisCross   = "cross"
	AxisWeekend = "weekend"
	AxisEvening = "evening"
	AxisGap     = "gap"
)

var axisOrder = []string{AxisEarly, AxisChain, AxisCross, AxisWeekend, AxisEvening, AxisGap}

// axisIndexOf 返回维度在 Dart 枚举里的序号（称号种子按它偏移）。
func axisIndexOf(axis string) int {
	for index, item := range axisOrder {
		if item == axis {
			return index
		}
	}
	return 0
}

// sectionSlotCount 是带钟点的节次数（第 14 节是网课，没有起止时刻）。
const sectionSlotCount = 13

// Metric 是学期报告里的一个维度。
type Metric struct {
	Axis   string `json:"axis"`
	Label  string `json:"label"`
	Value  string `json:"value"`
	Unit   string `json:"unit"`
	Level  int    `json:"level"`
	Stars  int    `json:"stars"`
	Head   string `json:"head"`
	Detail string `json:"detail"`
}

// Badge 是满足条件才出现的徽章。
type Badge struct {
	Icon   string `json:"icon"`
	Name   string `json:"name"`
	Detail string `json:"detail"`
}

// Fact 是一条「把课表换算成人能懂的量」的数字冷知识。
type Fact struct {
	Label string `json:"label"`
	Value string `json:"value"`
	Note  string `json:"note,omitempty"`
}

// DayLoad 是某一天的课节数（周一 → 周日）。
type DayLoad struct {
	Name      string `json:"name"`
	Sessions  int    `json:"sessions"`
	IsWeekend bool   `json:"isWeekend"`
}

// WeeklyLoad 是某一周的课节数。
type WeeklyLoad struct {
	Week     int `json:"week"`
	Sessions int `json:"sessions"`
}

// RoomStat 是据点统计。
type RoomStat struct {
	Room     string  `json:"room"`
	Sessions int     `json:"sessions"`
	Share    float64 `json:"share"`
}

// CategoryStat 是课程构成里的一类。
type CategoryStat struct {
	Name     string  `json:"name"`
	Sessions int     `json:"sessions"`
	Share    float64 `json:"share"`
}

// Details 收纳 Report JSON 契约之外、但 Dart 报告仍会展示/使用的派生数据。
//
// CLI 目前的 --json 契约只暴露 Report 的字段；需要教师数、据点、课程构成、
// 一周节奏等页面内容时，用 Report.Details() 读取，避免另算一遍。
type Details struct {
	TeacherCount         int            `json:"teacherCount"`
	TotalMinutes         int            `json:"totalMinutes"`
	WeekCount            int            `json:"weekCount"`
	ActiveDayCount       int            `json:"activeDayCount"`
	DayLoad              []DayLoad      `json:"dayLoad"`
	EarlyDayNames        []string       `json:"earlyDayNames"`
	WeekendCourseNames   []string       `json:"weekendCourseNames"`
	MaxGapMinutes        int            `json:"maxGapMinutes"`
	ChainTimes           int            `json:"chainTimes"`
	FavoriteRoom         string         `json:"favoriteRoom"`
	FavoriteRoomVisits   int            `json:"favoriteRoomVisits"`
	TopRooms             []RoomStat     `json:"topRooms"`
	BuildingCount        int            `json:"buildingCount"`
	EarliestStartText    string         `json:"earliestStartText"`
	LatestEndText        string         `json:"latestEndText"`
	PeakSectionText      string         `json:"peakSectionText"`
	MorningSessions      int            `json:"morningSessions"`
	AfternoonSessions    int            `json:"afternoonSessions"`
	NightSessions        int            `json:"nightSessions"`
	WeeklyLoad           []WeeklyLoad   `json:"weeklyLoad"`
	BusiestWeekSessions  int            `json:"busiestWeekSessions"`
	LightestWeekSessions int            `json:"lightestWeekSessions"`
	Categories           []CategoryStat `json:"categories"`
	TitleNote            string         `json:"titleNote"`
}

// Report 是学期报告。全部由本地课表推算，不发请求、不涉及成绩。
//
// 评级是规则而非模型生成：同一份课表永远得到同一个等级与称号。
type Report struct {
	Schema        string   `json:"schema"`
	RulesVersion  string   `json:"rulesVersion"`
	Metrics       []Metric `json:"metrics"`
	TotalLevel    int      `json:"totalLevel"`
	Score         int      `json:"score"`
	Grade         string   `json:"grade"`
	GradeAlias    string   `json:"gradeAlias"`
	Title         string   `json:"title"`
	Comment       string   `json:"comment"`
	Badges        []Badge  `json:"badges"`
	Facts         []Fact   `json:"facts"`
	Care          []string `json:"care"`
	TotalSessions int      `json:"totalSessions"`
	CourseCount   int      `json:"courseCount"`
	TotalHours    float64  `json:"totalHours"` // 整小时不带小数，否则保留一位
	BusiestWeek   int      `json:"busiestWeek"`
	LightestWeek  int      `json:"lightestWeek"`
	BusiestDay    string   `json:"busiestDay"`
	LightestDay   string   `json:"lightestDay"`
	EmptyWeekdays []string `json:"emptyWeekdays,omitempty"`

	// details 不进 JSON：契约之外的派生数据通过 Details() 读取。
	details Details
}

// Details 返回契约之外的 Dart 派生数据（只读，勿改返回的切片）。
func (r *Report) Details() Details { return r.details }

// Options 是 Build 的可选项。
type Options struct {
	// Catalog 是课程类别映射库；为 nil 时全部退回关键词规则。
	Catalog *Catalog
}

// Build 从课表推算学期报告。课表为空（含 s 为 nil）时返回 Dart 的空报告。
func Build(s *model.Schedule, opts Options) *Report {
	if s == nil || len(s.Courses) == 0 {
		return emptyReport()
	}
	semesterWeeks := s.MaxWeek
	if semesterWeeks < 1 {
		// model.NewSchedule 的默认值；与 ICS 导出按 25 周展开「全学期」同口径。
		semesterWeeks = 25
	}
	b := newBuilder(opts.Catalog, semesterWeeks)
	b.courseCount = len(s.Courses)
	b.run(s.Courses)
	b.finalize()
	return b.report()
}

// emptyReport 对应 Dart 的 SemesterReport.empty()。
func emptyReport() *Report {
	return &Report{
		Schema:       Schema,
		RulesVersion: RulesVersion,
		Metrics:      []Metric{},
		Badges:       []Badge{},
		Facts:        []Fact{},
		Care: []string{
			"先同步一次课表：报告全部由本地课表推算，登录教务同步后才有内容。",
		},
		Score:       0,
		Grade:       "C",
		GradeAlias:  "养生局",
		Title:       "待开学",
		Comment:     "还没有课表数据，先同步一次课表再来看看。",
		BusiestDay:  "—",
		LightestDay: "—",
		details: Details{
			TitleNote: "课表还是空的，等有课了再来领称号。",
		},
	}
}

// levelOf 是三维分档：达到 high 记 3、mid 记 2、low 记 1，否则 0。
func levelOf(value, high, mid, low int) int {
	if value >= high {
		return 3
	}
	if value >= mid {
		return 2
	}
	if value >= low {
		return 1
	}
	return 0
}

// gradeOf 把六维合计（0–18）映射成等级与别名。
func gradeOf(total int) (string, string) {
	switch {
	case total >= 14:
		return "S", "极限模式"
	case total >= 10:
		return "A", "高压模式"
	case total >= 5:
		return "B", "正常难度"
	default:
		return "C", "养生局"
	}
}

// scoreOf 把六维合计折算到 60–100：60 是合格线，满分只对应六项全 3 档。
func scoreOf(total int) int {
	return 60 + int(roundHalfAwayDiv(int64(total)*40, 18))
}

// writeReport 把 builder 累加好的数据装配成 Report（Build 的唯一出口）。
func (b *builder) report() *Report {
	levels := [6]int{
		levelOf(b.earlySessions, 21, 10, 1),
		levelOf(b.maxChain, 9, 7, 5),
		levelOf(b.crossBuilding, 15, 8, 3),
		levelOf(b.weekendSessions, 17, 7, 1),
		levelOf(b.eveningSessions, 21, 9, 1),
		levelOf(b.gapCount, 21, 9, 1),
	}
	total := 0
	for _, level := range levels {
		total += level
	}
	grade, gradeAlias := gradeOf(total)

	metrics := buildMetrics(b, levels)
	ranked := make([]Metric, len(metrics))
	copy(ranked, metrics)
	// 同分时保持轴序（early → gap），与任务要求的稳定排序一致。
	sort.SliceStable(ranked, func(i, j int) bool { return ranked[i].Level > ranked[j].Level })

	title, titleNote := pickTitle(titleContext{
		ranked:          ranked,
		totalSessions:   b.totalSessions,
		courseCount:     b.courseCount,
		earlySessions:   b.earlySessions,
		eveningSessions: b.eveningSessions,
		weekendSessions: b.weekendSessions,
		gapCount:        b.gapCount,
		activeDayCount:  b.activeDayCount,
		emptyWeekdays:   b.emptyWeekdays,
		favoriteShare:   b.favoriteShare,
		buildingCount:   len(b.buildings),
		teacherCount:    len(b.teachers),
		level:           total,
	})

	return &Report{
		Schema:        Schema,
		RulesVersion:  RulesVersion,
		Metrics:       metrics,
		TotalLevel:    total,
		Score:         scoreOf(total),
		Grade:         grade,
		GradeAlias:    gradeAlias,
		Title:         title,
		Comment:       commentOf(ranked, grade),
		Badges:        b.buildBadges(total),
		Facts:         b.buildFacts(),
		Care:          b.buildCare(),
		TotalSessions: b.totalSessions,
		CourseCount:   b.courseCount,
		TotalHours:    totalHoursValue(b.totalMinutes),
		BusiestWeek:   b.busiestWeek,
		LightestWeek:  b.lightestWeek,
		BusiestDay:    week.WeekdayNames[b.busiestDay],
		LightestDay:   week.WeekdayNames[b.lightestDay],
		EmptyWeekdays: b.emptyWeekdays,
		details: Details{
			TeacherCount:         len(b.teachers),
			TotalMinutes:         b.totalMinutes,
			WeekCount:            weekCountOf(b.observedMaxWeek),
			ActiveDayCount:       b.activeDayCount,
			DayLoad:              b.dayLoad(),
			EarlyDayNames:        b.earlyDayNames(),
			WeekendCourseNames:   append([]string(nil), b.weekendCourses...),
			MaxGapMinutes:        b.maxGapMinutes,
			ChainTimes:           b.chainTimes,
			FavoriteRoom:         b.favoriteRoom,
			FavoriteRoomVisits:   b.favoriteRoomVisits,
			TopRooms:             b.topRooms,
			BuildingCount:        len(b.buildings),
			EarliestStartText:    b.earliestStartText(),
			LatestEndText:        b.latestEndText(),
			PeakSectionText:      b.peakSectionText(),
			MorningSessions:      b.morningSessions,
			AfternoonSessions:    b.afternoonSessions,
			NightSessions:        b.nightSessions,
			WeeklyLoad:           b.weeklyLoad,
			BusiestWeekSessions:  b.busiestWeekSessions,
			LightestWeekSessions: b.lightestWeekSessions,
			Categories:           b.categoryStats,
			TitleNote:            titleNote,
		},
	}
}

// commentOf：最强项开头，次强项补一刀，结尾按等级收束。
func commentOf(ranked []Metric, grade string) string {
	top := ranked[0]
	if top.Level == 0 {
		return "六个维度全部挂零，课表排得像休假申请表，这学期自由时间很充裕。"
	}
	var buffer strings.Builder
	second := Metric{}
	if len(ranked) > 1 {
		second = ranked[1]
	}
	early, evening := Metric{}, Metric{}
	for _, m := range ranked {
		switch m.Axis {
		case AxisEarly:
			early = m
		case AxisEvening:
			evening = m
		}
	}
	if (top.Axis == AxisEarly || second.Axis == AxisEarly) &&
		early.Value != "0" && evening.Value != "0" && evening.Value != "" {
		buffer.WriteString("每天早上和被窝告别，晚上踏着夜色回宿舍。")
		buffer.WriteString("早八 " + early.Value + " 次，晚课 " + evening.Value + " 节，")
	} else {
		buffer.WriteString(top.Head)
		if second.Level >= 2 {
			buffer.WriteString("，还叠着" + second.Head)
		} else if second.Level == 1 {
			buffer.WriteString("，偶尔" + second.Head)
		}
		buffer.WriteString("。")
	}
	switch grade {
	case "S":
		buffer.WriteString("这一学期，早出晚归是常态。再忙，也要记得对自己好一些。")
	case "A":
		buffer.WriteString("这一学期，早出晚归是常态。记得对自己好一些。")
	case "B":
		buffer.WriteString("这一学期，有忙也有闲。记得对自己好一些。")
	default:
		buffer.WriteString("这一学期，节奏很轻松。记得对自己好一些。")
	}
	return buffer.String()
}

// totalHoursValue 返回 Dart totalHoursText 口径的小时数：整小时不带小数，
// 否则保留一位（半值远离零）。Report.TotalHours 是 float64，这里给的就是
// App 上显示的那个数，避免 JSON 里出现 89.83333333333333 这种尾巴。
func totalHoursValue(totalMinutes int) float64 {
	decimals := 1
	if totalMinutes%60 == 0 {
		decimals = 0
	}
	value, err := strconv.ParseFloat(formatFixed(int64(totalMinutes), 60, decimals), 64)
	if err != nil {
		return float64(totalMinutes) / 60
	}
	return value
}

// weekCountOf 对齐 Dart 的 `maxWeek == 0 ? 1 : maxWeek`。
func weekCountOf(observedMaxWeek int) int {
	if observedMaxWeek == 0 {
		return 1
	}
	return observedMaxWeek
}
