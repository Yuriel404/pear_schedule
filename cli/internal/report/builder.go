package report

import (
	"sort"
	"strconv"
	"strings"
	"unicode"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

// block 是一门课在报告计算里的只读快照。
type block struct {
	course     model.Course
	weeks      []int // 实际生效的周次；Weeks 为空时已展开成「全学期」
	clockStart int
	clockEnd   int
	hasClock   bool
}

// sortStart 返回同日排序用的起点：有钟点用钟点，否则按节次粗估。
//
// 与 Dart 的 `_clockOf(a)?.start ?? a.startSection * 50` 对齐——那里的
// startSection 是 0 基，所以这里用 `StartSection-1`。
func (b block) sortStart() int {
	if b.hasClock {
		return b.clockStart
	}
	return (b.course.StartSection - 1) * 50
}

// builder 累加学期报告需要的全部派生数据；字段命名尽量贴近 Dart 源码，
// 方便两者对照维护。
type builder struct {
	catalog       *Catalog
	semesterWeeks int // 空周次按「全学期」展开时的周数（model.Schedule.MaxWeek，缺省 25）

	totalSessions     int
	totalMinutes      int
	earlySessions     int
	eveningSessions   int
	morningSessions   int
	afternoonSessions int
	nightSessions     int
	weekendSessions   int
	maxChain          int
	chainTimes        int
	observedMaxWeek   int // Dart 里的 maxWeek：所有生效周次的最大值

	earliestStart int
	latestEnd     int

	roomVisits       map[string]int
	roomOrder        []string
	daySessions      [7]int
	dayBlocks        [7][]block
	weekendCourses   []string
	weekendCourseSet map[string]bool
	earlyDays        [7]bool
	buildings        map[string]bool
	teachers         map[string]bool
	sectionHistogram [sectionSlotCount]int
	categorySessions map[string]int
	categoryOrder    []string
	weekSessions     map[int]int

	courseCount int

	// finalize 之后填充。
	crossBuilding        int
	gapCount             int
	maxGapMinutes        int
	busiestDay           int
	lightestDay          int
	emptyWeekdays        []string
	activeDayCount       int
	favoriteRoom         string
	favoriteRoomVisits   int
	favoriteShare        float64
	topRooms             []RoomStat
	categoryStats        []CategoryStat
	weeklyLoad           []WeeklyLoad
	busiestWeek          int
	lightestWeek         int
	busiestWeekSessions  int
	lightestWeekSessions int
	peakSection          int
}

func newBuilder(catalog *Catalog, semesterWeeks int) *builder {
	return &builder{
		catalog:          catalog,
		semesterWeeks:    semesterWeeks,
		earliestStart:    24 * 60,
		roomVisits:       map[string]int{},
		weekendCourseSet: map[string]bool{},
		buildings:        map[string]bool{},
		teachers:         map[string]bool{},
		categorySessions: map[string]int{},
		weekSessions:     map[int]int{},
	}
}

// run 遍历课程累加基础计数（对应 Dart fromCourses 里的第一个循环）。
func (b *builder) run(courses []model.Course) {
	for _, course := range courses {
		weeks := b.effectiveWeeks(course)
		weekCount := len(weeks)
		perWeek := course.SectionCount
		sessions := perWeek * weekCount
		b.totalSessions += sessions

		day := clampDay(course.DayIndex)
		b.daySessions[day] += sessions

		startSection := course.StartSection - 1 // 报告内部用 0 基节次
		clockStart, clockEnd, hasClock := clockOf(course)
		b.dayBlocks[day] = append(b.dayBlocks[day], block{
			course:     course,
			weeks:      weeks,
			clockStart: clockStart,
			clockEnd:   clockEnd,
			hasClock:   hasClock,
		})

		// 早八：08:00 开始（第 1 节）。按周计次，不乘连堂节数。
		if startSection <= 0 {
			b.earlySessions += weekCount
			b.earlyDays[day] = true
		}

		// 晚课：19:00 及以后开始（0 基第 10 节 = 19:00），按周展开计节数。
		if startSection >= 10 {
			b.eveningSessions += sessions
		}

		// 时段分布按「每个小节落在哪个时段」算，一节算一格。
		for i := 0; i < perWeek; i++ {
			section := startSection + i
			if section >= 0 && section < len(b.sectionHistogram) {
				b.sectionHistogram[section] += weekCount
			}
			if section < 5 {
				b.morningSessions += weekCount
			} else if section < 10 {
				b.afternoonSessions += weekCount
			} else {
				b.nightSessions += weekCount
			}
		}

		if day >= 5 {
			b.weekendSessions += sessions
			if name := strings.TrimSpace(course.Title); name != "" && !b.weekendCourseSet[name] {
				b.weekendCourseSet[name] = true
				b.weekendCourses = append(b.weekendCourses, name)
			}
		}

		if perWeek > b.maxChain {
			b.maxChain = perWeek
		}
		if perWeek >= 3 {
			b.chainTimes += weekCount
		}

		if room := strings.TrimSpace(course.Location); room != "" {
			if _, ok := b.roomVisits[room]; !ok {
				b.roomOrder = append(b.roomOrder, room)
			}
			b.roomVisits[room] += sessions
			b.buildings[buildingOf(room)] = true
		}

		if teacher := strings.TrimSpace(course.Teacher); teacher != "" {
			b.teachers[teacher] = true
		}

		// 课程构成：优先按课程号查映射库，查不到再按课名关键词兜底。
		category := categoryFor(b.catalog, course)
		if _, ok := b.categorySessions[category]; !ok {
			b.categoryOrder = append(b.categoryOrder, category)
		}
		b.categorySessions[category] += sessions

		if hasClock {
			b.totalMinutes += (clockEnd - clockStart) * weekCount
			if clockStart < b.earliestStart {
				b.earliestStart = clockStart
			}
			if clockEnd > b.latestEnd {
				b.latestEnd = clockEnd
			}
		} else {
			// 拿不到时刻（网课 / 节次越界）按每节 45 分钟估，不让总学时凭空少一截。
			b.totalMinutes += 45 * sessions
		}

		for _, week := range weeks {
			if week > b.observedMaxWeek {
				b.observedMaxWeek = week
			}
			b.weekSessions[week] += perWeek
		}
	}
}

// finalize 计算依赖全量课程的派生数据（跨楼、空窗、峰谷、据点、周负载……）。
func (b *builder) finalize() {
	b.computeCrossAndGap()

	busiestDay, lightestDay := 0, 0
	for i := 1; i < len(b.daySessions); i++ {
		if b.daySessions[i] > b.daySessions[busiestDay] {
			busiestDay = i
		}
		if b.daySessions[i] < b.daySessions[lightestDay] {
			lightestDay = i
		}
	}
	b.busiestDay = busiestDay
	b.lightestDay = lightestDay

	b.emptyWeekdays = make([]string, 0, 5)
	activeDays := 0
	for day := 0; day < 7; day++ {
		if b.daySessions[day] > 0 {
			activeDays++
		}
		if day < 5 && b.daySessions[day] == 0 {
			b.emptyWeekdays = append(b.emptyWeekdays, week.WeekdayNames[day])
		}
	}
	b.activeDayCount = activeDays

	b.computeRooms()
	b.computeCategories()
	b.computeWeeklyLoad()
	b.computePeakSection()
}

// computeCrossAndGap 统计同一天里相邻两节课的换楼与长空窗。
//
// 跨楼是「相邻两节课地点不同记 1 次」，不乘周数；空窗按两门课重叠的周数
// 累计，单周课不会算成整学期都空着。
func (b *builder) computeCrossAndGap() {
	crossBuilding := 0
	gapCount := 0
	maxGapMinutes := 0
	for day := 0; day < len(b.dayBlocks); day++ {
		blocks := b.dayBlocks[day]
		if len(blocks) < 2 {
			continue
		}
		sorted := make([]block, len(blocks))
		copy(sorted, blocks)
		sort.SliceStable(sorted, func(i, j int) bool {
			return sorted[i].sortStart() < sorted[j].sortStart()
		})
		for i := 1; i < len(sorted); i++ {
			previous := sorted[i-1]
			current := sorted[i]
			before := strings.TrimSpace(previous.course.Location)
			after := strings.TrimSpace(current.course.Location)
			if before != "" && after != "" && before != after {
				crossBuilding++
			}

			if !previous.hasClock || !current.hasClock {
				continue
			}
			gap := current.clockStart - previous.clockEnd
			if gap <= 0 {
				continue
			}
			if gap > maxGapMinutes {
				maxGapMinutes = gap
			}
			if gap >= 120 {
				gapCount += overlapWeeks(previous.weeks, current.weeks)
			}
		}
	}
	b.crossBuilding = crossBuilding
	b.gapCount = gapCount
	b.maxGapMinutes = maxGapMinutes
}

// computeRooms 按课节数降序统计据点；同分保持首次出现顺序（稳定排序）。
func (b *builder) computeRooms() {
	type roomEntry struct {
		room     string
		sessions int
	}
	entries := make([]roomEntry, 0, len(b.roomOrder))
	for _, room := range b.roomOrder {
		entries = append(entries, roomEntry{room: room, sessions: b.roomVisits[room]})
	}
	sort.SliceStable(entries, func(i, j int) bool { return entries[i].sessions > entries[j].sessions })

	b.favoriteRoom = "暂无"
	if len(entries) > 0 {
		b.favoriteRoom = entries[0].room
		b.favoriteRoomVisits = entries[0].sessions
	}
	b.topRooms = make([]RoomStat, 0, 3)
	for i := 0; i < len(entries) && i < 3; i++ {
		b.topRooms = append(b.topRooms, RoomStat{
			Room:     entries[i].room,
			Sessions: entries[i].sessions,
			Share:    shareOf(entries[i].sessions, b.totalSessions),
		})
	}
	if len(b.topRooms) > 0 {
		b.favoriteShare = b.topRooms[0].Share
	}
}

// computeCategories 按课节数降序统计课程构成；同分保持首次出现顺序。
func (b *builder) computeCategories() {
	type categoryEntry struct {
		name     string
		sessions int
	}
	entries := make([]categoryEntry, 0, len(b.categoryOrder))
	for _, name := range b.categoryOrder {
		entries = append(entries, categoryEntry{name: name, sessions: b.categorySessions[name]})
	}
	sort.SliceStable(entries, func(i, j int) bool { return entries[i].sessions > entries[j].sessions })

	b.categoryStats = make([]CategoryStat, 0, len(entries))
	for _, entry := range entries {
		b.categoryStats = append(b.categoryStats, CategoryStat{
			Name:     entry.name,
			Sessions: entry.sessions,
			Share:    shareOf(entry.sessions, b.totalSessions),
		})
	}
}

// computeWeeklyLoad 生成第 1 周到最后一节课所在周的课节曲线。
func (b *builder) computeWeeklyLoad() {
	lastWeek := weekCountOf(b.observedMaxWeek)
	b.weeklyLoad = make([]WeeklyLoad, 0, lastWeek)
	b.busiestWeek = 1
	b.lightestWeek = 1
	b.busiestWeekSessions = 0
	b.lightestWeekSessions = 1 << 20
	for week := 1; week <= lastWeek; week++ {
		sessions := b.weekSessions[week]
		b.weeklyLoad = append(b.weeklyLoad, WeeklyLoad{Week: week, Sessions: sessions})
		if sessions > b.busiestWeekSessions {
			b.busiestWeek = week
			b.busiestWeekSessions = sessions
		}
		if sessions < b.lightestWeekSessions {
			b.lightestWeek = week
			b.lightestWeekSessions = sessions
		}
	}
}

// computePeakSection：最常上课的节次，同频取靠前的节次（Dart indexOf 语义）。
func (b *builder) computePeakSection() {
	peakValue := 0
	for _, value := range b.sectionHistogram {
		if value > peakValue {
			peakValue = value
		}
	}
	for index, value := range b.sectionHistogram {
		if value == peakValue {
			b.peakSection = index
			break
		}
	}
}

// effectiveWeeks 返回课程实际生效的周次。
//
// Dart 里 activeWeeks 恒为显式列表（空列表只当 1 周处理）；CLI 的模型约定
// 「Weeks 为空 = 全学期」，所以这里按 1..MaxWeek 展开，与 ICS 导出的口径一致。
func (b *builder) effectiveWeeks(course model.Course) []int {
	if len(course.Weeks) > 0 {
		return course.Weeks
	}
	weeks := make([]int, b.semesterWeeks)
	for index := range weeks {
		weeks[index] = index + 1
	}
	return weeks
}

// clockOf 返回某门课的真实起止分钟；拿不到时刻（第 14 节网课 / 节次越界）时
// 返回 ok=false。仅当 `startSection+sectionCount-1 < 13` 时才有钟点。
func clockOf(course model.Course) (start, end int, ok bool) {
	startIndex := course.StartSection - 1
	endIndex := startIndex + course.SectionCount - 1
	if startIndex < 0 || endIndex >= sectionSlotCount {
		return 0, 0, false
	}
	start, startOK := week.SectionStartMinute(startIndex + 1)
	end, endOK := week.SectionEndMinute(endIndex + 1)
	if !startOK || !endOK {
		return 0, 0, false
	}
	return start, end, true
}

// overlapWeeks 返回两门课重叠的周数（至少按 1 次算）。
func overlapWeeks(a, b []int) int {
	if len(a) > len(b) {
		a, b = b, a
	}
	right := make(map[int]struct{}, len(b))
	for _, week := range b {
		right[week] = struct{}{}
	}
	count := 0
	for _, week := range a {
		if _, ok := right[week]; ok {
			count++
		}
	}
	if count == 0 {
		return 1
	}
	return count
}

// clampDay 把 dayIndex 收进 0..6（0 = 周一）。
func clampDay(day int) int {
	if day < 0 {
		return 0
	}
	if day > 6 {
		return 6
	}
	return day
}

// buildingOf 把地点前缀当楼栋：`教三-201` → `教三`，`第四教学楼402` → `第四教学楼`。
func buildingOf(room string) string {
	// 分隔符：短横线（半角 / 全角 / 破折号）或空白，取第一个出现的位置（>0）。
	for index, r := range room {
		if r == '-' || r == '－' || r == '—' || unicode.IsSpace(r) {
			if index > 0 {
				return room[:index]
			}
			break
		}
	}
	// `^(.+?楼)`：第一个前面还有字符的「楼」，捕获到它为止。
	searchFrom := 0
	for {
		index := strings.Index(room[searchFrom:], "楼")
		if index < 0 {
			break
		}
		position := searchFrom + index
		if position > 0 {
			return room[:position+len("楼")]
		}
		searchFrom = position + len("楼")
	}
	runes := []rune(room)
	if len(runes) <= 4 {
		return room
	}
	return string(runes[:len(runes)-3])
}

// dayLoad 返回周一到周日各自的课节数，恒为 7 项。
func (b *builder) dayLoad() []DayLoad {
	out := make([]DayLoad, 7)
	for day := 0; day < 7; day++ {
		out[day] = DayLoad{
			Name:      week.WeekdayNames[day],
			Sessions:  b.daySessions[day],
			IsWeekend: day >= 5,
		}
	}
	return out
}

// earlyDayNames 返回有早八的那几天（按周一到周日排序）。
func (b *builder) earlyDayNames() []string {
	out := make([]string, 0, 7)
	for day := 0; day < len(b.earlyDays); day++ {
		if b.earlyDays[day] {
			out = append(out, week.WeekdayNames[day])
		}
	}
	return out
}

// earliestStartText：没有可解析时刻时显示 `—`。
func (b *builder) earliestStartText() string {
	if b.earliestStart == 24*60 {
		return "—"
	}
	return week.FormatMinute(b.earliestStart)
}

// latestEndText：没有可解析时刻时显示 `—`。
func (b *builder) latestEndText() string {
	if b.latestEnd == 0 {
		return "—"
	}
	return week.FormatMinute(b.latestEnd)
}

// peakSectionText：例如「第 3 节」。
func (b *builder) peakSectionText() string {
	return "第 " + strconv.Itoa(b.peakSection+1) + " 节"
}

// shareOf 计算占比，总量为 0 时返回 0。
func shareOf(part, total int) float64 {
	if total == 0 {
		return 0
	}
	return float64(part) / float64(total)
}
