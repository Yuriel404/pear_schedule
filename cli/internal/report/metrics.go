package report

import (
	"fmt"
	"strconv"
)

// starsOf 把 0–3 档折算成 0–5 星：1→2、2→3、3→5。
func starsOf(level int) int {
	return int(roundHalfAwayDiv(int64(level)*5, 3))
}

// buildMetrics 生成六维指标，顺序即 Dart 的 metrics 顺序。
func buildMetrics(b *builder, levels [6]int) []Metric {
	return []Metric{
		{
			Axis:   AxisEarly,
			Label:  "早八",
			Value:  strconv.Itoa(b.earlySessions),
			Unit:   "次",
			Level:  levels[0],
			Stars:  starsOf(levels[0]),
			Head:   fmt.Sprintf("早八 %d 次", b.earlySessions),
			Detail: earlyDetail(levels[0], b.earlySessions),
		},
		{
			Axis:   AxisChain,
			Label:  "连堂",
			Value:  strconv.Itoa(b.maxChain),
			Unit:   "节",
			Level:  levels[1],
			Stars:  starsOf(levels[1]),
			Head:   fmt.Sprintf("最长连堂 %d 节", b.maxChain),
			Detail: chainDetail(levels[1], b.maxChain, b.chainTimes),
		},
		{
			Axis:   AxisCross,
			Label:  "跨楼",
			Value:  strconv.Itoa(b.crossBuilding),
			Unit:   "次",
			Level:  levels[2],
			Stars:  starsOf(levels[2]),
			Head:   fmt.Sprintf("跨楼 %d 次", b.crossBuilding),
			Detail: crossDetail(levels[2], b.crossBuilding),
		},
		{
			Axis:   AxisWeekend,
			Label:  "周末课",
			Value:  strconv.Itoa(b.weekendSessions),
			Unit:   "节",
			Level:  levels[3],
			Stars:  starsOf(levels[3]),
			Head:   fmt.Sprintf("周末 %d 节课", b.weekendSessions),
			Detail: weekendDetail(levels[3], b.weekendSessions),
		},
		{
			Axis:   AxisEvening,
			Label:  "晚课",
			Value:  strconv.Itoa(b.eveningSessions),
			Unit:   "节",
			Level:  levels[4],
			Stars:  starsOf(levels[4]),
			Head:   fmt.Sprintf("晚课 %d 节", b.eveningSessions),
			Detail: eveningDetail(levels[4], b.eveningSessions),
		},
		{
			Axis:   AxisGap,
			Label:  "空窗",
			Value:  strconv.Itoa(b.gapCount),
			Unit:   "次",
			Level:  levels[5],
			Stars:  starsOf(levels[5]),
			Head:   fmt.Sprintf("长空窗 %d 次", b.gapCount),
			Detail: gapDetail(levels[5], b.gapCount, b.maxGapMinutes),
		},
	}
}

// 每一维的四档文案，原文照抄 Dart（改文案时以 App 那份为准）。
func earlyDetail(level, count int) string {
	switch level {
	case 3:
		return fmt.Sprintf("早八 %d 次，半个学期都在和七点的闹钟较劲。", count)
	case 2:
		return fmt.Sprintf("早八 %d 次，作息基本被早课接管了。", count)
	case 1:
		return "偶尔几节早八，作息还算正常。"
	default:
		return "一次早八都没有，这学期睡得很踏实。"
	}
}

func chainDetail(level, chain, times int) string {
	switch level {
	case 3:
		return fmt.Sprintf("最长连堂 %d 节，半天基本都在教室里坐着。", chain)
	case 2:
		return fmt.Sprintf("单日最长 %d 节，三节起步的排法出现了 %d 次。", chain, times)
	case 1:
		return "连上的课不多，节奏还算舒缓。"
	default:
		return "没有长连堂，课间足够慢慢走去买杯水。"
	}
}

func crossDetail(level, count int) string {
	switch level {
	case 3:
		return fmt.Sprintf("换楼 %d 次，课间基本都在赶路。", count)
	case 2:
		return fmt.Sprintf("换楼 %d 次，楼与楼之间的路得算进时间里。", count)
	case 1:
		return "偶尔换楼，走两步就到了。"
	default:
		return "几乎不用换楼，省下不少赶路时间。"
	}
}

func weekendDetail(level, count int) string {
	switch level {
	case 3:
		return fmt.Sprintf("周末还有 %d 节课，双休成了稀有词。", count)
	case 2:
		return fmt.Sprintf("周末 %d 节课，休息日得按课表分段过。", count)
	case 1:
		return "偶尔一节周末课，上完也就过去了。"
	default:
		return "周末完全没课，两天完整归自己。"
	}
}

func eveningDetail(level, count int) string {
	switch level {
	case 3:
		return fmt.Sprintf("晚课 %d 节，天黑之后才是下半场的开始。", count)
	case 2:
		return fmt.Sprintf("晚课 %d 节，晚上九点后才算真正散场。", count)
	case 1:
		return "零星几节晚课，不太影响作息。"
	default:
		return "没有晚课，晚上时间完整属于自己。"
	}
}

func gapDetail(level, count, maxGap int) string {
	longest := fmt.Sprintf("%d 分钟", maxGap)
	if maxGap >= 120 {
		longest = fmt.Sprintf("%d 小时", maxGap/60)
	}
	switch level {
	case 3:
		return fmt.Sprintf("两小时以上的空档 %d 次，最长 %s，一天被切得比较碎。", count, longest)
	case 2:
		return fmt.Sprintf("长空档 %d 次，最长 %s，刚好够在附近自习室坐一会儿。", count, longest)
	case 1:
		return "偶尔有长空档，时间还好安排。"
	default:
		return "课与课衔接得挺紧凑，没有大段干等的时间。"
	}
}
