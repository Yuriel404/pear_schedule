package report

import (
	"encoding/json"
	"strings"
	"testing"

	"njust-cli/internal/model"
)

// weekRange 生成闭区间周次，便于构造「第 1–12 周」这类课。
func weekRange(from, to int) []int {
	out := make([]int, 0, to-from+1)
	for week := from; week <= to; week++ {
		out = append(out, week)
	}
	return out
}

func metricByAxis(t *testing.T, report *Report, axis string) Metric {
	t.Helper()
	for _, metric := range report.Metrics {
		if metric.Axis == axis {
			return metric
		}
	}
	t.Fatalf("报告里找不到维度 %q", axis)
	return Metric{}
}

func TestEmptyReport(t *testing.T) {
	reports := []*Report{
		Build(nil, Options{}),
		Build(&model.Schedule{}, Options{}),
	}
	for index, report := range reports {
		if report == nil {
			t.Fatalf("第 %d 个空课表返回了 nil", index)
		}
		if report.Schema != "njust.report/v1" {
			t.Errorf("schema = %q", report.Schema)
		}
		if report.RulesVersion != "2026-11" {
			t.Errorf("rulesVersion = %q", report.RulesVersion)
		}
		if len(report.Metrics) != 0 || len(report.Badges) != 0 || len(report.Facts) != 0 {
			t.Errorf("空报告不应带 metrics/badges/facts：%d/%d/%d",
				len(report.Metrics), len(report.Badges), len(report.Facts))
		}
		if report.Score != 0 {
			t.Errorf("score = %d，期望 0", report.Score)
		}
		if report.TotalLevel != 0 {
			t.Errorf("totalLevel = %d，期望 0", report.TotalLevel)
		}
		if report.Grade != "C" || report.GradeAlias != "养生局" {
			t.Errorf("空报告等级 = %q/%q，期望 C/养生局", report.Grade, report.GradeAlias)
		}
		if report.Title != "待开学" {
			t.Errorf("title = %q，期望 待开学", report.Title)
		}
		if !strings.Contains(report.Comment, "还没有课表数据") {
			t.Errorf("comment = %q", report.Comment)
		}
		if len(report.Care) != 1 || !strings.Contains(report.Care[0], "先同步一次课表") {
			t.Errorf("care = %v，期望只有一条「先同步一次课表」", report.Care)
		}
		if report.TotalSessions != 0 || report.CourseCount != 0 || report.TotalHours != 0 {
			t.Errorf("空报告计数应为 0：%d/%d/%v", report.TotalSessions, report.CourseCount, report.TotalHours)
		}
		if report.BusiestWeek != 0 || report.LightestWeek != 0 {
			t.Errorf("空报告周次应为 0：%d/%d", report.BusiestWeek, report.LightestWeek)
		}
		if report.BusiestDay != "—" || report.LightestDay != "—" {
			t.Errorf("空报告峰谷日应为 —：%q/%q", report.BusiestDay, report.LightestDay)
		}
		if len(report.EmptyWeekdays) != 0 {
			t.Errorf("空报告 emptyWeekdays = %v", report.EmptyWeekdays)
		}
		if details := report.Details(); details.WeekCount != 0 || details.TotalMinutes != 0 {
			t.Errorf("空报告 details 应为零值：%+v", details)
		}

		payload, err := json.Marshal(report)
		if err != nil {
			t.Fatalf("JSON 序列化失败：%v", err)
		}
		for _, key := range []string{`"schema":"njust.report/v1"`, `"totalLevel":0`, `"gradeAlias":"养生局"`} {
			if !strings.Contains(string(payload), key) {
				t.Errorf("JSON 缺少 %s：%s", key, payload)
			}
		}
		if strings.Contains(string(payload), "details") {
			t.Errorf("details 不应进 JSON：%s", payload)
		}
	}
}

