package report

import "fmt"

// buildBadges 满足条件才出现的徽章，顺序即展示顺序，最后最多保留 6 枚。
//
// 与 Dart _buildBadges 逐条对齐，包括两个兜底项（平平无奇 / 节奏平稳）。
func (b *builder) buildBadges(level int) []Badge {
	badges := make([]Badge, 0, 6)
	if b.earlySessions > 20 {
		badges = append(badges, Badge{
			Icon:   "alarm",
			Name:   "早起冠军",
			Detail: fmt.Sprintf("整学期 %d 次早八，闹钟比室友先醒。", b.earlySessions),
		})
	} else if b.earlySessions == 0 {
		badges = append(badges, Badge{
			Icon:   "cake",
			Name:   "早八绝缘",
			Detail: "一次早八都没有，宿舍的床可以放心了。",
		})
	}
	if b.maxChain >= 9 {
		badges = append(badges, Badge{
			Icon:   "bolt",
			Name:   "连堂不倒",
			Detail: fmt.Sprintf("最长 %d 节连着上，中间去趟洗手间都要掐表。", b.maxChain),
		})
	}
	if b.crossBuilding >= 15 {
		badges = append(badges, Badge{
			Icon:   "stairs",
			Name:   "跨楼竞走",
			Detail: fmt.Sprintf("%d 次换楼，课间不是休息，是赶场。", b.crossBuilding),
		})
	}
	if b.weekendSessions > 16 {
		badges = append(badges, Badge{
			Icon:   "calendar",
			Name:   "周末无休",
			Detail: fmt.Sprintf("周末还有 %d 节课，双休基本只存在于日历上。", b.weekendSessions),
		})
	} else if b.weekendSessions == 0 {
		badges = append(badges, Badge{
			Icon:   "cake",
			Name:   "双休完整",
			Detail: "周末一节课没有，这点已经赢过不少专业。",
		})
	}
	if b.eveningSessions > 20 {
		badges = append(badges, Badge{
			Icon:   "moon",
			Name:   "夜间常驻",
			Detail: fmt.Sprintf("%d 节晚课，天黑之后还在教学楼里待着。", b.eveningSessions),
		})
	}
	if b.gapCount > 20 {
		badges = append(badges, Badge{
			Icon:   "coffee",
			Name:   "自习室游牧",
			Detail: fmt.Sprintf("%d 次两小时以上的空档，图书馆座位快认你当熟人了。", b.gapCount),
		})
	}
	if b.favoriteShare >= 0.35 {
		badges = append(badges, Badge{
			Icon:   "seat",
			Name:   "教室钉子户",
			Detail: "超过三成的课都在同一间教室，那块黑板你比老师熟。",
		})
	}
	if len(b.emptyWeekdays) > 0 && b.activeDayCount <= 5 {
		badges = append(badges, Badge{
			Icon:   "cake",
			Name:   "摸鱼日",
			Detail: fmt.Sprintf("%s整天没课，一周留出了一整段空闲。", joinWeekdays(b.emptyWeekdays)),
		})
	}
	if b.activeDayCount >= 7 {
		badges = append(badges, Badge{
			Icon:   "calendar",
			Name:   "七天全勤",
			Detail: "周一到周日全都有课，日历上找不出一条缝。",
		})
	}
	if level >= 14 {
		badges = append(badges, Badge{
			Icon:   "sword",
			Name:   "硬核课表",
			Detail: fmt.Sprintf("六维合计 %d/18，这份课表值得单独存个档。", level),
		})
	}

	if len(badges) == 0 {
		badges = append(badges, Badge{
			Icon:   "cake",
			Name:   "平平无奇",
			Detail: fmt.Sprintf("%d 门课、%d 节课，没有哪一项特别极端。", b.courseCount, b.totalSessions),
		})
	}
	if len(badges) < 2 {
		badges = append(badges, Badge{
			Icon:   "seat",
			Name:   "节奏平稳",
			Detail: "各项指标都在正常区间，身体和作息都还撑得住。",
		})
	}
	if len(badges) > 6 {
		badges = badges[:6]
	}
	return badges
}

