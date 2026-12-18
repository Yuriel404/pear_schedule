package report

import (
	"fmt"
	"sort"
	"strings"
)

// titleRef 是称号候选（标题 + 一句话解释）。
//
// 解释文字（note）不进 Report JSON 契约，但 Dart 会显示在称号下方，这里原样
// 保留并通过 Details().TitleNote 暴露，避免为了契约把文案丢掉。
type titleRef struct {
	title string
	note  string
}

// 称号池：按「维度 × 档位」分三档，全部是自嘲口径，不指向具体的人，
// 也不使用「学渣 / 废物 / 社畜」这类贬义标签——报告会被截图转发。
var (
	severeTitles = map[string][]titleRef{
		AxisEarly: {
			{title: "早八常驻", note: "七点前响起的闹钟，成了这学期的固定背景音。"},
			{title: "晨光首批观众", note: "别人还在赖床，你已经在教学楼门口吹风了。"},
			{title: "六点半闹钟人", note: "起床时间跟日出同步，天刚亮就得出发。"},
			{title: "被窝告别大师", note: "每天早上都要和被窝告别一次，流程已经很熟。"},
		},
		AxisChain: {
			{title: "教室常驻嘉宾", note: "一口气连上好几节，教室里的椅子都快认识你了。"},
			{title: "稳坐钓鱼台", note: "连堂坐得稳，下课站起来才发现腿有点麻。"},
			{title: "半日马拉松", note: "从早坐到午饭点，中途只和饮水机打过照面。"},
			{title: "连坐耐力王", note: "把一整个上午填满，全靠一口气撑着。"},
		},
		AxisCross: {
			{title: "校园竞走选手", note: "课间不是在休息，是在不同教学楼之间赶场。"},
			{title: "移动自习包", note: "每次换教室都像搬家，书包越背越精简。"},
			{title: "步数榜常客", note: "不用刻意凑步数，课表已经帮你把指标排满了。"},
			{title: "十分钟转场人", note: "十分钟内从这头走到那头，哪条近路最好走心里门儿清。"},
		},
		AxisWeekend: {
			{title: "周末失踪人口", note: "别人的双休在朋友圈，你的双休在教学楼。"},
			{title: "七日连续剧", note: "周一到周日排得满满当当，日历上找不出完整周末。"},
			{title: "周末加班生", note: "别人周末睡懒觉，你还在按闹钟出门上课。"},
		},
		AxisEvening: {
			{title: "夜间常驻", note: "天黑之后还得继续上课，晚饭经常在路上解决。"},
			{title: "九点后散场", note: "别人回宿舍休息的时段，你才刚把书合上。"},
			{title: "路灯老熟人", note: "晚课上完再坐一会儿，回宿舍那条路的路灯都认得你。"},
		},
		AxisGap: {
			{title: "自习室游牧民", note: "一天被切出好几段空档，哪里有空座就去哪里落脚。"},
			{title: "找座专业户", note: "两节课之间空出两小时，找个能坐的地方成了日常。"},
			{title: "三段式作息", note: "上午一段、下午一段、晚上一段，中间全靠自习填满。"},
		},
	}

	mildTitles = map[string][]titleRef{
		AxisEarly: {
			{title: "早起适应中", note: "早八不算少，但还没到天天崩溃的程度。"},
			{title: "八点档常客", note: "八点的教室很熟，八点前的早饭窗口更熟。"},
		},
		AxisChain: {
			{title: "连堂抗压手", note: "偶尔连上几节，咬咬牙也能扛过去。"},
			{title: "双节拍选手", note: "两节连上是常态，节奏还算稳得住。"},
		},
		AxisCross: {
			{title: "跨楼常客", note: "换楼次数不算多，但每次都得留出走路时间。"},
			{title: "十分钟小跑手", note: "偶尔需要加快脚步，多数时候还来得及。"},
		},
		AxisWeekend: {
			{title: "周末半日生", note: "周末偶尔被占去一截，休息得掐着点安排。"},
			{title: "单休体验官", note: "周六还能喘口气，周日就不一定了。"},
		},
		AxisEvening: {
			{title: "晚课常客", note: "有几节晚课，晚上回宿舍的时间往后挪了挪。"},
			{title: "傍晚出门人", note: "天快黑的时候背起书包去上课，已经习惯了。"},
		},
		AxisGap: {
			{title: "碎片时间打理人", note: "长空档不少，慢慢学会了怎么把零碎时间用起来。"},
			{title: "空档慢行者", note: "两小时的空档，够不紧不慢地喝杯东西、走回教室。"},
		},
	}

	lightTitles = map[string][]titleRef{
		AxisEarly:   {{title: "偶尔早起", note: "偶尔一两次早八，还能接受。"}},
		AxisChain:   {{title: "分段上课人", note: "连堂不多，课间还能喘口气。"}},
		AxisCross:   {{title: "就近上课派", note: "大多数课都在同一片区域，不用怎么来回跑。"}},
		AxisWeekend: {{title: "周末偶遇课", note: "周末偶尔有一节课，上完也就过去了。"}},
		AxisEvening: {{title: "偶尔夜行", note: "零星几节晚课，不怎么打乱作息。"}},
		AxisGap:     {{title: "偶有空档", note: "空档不算多，时间挺好安排。"}},
	}
)

// titleContext 是挑称号需要的全部输入（对应 Dart _pickTitle 的具名参数）。
type titleContext struct {
	ranked          []Metric
	totalSessions   int
	courseCount     int
	earlySessions   int
	eveningSessions int
	weekendSessions int
	gapCount        int
	activeDayCount  int
	emptyWeekdays   []string
	favoriteShare   float64
	buildingCount   int
	teacherCount    int
	level           int
}