// TestTypicalThreeCourses 用与 Dart 单测同构的三门课，验证六维档位、总分曲线、
// 徽章/事实/关心话数量与关键派生数据。
func TestTypicalThreeCourses(t *testing.T) {
	schedule := model.NewSchedule()
	schedule.Courses = []model.Course{
		{
			Title: "结构力学", Teacher: "刘老师", Location: "教三-201",
			DayIndex: 0, StartSection: 1, SectionCount: 4, Weeks: weekRange(1, 12),
		},
		{
			Title: "体育", Teacher: "张老师", Location: "体育馆",
			DayIndex: 0, StartSection: 6, SectionCount: 2, Weeks: weekRange(1, 12),
		},
		{
			Title: "形势与政策", Teacher: "王老师", Location: "第四教学楼-101",
			DayIndex: 5, StartSection: 3, SectionCount: 2, Weeks: weekRange(1, 12),
		},
	}
	report := Build(schedule, Options{})

	// 六维：早八 12 次 → 2 档；连堂 4 节 → 0 档；跨楼 1 次 → 0 档；
	// 周末 24 节 → 3 档；晚课 0 → 0 档；空窗 12 次 → 2 档。合计 7。
	expectedLevels := map[string]int{
		AxisEarly:   2,
		AxisChain:   0,
		AxisCross:   0,
		AxisWeekend: 3,
		AxisEvening: 0,
		AxisGap:     2,
	}
	total := 0
	for axis, level := range expectedLevels {
		metric := metricByAxis(t, report, axis)
		if metric.Level != level {
			t.Errorf("%s level = %d，期望 %d（value=%s）", axis, metric.Level, level, metric.Value)
		}
		total += level
	}
	if report.TotalLevel != total {
		t.Errorf("totalLevel = %d，期望 %d", report.TotalLevel, total)
	}
	if report.Score != 76 {
		t.Errorf("score = %d，期望 76", report.Score)
	}
	if report.Grade != "B" || report.GradeAlias != "正常难度" {
		t.Errorf("grade = %q/%q，期望 B/正常难度", report.Grade, report.GradeAlias)
	}
	if report.TotalSessions != 96 || report.CourseCount != 3 {
		t.Errorf("sessions/course = %d/%d，期望 96/3", report.TotalSessions, report.CourseCount)
	}
	if report.TotalHours != 81 {
		t.Errorf("totalHours = %v，期望 81", report.TotalHours)
	}

	early := metricByAxis(t, report, AxisEarly)
	if early.Value != "12" || early.Unit != "次" || early.Head != "早八 12 次" || early.Stars != 3 {
		t.Errorf("早八指标不符：%+v", early)
	}
	if early.Detail != "早八 12 次，作息基本被早课接管了。" {
		t.Errorf("早八 detail = %q", early.Detail)
	}
	chain := metricByAxis(t, report, AxisChain)
	if chain.Value != "4" || chain.Unit != "节" || chain.Head != "最长连堂 4 节" || chain.Stars != 0 {
		t.Errorf("连堂指标不符：%+v", chain)
	}
	weekend := metricByAxis(t, report, AxisWeekend)
	if weekend.Value != "24" || weekend.Level != 3 || weekend.Stars != 5 {
		t.Errorf("周末指标不符：%+v", weekend)
	}
	gap := metricByAxis(t, report, AxisGap)
	if gap.Value != "12" || gap.Stars != 3 {
		t.Errorf("空窗指标不符：%+v", gap)
	}
	if gap.Detail != "长空档 12 次，最长 2 小时，刚好够在附近自习室坐一会儿。" {
		t.Errorf("空窗 detail = %q", gap.Detail)
	}
	if report.Comment != "周末 24 节课，还叠着早八 12 次。这一学期，有忙也有闲。记得对自己好一些。" {
		t.Errorf("comment = %q", report.Comment)
	}

	// 称号：教室占用 50% 触发「教室钉子户」（权重 31，压过维度池）。
	if report.Title != "教室钉子户" {
		t.Errorf("title = %q，期望 教室钉子户", report.Title)
	}
	if note := report.Details().TitleNote; note != "超过四成的课都在同一间教室，那块黑板你比老师还熟。" {
		t.Errorf("titleNote = %q", note)
	}

	if len(report.Facts) != 4 {
		t.Fatalf("facts 数量 = %d，期望 4", len(report.Facts))
	}
	expectedFacts := []Fact{
		{Label: "总学时", Value: "81.0 小时", Note: "约等于 10.1 个 8 小时工作日"},
		{Label: "相当于", Value: "32 部电影", Note: "按每部 2.5 小时折算"},
		{Label: "路上", Value: "0.1 小时", Note: "跨楼 1 次，按每次步行 8 分钟估算"},
		{Label: "课表占用", Value: "9%", Note: "12 周 × 7 天 × 13 节的格子里，你填了 96 格"},
	}
	for index, want := range expectedFacts {
		if report.Facts[index] != want {
			t.Errorf("facts[%d] = %+v，期望 %+v", index, report.Facts[index], want)
		}
	}

	// 徽章：周末无休 + 教室钉子户 + 摸鱼日。
	if len(report.Badges) != 3 {
		t.Fatalf("badges 数量 = %d，期望 3：%+v", len(report.Badges), report.Badges)
	}
	expectedBadges := []Badge{
		{Icon: "calendar", Name: "周末无休", Detail: "周末还有 24 节课，双休基本只存在于日历上。"},
		{Icon: "seat", Name: "教室钉子户", Detail: "超过三成的课都在同一间教室，那块黑板你比老师熟。"},
		{Icon: "cake", Name: "摸鱼日", Detail: "周二、周三、周四、周五整天没课，一周留出了一整段空闲。"},
	}
	for index, want := range expectedBadges {
		if report.Badges[index] != want {
			t.Errorf("badges[%d] = %+v，期望 %+v", index, report.Badges[index], want)
		}
	}

	// 关心话：最多两条贴身 + 恒追加「对自己好一点」。
	if len(report.Care) != 3 {
		t.Fatalf("care 数量 = %d，期望 3：%v", len(report.Care), report.Care)
	}
	if report.Care[0] != "早点睡：有早八那天就别熬太晚了，睡够了课才听得进去。" {
		t.Errorf("care[0] = %q", report.Care[0])
	}
	if report.Care[1] != "记得吃饭：两节课之间的空档，记得先去吃口热饭，饿着肚子很难集中精神。" {
		t.Errorf("care[1] = %q", report.Care[1])
	}
	if report.Care[2] != "对自己好一点：课表再满也只是一份日程。该睡就睡，该出门就出门，别把休息当成需要解释的事。" {
		t.Errorf("care[2] = %q", report.Care[2])
	}

	if report.BusiestDay != "周一" || report.LightestDay != "周二" {
		t.Errorf("峰谷日 = %q/%q，期望 周一/周二", report.BusiestDay, report.LightestDay)
	}
	if report.BusiestWeek != 1 || report.LightestWeek != 1 {
		t.Errorf("峰谷周 = %d/%d，期望 1/1（同分取靠前）", report.BusiestWeek, report.LightestWeek)
	}
	if len(report.EmptyWeekdays) != 4 || report.EmptyWeekdays[0] != "周二" {
		t.Errorf("emptyWeekdays = %v", report.EmptyWeekdays)
	}

	details := report.Details()
	if details.TeacherCount != 3 || details.TotalMinutes != 4860 || details.WeekCount != 12 {
		t.Errorf("details 计数不符：%+v", details)
	}
	if details.FavoriteRoom != "教三-201" || details.FavoriteRoomVisits != 48 {
		t.Errorf("favoriteRoom = %q/%d", details.FavoriteRoom, details.FavoriteRoomVisits)
	}
	if details.BuildingCount != 3 {
		t.Errorf("buildingCount = %d，期望 3", details.BuildingCount)
	}
	if details.EarliestStartText != "08:00" || details.LatestEndText != "15:35" || details.PeakSectionText != "第 3 节" {
		t.Errorf("时间聚合不符：%q/%q/%q", details.EarliestStartText, details.LatestEndText, details.PeakSectionText)
	}
	if details.MorningSessions != 72 || details.AfternoonSessions != 24 || details.NightSessions != 0 {
		t.Errorf("时段分布不符：%d/%d/%d", details.MorningSessions, details.AfternoonSessions, details.NightSessions)
	}
	if details.MaxGapMinutes != 155 || details.ChainTimes != 12 {
		t.Errorf("空窗/连堂次数不符：%d/%d", details.MaxGapMinutes, details.ChainTimes)
	}
	if len(details.WeeklyLoad) != 12 || details.WeeklyLoad[0].Sessions != 8 {
		t.Errorf("weeklyLoad 不符：%+v", details.WeeklyLoad)
	}
	if len(details.Categories) != 3 {
		t.Fatalf("categories 数量 = %d，期望 3", len(details.Categories))
	}
	if details.Categories[0].Name != "专业课" || details.Categories[1].Name != "体育" || details.Categories[2].Name != "思政" {
		t.Errorf("categories 顺序不符：%+v", details.Categories)
	}
}