// buildFacts 是四条「把课表换算成人能懂的量」的数字冷知识。
//
// 所有小数都用 formatFixed 做「半值远离零」，对齐 Dart toStringAsFixed。
func (b *builder) buildFacts() []Fact {
	weekCount := weekCountOf(b.observedMaxWeek)

	// hours = totalMinutes / 60；Dart 里 hours >= 100 时不再保留小数。
	hoursDecimals := 1
	if b.totalMinutes >= 100*60 {
		hoursDecimals = 0
	}
	hoursValue := formatFixed(int64(b.totalMinutes), 60, hoursDecimals)
	// workdays = hours / 8 = totalMinutes / 480，保留一位小数。
	workdays := formatFixed(int64(b.totalMinutes), 480, 1)
	// movies = totalMinutes / 150，四舍五入到整数。
	movies := formatFixed(int64(b.totalMinutes), 150, 0)
	// commuteMinutes = crossBuilding * 8，换算成小时保留一位小数。
	commute := formatFixed(int64(b.crossBuilding)*8, 60, 1)
	// 一周可用格子按 7 天 × 13 节算，占满就是「没有一秒钟空闲」。
	capacity := int64(weekCount) * 7 * 13
	occupancy := formatFixed(int64(b.totalSessions)*100, capacity, 0)

	return []Fact{
		{
			Label: "总学时",
			Value: hoursValue + " 小时",
			Note:  "约等于 " + workdays + " 个 8 小时工作日",
		},
		{
			Label: "相当于",
			Value: movies + " 部电影",
			Note:  "按每部 2.5 小时折算",
		},
		{
			Label: "路上",
			Value: commute + " 小时",
			Note:  fmt.Sprintf("跨楼 %d 次，按每次步行 8 分钟估算", b.crossBuilding),
		},
		{
			Label: "课表占用",
			Value: occupancy + "%",
			Note:  fmt.Sprintf("%d 周 × 7 天 × 13 节的格子里，你填了 %d 格", weekCount, b.totalSessions),
		},
	}
}

// buildCare 是结尾的几句话：不是建议，只说保重。
//
// 最多留两条贴身的，剩下的位置给收尾那句；「对自己好一点」恒定追加。
// 为了塞进 Report.Care 的字符串契约，每一项拼成「标题：正文」。
func (b *builder) buildCare() []string {
	care := make([]string, 0, 3)
	if b.earlySessions >= 10 {
		care = append(care, careLine("早点睡", "有早八那天就别熬太晚了，睡够了课才听得进去。"))
	}
	if b.maxChain >= 7 || b.gapCount >= 9 {
		care = append(care, careLine("记得吃饭", "两节课之间的空档，记得先去吃口热饭，饿着肚子很难集中精神。"))
	}
	if b.eveningSessions >= 9 {
		care = append(care, careLine("给自己收个尾", "晚课上完，回去路上放首歌，让一天有个收尾的样子。"))
	}
	if b.weekendSessions >= 7 {
		care = append(care, careLine("周末别排太满", "剩下的那天就睡到自然醒，作业可以晚点再说。"))
	}
	// 最多留两条贴身的，剩下的位置给收尾那句，避免整页都在说教。
	if len(care) > 2 {
		care = care[:2]
	}
	if len(care) == 0 {
		care = append(care, careLine("不用每节都听懂", "有些课一时没听进去很正常，考前慢慢补回来就行，别把耐心也一起耗光了。"))
	}
	care = append(care, careLine("对自己好一点", "课表再满也只是一份日程。该睡就睡，该出门就出门，别把休息当成需要解释的事。"))
	return care
}

// careLine 把标题与正文拼成一行（CLI 文本输出用）。
func careLine(title, body string) string {
	return title + "：" + body
}