// titleCandidate 是一个带权重的称号候选。
type titleCandidate struct {
	weight int
	title  string
	note   string
}

// pickTitle 按「特殊条件 > 重度维度 > 中度 > 轻度」挑称号。
//
// 权重写成常量而不是「先判断谁」，是为了让条件可以叠加：一份既七天全勤又
// 跨楼 30 次的课表，会拿到最具体的那个称号。同权重时按加入顺序取胜（稳定
// 排序），所以同一份课表永远同一个称号。
func pickTitle(context titleContext) (string, string) {
	// 种子由课表本身决定，换一份课表才换说法。
	seed := context.totalSessions +
		context.courseCount*17 +
		context.earlySessions*7 +
		context.weekendSessions*13 +
		context.gapCount*5

	candidates := make([]titleCandidate, 0, len(context.ranked)+12)
	for _, metric := range context.ranked {
		if metric.Level == 0 {
			continue
		}
		var pool []titleRef
		switch {
		case metric.Level >= 3:
			pool = severeTitles[metric.Axis]
		case metric.Level == 2:
			pool = mildTitles[metric.Axis]
		default:
			pool = lightTitles[metric.Axis]
		}
		if len(pool) == 0 {
			continue
		}
		picked := pick(pool, seed+axisIndexOf(metric.Axis))
		candidates = append(candidates, titleCandidate{
			weight: metric.Level * 10,
			title:  picked.title,
			note:   picked.note,
		})
	}

	if context.level >= 14 {
		candidates = append(candidates, titleCandidate{
			weight: 34,
			title:  "硬核通关人",
			note:   fmt.Sprintf("六维合计 %d/18，这份课表本身就是个小成就。", context.level),
		})
	}
	if context.activeDayCount >= 7 {
		candidates = append(candidates, titleCandidate{
			weight: 33,
			title:  "七日全勤生",
			note:   "周一到周日天天有课，一周里找不出完整的一天空白。",
		})
	}
	if context.buildingCount >= 5 {
		candidates = append(candidates, titleCandidate{
			weight: 32,
			title:  "多楼打卡王",
			note:   fmt.Sprintf("%d 栋教学楼都有你的课，校园里跑得挺开。", context.buildingCount),
		})
	}
	if context.favoriteShare >= 0.4 {
		candidates = append(candidates, titleCandidate{
			weight: 31,
			title:  "教室钉子户",
			note:   "超过四成的课都在同一间教室，那块黑板你比老师还熟。",
		})
	}
	if len(context.emptyWeekdays) >= 2 {
		candidates = append(candidates, titleCandidate{
			weight: 29,
			title:  "半周休选手",
			note:   fmt.Sprintf("%s整天没课，一周平白多出几块整段空闲。", joinWeekdays(context.emptyWeekdays)),
		})
	}
	if context.earlySessions == 0 && context.totalSessions >= 40 {
		candidates = append(candidates, titleCandidate{
			weight: 26,
			title:  "早八绝缘体",
			note:   "整学期没有一次早八，属于很难得的排法。",
		})
	}
	if context.weekendSessions == 0 && context.totalSessions >= 40 {
		candidates = append(candidates, titleCandidate{
			weight: 25,
			title:  "双休守门员",
			note:   "周末一节课都没有，完整的两天归你自己。",
		})
	}
	if context.totalSessions >= 180 {
		candidates = append(candidates, titleCandidate{
			weight: 24,
			title:  "满格课表人",
			note:   fmt.Sprintf("一学期 %d 节课，课表格子几乎被填满了。", context.totalSessions),
		})
	}
	if context.teacherCount >= 10 {
		candidates = append(candidates, titleCandidate{
			weight: 23,
			title:  "认脸挑战者",
			note:   fmt.Sprintf("%d 位老师轮流给你上课，光记名字和长相就得花一阵工夫。", context.teacherCount),
		})
	}
	if context.totalSessions <= 40 && context.totalSessions > 0 {
		candidates = append(candidates, titleCandidate{
			weight: 22,
			title:  "宽松课代表",
			note:   fmt.Sprintf("一学期只有 %d 节课，自由时间多得让人羡慕。", context.totalSessions),
		})
	}
	if context.eveningSessions == 0 {
		candidates = append(candidates, titleCandidate{
			weight: 14,
			title:  "日落收工派",
			note:   "一节晚课都没有，天黑之后的时间全归自己。",
		})
	}
	if context.gapCount == 0 && context.totalSessions > 0 {
		candidates = append(candidates, titleCandidate{
			weight: 12,
			title:  "无缝衔接人",
			note:   "课与课基本连在一起，没有大段干等的时间。",
		})
	}

	if len(candidates) == 0 {
		return "节奏平稳人", "六项都在正常区间，作息和精力都还撑得住。"
	}
	// 同权重时保持候选加入顺序（轴序 + 特殊条件声明顺序）。
	sortCandidatesStable(candidates)
	return candidates[0].title, candidates[0].note
}

// pick 从一个池子里稳定地挑一个：同一份课表永远同一个称号。
func pick(items []titleRef, seed int) titleRef {
	index := seed % len(items)
	if index < 0 {
		index = -index
	}
	return items[index]
}

// joinWeekdays 用顿号拼接星期名（与 Dart 的 join('、') 一致）。
func joinWeekdays(days []string) string {
	return strings.Join(days, "、")
}

// sortCandidatesStable 按权重降序稳定排序（同权重保持加入顺序）。
func sortCandidatesStable(candidates []titleCandidate) {
	sort.SliceStable(candidates, func(i, j int) bool { return candidates[i].weight > candidates[j].weight })
}