// TestScoreCurve 验证 60 + round(total*40/18) 与文档里的 19 档映射表一致。
func TestScoreCurve(t *testing.T) {
	want := []int{60, 62, 64, 67, 69, 71, 73, 76, 78, 80, 82, 84, 87, 89, 91, 93, 96, 98, 100}
	for total, expected := range want {
		if got := scoreOf(total); got != expected {
			t.Errorf("scoreOf(%d) = %d，期望 %d", total, got, expected)
		}
	}
	grades := []struct {
		total      int
		grade      string
		gradeAlias string
	}{
		{0, "C", "养生局"},
		{4, "C", "养生局"},
		{5, "B", "正常难度"},
		{9, "B", "正常难度"},
		{10, "A", "高压模式"},
		{13, "A", "高压模式"},
		{14, "S", "极限模式"},
		{18, "S", "极限模式"},
	}
	for _, item := range grades {
		grade, alias := gradeOf(item.total)
		if grade != item.grade || alias != item.gradeAlias {
			t.Errorf("gradeOf(%d) = %q/%q，期望 %q/%q", item.total, grade, alias, item.grade, item.gradeAlias)
		}
	}
}

// TestChainAndEveningLevels 覆盖连堂 / 晚课两条阈值。
func TestChainAndEveningLevels(t *testing.T) {
	schedule := model.NewSchedule()
	schedule.Courses = []model.Course{
		{
			Title: "专业导论", Location: "教一-101",
			DayIndex: 0, StartSection: 1, SectionCount: 9, Weeks: []int{1},
		},
		{
			Title: "夜间课", Location: "教一-102",
			DayIndex: 1, StartSection: 11, SectionCount: 3, Weeks: weekRange(1, 8),
		},
	}
	report := Build(schedule, Options{})
	if got := metricByAxis(t, report, AxisChain).Level; got != 3 {
		t.Errorf("连堂 9 节 level = %d，期望 3", got)
	}
	if got := metricByAxis(t, report, AxisEvening).Level; got != 3 {
		t.Errorf("晚课 24 节 level = %d，期望 3", got)
	}
	if got := metricByAxis(t, report, AxisEvening).Value; got != "24" {
		t.Errorf("晚课 value = %q，期望 24", got)
	}
	if report.Details().NightSessions != 24 {
		t.Errorf("nightSessions = %d，期望 24", report.Details().NightSessions)
	}
}

// TestEmptyWeeksExpandToSemester 固定 CLI 模型约定：Weeks 为空 = 全学期。
func TestEmptyWeeksExpandToSemester(t *testing.T) {
	schedule := &model.Schedule{
		MaxWeek: 16,
		Courses: []model.Course{
			{
				Title: "高等数学", Location: "教三-201", Teacher: "刘老师",
				DayIndex: 0, StartSection: 1, SectionCount: 2,
			},
		},
	}
	report := Build(schedule, Options{})
	if report.TotalSessions != 32 {
		t.Errorf("totalSessions = %d，期望 32（2 节 × 16 周）", report.TotalSessions)
	}
	if report.Details().WeekCount != 16 || len(report.Details().WeeklyLoad) != 16 {
		t.Errorf("weekCount = %d，weeklyLoad = %d，期望 16", report.Details().WeekCount, len(report.Details().WeeklyLoad))
	}
	if got := metricByAxis(t, report, AxisEarly).Value; got != "16" {
		t.Errorf("早八 value = %q，期望 16", got)
	}
	if report.Details().TotalMinutes != 1520 {
		t.Errorf("totalMinutes = %d，期望 1520（95 分钟 × 16 周）", report.Details().TotalMinutes)
	}
	// 1520 分钟 = 25.333… 小时 → Dart totalHoursText 显示 25.3。
	if report.TotalHours != 25.3 {
		t.Errorf("totalHours = %v，期望 25.3", report.TotalHours)
	}
}

// TestKeywordCategory 逐个命中关键词表（顺序即优先级）。
func TestKeywordCategory(t *testing.T) {
	cases := []struct {
		title string
		want  string
	}{
		{"思想道德与法治", "思政"},
		{"军事理论", "思政"},
		{"大学物理实验", "实验实践"}, // 实验实践优先于数理基础
		{"高等数学", "数理基础"},
		{"大学英语", "外语"},
		{"羽毛球", "体育"},
		{"数据结构", "专业课"},
		{"", "专业课"},
	}
	for _, item := range cases {
		if got := keywordCategory(item.title); got != item.want {
			t.Errorf("keywordCategory(%q) = %q，期望 %q", item.title, got, item.want)
		}
	}
}

// TestCatalogPriority 验证映射库按课程号优先、查不到退回关键词规则。
func TestCatalogPriority(t *testing.T) {
	catalog := ParseCatalog([]byte(`{
		"version": 1,
		"categories": ["专业课", "实验实践", "数理基础", "外语", "思政", "体育", "通识素质"],
		"departments": {"马克思主义学院": 4, "体育部": 5},
		"courses": {"21420102": 0}
	}`))
	if catalog.IsEmpty() {
		t.Fatal("类别库不应为空")
	}
	if len(catalog.Categories()) != 7 {
		t.Fatalf("类别数量 = %d，期望 7", len(catalog.Categories()))
	}

	if got, ok := catalog.CategoryOfCode("21420102"); !ok || got != "专业课" {
		t.Errorf("CategoryOfCode(21420102) = %q/%v", got, ok)
	}
	if got, ok := catalog.CategoryOfCode(" 21420102 "); !ok || got != "专业课" {
		t.Errorf("CategoryOfCode 未 trim：%q/%v", got, ok)
	}
	if got, ok := catalog.CategoryOfDepartment(" 马克思主义学院 "); !ok || got != "思政" {
		t.Errorf("CategoryOfDepartment = %q/%v", got, ok)
	}
	if _, ok := catalog.CategoryOfCode(""); ok {
		t.Error("空课程号不应命中")
	}
	if _, ok := catalog.CategoryOfCode("99999999"); ok {
		t.Error("未收录课程号不应命中")
	}

	// 课名带「实验」，关键词会判成实验实践；但课程号在库里是专业课，以库为准。
	if got := categoryFor(catalog, model.Course{Title: "数据结构实验", CourseCode: "21420102"}); got != "专业课" {
		t.Errorf("映射库优先失败：%q", got)
	}
	// 课程号不在库里 → 退回关键词规则。
	if got := categoryFor(catalog, model.Course{Title: "高等数学", CourseCode: "11111111"}); got != "数理基础" {
		t.Errorf("关键词兜底失败：%q", got)
	}
	// 不传库 → 关键词规则。
	if got := categoryFor(nil, model.Course{Title: "羽毛球"}); got != "体育" {
		t.Errorf("无类别库兜底失败：%q", got)
	}

	// 结构异常：categories 非数组 / JSON 损坏 / 下标越界都应安全退化为空库。
	for _, raw := range []string{
		`{"categories": {}}`,
		`not-json`,
		`{"categories": ["专业课"], "courses": {"x": 9, "y": 1.5, "z": "abc"}}`,
	} {
		bad := ParseCatalog([]byte(raw))
		if bad == nil {
			t.Fatalf("ParseCatalog(%q) 返回 nil", raw)
		}
		if _, ok := bad.CategoryOfCode("x"); ok {
			t.Errorf("越界下标不应命中：%q", raw)
		}
	}
}

// TestLoadEmbeddedCatalog 验证内嵌的 cli/assets/course_categories.json 可解析。
func TestLoadEmbeddedCatalog(t *testing.T) {
	catalog := LoadCatalog()
	if catalog == nil || catalog.IsEmpty() {
		t.Fatal("内嵌类别库为空或加载失败")
	}
	categories := catalog.Categories()
	if len(categories) != 7 || categories[0] != "专业课" {
		t.Fatalf("类别表不符：%v", categories)
	}
	if got, ok := catalog.CategoryOfCode("00000001"); !ok || got != "思政" {
		t.Errorf("CategoryOfCode(00000001) = %q/%v，期望 思政", got, ok)
	}
	if got, ok := catalog.CategoryOfCode("00000002"); !ok || got != "通识素质" {
		t.Errorf("CategoryOfCode(00000002) = %q/%v，期望 通识素质", got, ok)
	}
}

// TestBuildUsesCatalog 验证 Build 会优先用映射库（通过 Details().Categories 观察）。
func TestBuildUsesCatalog(t *testing.T) {
	catalog := ParseCatalog([]byte(`{"categories": ["专业课", "实验实践"], "courses": {"21420102": 0}}`))
	makeSchedule := func() *model.Schedule {
		schedule := model.NewSchedule()
		schedule.Courses = []model.Course{{
			Title: "数据结构实验", CourseCode: "21420102",
			DayIndex: 0, StartSection: 1, SectionCount: 2, Weeks: []int{1},
		}}
		return schedule
	}

	withCatalog := Build(makeSchedule(), Options{Catalog: catalog})
	if got := withCatalog.Details().Categories[0].Name; got != "专业课" {
		t.Errorf("带类别库时分类 = %q，期望 专业课", got)
	}
	withoutCatalog := Build(makeSchedule(), Options{})
	if got := withoutCatalog.Details().Categories[0].Name; got != "实验实践" {
		t.Errorf("无类别库时分类 = %q，期望 实验实践", got)
	}
}

// TestTitleStableAndSafe：同一份课表两次算出同一个称号，且不用贬义标签。
func TestTitleStableAndSafe(t *testing.T) {
	schedule := model.NewSchedule()
	schedule.Courses = []model.Course{
		{Title: "高等数学", DayIndex: 0, StartSection: 1, SectionCount: 4, Weeks: weekRange(1, 6)},
		{Title: "线性代数", DayIndex: 2, StartSection: 6, SectionCount: 2, Weeks: weekRange(1, 6)},
	}
	first := Build(schedule, Options{})
	second := Build(schedule, Options{})
	if first.Title == "" || first.Title != second.Title {
		t.Errorf("称号不稳定：%q vs %q", first.Title, second.Title)
	}
	if first.Details().TitleNote == "" || first.Details().TitleNote != second.Details().TitleNote {
		t.Errorf("称号解释不稳定：%q vs %q", first.Details().TitleNote, second.Details().TitleNote)
	}
	blocked := []string{"学渣", "废物", "社畜", "垃圾", "蠢", "懒虫", "流浪汉"}
	for _, word := range blocked {
		if strings.Contains(first.Title, word) {
			t.Errorf("称号「%s」含贬义词「%s」", first.Title, word)
		}
	}
}

// TestFormatFixedHalfAway 验证 Dart toStringAsFixed 的「半值远离零」。
func TestFormatFixedHalfAway(t *testing.T) {
	cases := []struct {
		num      int64
		den      int64
		decimals int
		want     string
	}{
		{285, 60, 1, "4.8"}, // 4.75 → 4.8（半值远离零）
		{95, 60, 1, "1.6"},  // 1.5833
		{0, 60, 1, "0.0"},
		{1, 2, 0, "1"}, // 0.5 → 1
		{5, 2, 0, "3"}, // 2.5 → 3
		{1, 3, 0, "0"},
		{2, 3, 1, "0.7"},
		{-1, 2, 0, "-1"}, // -0.5 → -1
		{810, 60, 1, "13.5"},
		{6000, 60, 0, "100"},
	}
	for _, item := range cases {
		if got := formatFixed(item.num, item.den, item.decimals); got != item.want {
			t.Errorf("formatFixed(%d, %d, %d) = %q，期望 %q", item.num, item.den, item.decimals, got, item.want)
		}
	}
	if got := roundHalfAwayDiv(-3, 2); got != -2 {
		t.Errorf("roundHalfAwayDiv(-3, 2) = %d，期望 -2", got)
	}

	stars := []int{0, 2, 3, 5}
	for level, want := range stars {
		if got := starsOf(level); got != want {
			t.Errorf("starsOf(%d) = %d，期望 %d", level, got, want)
		}
	}
}

// TestBadgeFallbacks 覆盖「平平无奇 + 节奏平稳」两个兜底徽章。
func TestBadgeFallbacks(t *testing.T) {
	schedule := model.NewSchedule()
	// 周一到周五每天一门（地点各不相同，避开跨楼与钉子户），周六一门；
	// 周一有 1 次早八（避开「早八绝缘」），周末只有 2 节（避开「周末无休」）。
	locations := []string{"教一-101", "教一-102", "教一-103", "教一-104", "教一-105"}
	for day := 0; day < 5; day++ {
		startSection := 2
		if day == 0 {
			startSection = 1
		}
		schedule.Courses = append(schedule.Courses, model.Course{
			Title: "课程" + string(rune('A'+day)), Location: locations[day],
			DayIndex: day, StartSection: startSection, SectionCount: 2, Weeks: []int{1},
		})
	}
	schedule.Courses = append(schedule.Courses, model.Course{
		Title: "周末选修", Location: "教二-201",
		DayIndex: 5, StartSection: 2, SectionCount: 2, Weeks: []int{1},
	})
	report := Build(schedule, Options{})
	if len(report.Badges) != 2 {
		t.Fatalf("badges = %+v，期望两枚兜底徽章", report.Badges)
	}
	if report.Badges[0] != (Badge{Icon: "cake", Name: "平平无奇", Detail: "6 门课、12 节课，没有哪一项特别极端。"}) {
		t.Errorf("badges[0] = %+v", report.Badges[0])
	}
	if report.Badges[1] != (Badge{Icon: "seat", Name: "节奏平稳", Detail: "各项指标都在正常区间，身体和作息都还撑得住。"}) {
		t.Errorf("badges[1] = %+v", report.Badges[1])
	}
	if len(report.Care) != 2 || !strings.Contains(report.Care[0], "不用每节都听懂") {
		t.Errorf("care = %v，期望兜底一条 + 对自己好一点", report.Care)
	}
}

// TestReportJSONContract 锁定 CLI 的 JSON 契约：字段名与顺序之外的字段都不许多。
func TestReportJSONContract(t *testing.T) {
	schedule := model.NewSchedule()
	schedule.Courses = []model.Course{
		{Title: "高等数学", Location: "教三-201", DayIndex: 0, StartSection: 1, SectionCount: 2, Weeks: weekRange(1, 3)},
	}
	payload, err := json.Marshal(Build(schedule, Options{}))
	if err != nil {
		t.Fatalf("JSON 序列化失败：%v", err)
	}
	var decoded map[string]any
	if err := json.Unmarshal(payload, &decoded); err != nil {
		t.Fatalf("JSON 反序列化失败：%v", err)
	}

	expectedKeys := []string{
		"schema", "rulesVersion", "metrics", "totalLevel", "score", "grade", "gradeAlias",
		"title", "comment", "badges", "facts", "care", "totalSessions", "courseCount",
		"totalHours", "busiestWeek", "lightestWeek", "busiestDay", "lightestDay", "emptyWeekdays",
	}
	for _, key := range expectedKeys {
		if _, ok := decoded[key]; !ok {
			t.Errorf("JSON 缺少字段 %q：%s", key, payload)
		}
	}
	if len(decoded) != len(expectedKeys) {
		t.Errorf("JSON 字段数量 = %d，期望 %d：%s", len(decoded), len(expectedKeys), payload)
	}

	assertJSONKeys(t, payload, "metrics", []string{"axis", "label", "value", "unit", "level", "stars", "head", "detail"})
	assertJSONKeys(t, payload, "badges", []string{"icon", "name", "detail"})
	assertJSONKeys(t, payload, "facts", []string{"label", "value", "note"})
}

func assertJSONKeys(t *testing.T, payload []byte, field string, expected []string) {
	t.Helper()
	var decoded map[string]any
	if err := json.Unmarshal(payload, &decoded); err != nil {
		t.Fatalf("JSON 反序列化失败：%v", err)
	}
	items, ok := decoded[field].([]any)
	if !ok || len(items) == 0 {
		t.Fatalf("JSON 字段 %q 不是非空数组：%s", field, payload)
	}
	first, ok := items[0].(map[string]any)
	if !ok {
		t.Fatalf("JSON 字段 %q 的元素不是对象", field)
	}
	if len(first) != len(expected) {
		t.Errorf("%s[0] 字段数量 = %d，期望 %d", field, len(first), len(expected))
	}
	for _, key := range expected {
		if _, ok := first[key]; !ok {
			t.Errorf("%s[0] 缺少字段 %q", field, key)
		}
	}
}

// TestBuildingOf 验证地点前缀 → 楼栋的三种规则。
func TestBuildingOf(t *testing.T) {
	cases := []struct {
		room string
		want string
	}{
		{"教三-201", "教三"},
		{"教三－201", "教三"},
		{"教三—201", "教三"},
		{"第四教学楼402", "第四教学楼"},
		{"第四教学楼-101", "第四教学楼"},
		{"体育馆", "体育馆"},
		{"A101", "A101"},
	}
	for _, item := range cases {
		if got := buildingOf(item.room); got != item.want {
			t.Errorf("buildingOf(%q) = %q，期望 %q", item.room, got, item.want)
		}
	}
}
