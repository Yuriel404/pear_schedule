package parse

import (
	"fmt"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"

	"njust-cli/internal/model"
	"njust-cli/internal/week"
)

// ParseSemesterOptions 解析教务页面里的学期下拉框。
func ParseSemesterOptions(page []byte) ([]model.Term, string, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, "", err
	}
	var sel *html.Node
	EachNode(doc, func(n *html.Node) {
		if sel == nil && n.Type == html.ElementNode && n.Data == "select" && Attr(n, "name") == "xnxq01id" {
			sel = n
		}
	})
	if sel == nil {
		return nil, "", fmt.Errorf("页面里没有学期选择框 select[name=xnxq01id]")
	}
	var withValue, withoutValue []model.Term
	var current string
	EachNode(sel, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "option" {
			return
		}
		value := strings.TrimSpace(Attr(n, "value"))
		text := strings.TrimSpace(Text(n))
		if text == "" && value == "" {
			return
		}
		selected := false
		if v, ok := lookupAttr(n, "selected"); ok && strings.ToLower(v) != "false" {
			selected = true
		}
		term := model.Term{ID: value, Name: text, Current: selected}
		if value == "" {
			term.ID = text
			withoutValue = append(withoutValue, term)
			return
		}
		withValue = append(withValue, term)
		if selected && current == "" {
			current = value
		}
	})
	terms := withValue
	if len(terms) == 0 {
		terms = withoutValue
		for i := range terms {
			if terms[i].Current {
				current = terms[i].ID
			}
		}
		if current == "" && len(terms) > 0 {
			current = terms[0].ID
		}
	}
	if len(terms) == 0 {
		return nil, "", fmt.Errorf("学期下拉框为空")
	}
	return terms, current, nil
}

var examTimeRe = regexp.MustCompile(`(\d{4})\s*[-—/]\s*(\d{1,2})\s*[-—/]\s*(\d{1,2})\s*(\d{1,2}):(\d{2})\s*[~～\-—]\s*(\d{1,2}):(\d{2})`)
var examDateOnlyRe = regexp.MustCompile(`(\d{4})\s*[-—/]\s*(\d{1,2})\s*[-—/]\s*(\d{1,2})`)

var timeNormalizer = strings.NewReplacer("：", ":", "～", "~", "—", "-", "－", "-", "–", "-")

// ParseExamTime 解析考试时间文本（如 2026-01-12 09:00~11:00）。
func ParseExamTime(raw string) (date string, startMin, endMin *int, ok bool) {
	s := timeNormalizer.Replace(strings.TrimSpace(raw))
	if m := examTimeRe.FindStringSubmatch(s); m != nil {
		y, _ := strconv.Atoi(m[1])
		mo, _ := strconv.Atoi(m[2])
		d, _ := strconv.Atoi(m[3])
		sh, _ := strconv.Atoi(m[4])
		sm, _ := strconv.Atoi(m[5])
		eh, _ := strconv.Atoi(m[6])
		em, _ := strconv.Atoi(m[7])
		start := sh*60 + sm
		end := eh*60 + em
		if end <= start {
			end += 24 * 60
		}
		return fmt.Sprintf("%04d-%02d-%02d", y, mo, d), &start, &end, true
	}
	if m := examDateOnlyRe.FindStringSubmatch(s); m != nil {
		y, _ := strconv.Atoi(m[1])
		mo, _ := strconv.Atoi(m[2])
		d, _ := strconv.Atoi(m[3])
		start, end := 0, 24*60-1
		return fmt.Sprintf("%04d-%02d-%02d", y, mo, d), &start, &end, true
	}
	return "", nil, nil, false
}

// ParseExamsHTML 解析考试安排页 #dataList。
func ParseExamsHTML(page []byte, term string) ([]model.Exam, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, err
	}
	table := ByID(doc, "dataList")
	if table == nil {
		return nil, fmt.Errorf("考试页面里没有 #dataList（可能未登录或改版）")
	}
	rows := TableRows(table)
	var exams []model.Exam
	for idx, row := range rows {
		if idx == 0 {
			continue
		}
		cells := RowCells(row)
		if len(cells) < 7 {
			continue
		}
		texts := make([]string, len(cells))
		for i, c := range cells {
			texts[i] = strings.TrimSpace(Text(c))
		}
		courseCode := texts[2]
		course := texts[3]
		if course == "" {
			continue
		}
		exam := model.Exam{
			Term: term, Course: course, CourseCode: courseCode,
			TimeText: timeNormalizer.Replace(texts[4]),
			Location: texts[5],
			Seat:     texts[6],
		}
		if date, start, end, ok := ParseExamTime(texts[4]); ok {
			exam.Date = date
			exam.StartMin = start
			exam.EndMin = end
		}
		exams = append(exams, exam)
	}
	sort.SliceStable(exams, func(i, j int) bool {
		if exams[i].Date != exams[j].Date {
			return exams[i].Date < exams[j].Date
		}
		si, sj := 0, 0
		if exams[i].StartMin != nil {
			si = *exams[i].StartMin
		}
		if exams[j].StartMin != nil {
			sj = *exams[j].StartMin
		}
		if si != sj {
			return si < sj
		}
		return exams[i].Course < exams[j].Course
	})
	return exams, nil
}

var courseCodeRe = regexp.MustCompile(`[A-Za-z0-9]{4,}`)

// ParseScoresHTML 解析本科成绩页 #dataList。
func ParseScoresHTML(page []byte) ([]model.Score, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, err
	}
	table := ByID(doc, "dataList")
	if table == nil {
		return nil, fmt.Errorf("成绩页面里没有 #dataList（可能未登录或改版）")
	}
	rows := TableRows(table)
	var scores []model.Score
	for idx, row := range rows {
		if idx == 0 {
			continue
		}
		cells := RowCells(row)
		if len(cells) < 10 {
			continue
		}
		texts := make([]string, len(cells))
		for i, c := range cells {
			texts[i] = strings.TrimSpace(Text(c))
		}
		course := texts[3]
		if course == "" {
			continue
		}
		code := courseCodeRe.FindString(texts[2])
		score := model.Score{
			Term:       texts[1],
			CourseCode: code,
			Course:     course,
			ScoreText:  texts[4],
			CourseType: texts[9],
		}
		if v := strings.TrimSpace(texts[6]); v != "" {
			score.Credit, _ = strconv.ParseFloat(strings.ReplaceAll(v, ",", "."), 64)
		}
		if v, ok := ParseScoreNumber(texts[4]); ok {
			score.Score = &v
			passed := v >= 60
			score.Passed = &passed
		} else if IsPassedText(texts[4]) {
			passed := true
			score.Passed = &passed
		} else if strings.TrimSpace(texts[4]) != "" {
			passed := false
			score.Passed = &passed
		}
		if len(texts) > 11 && texts[11] != "" {
			score.Note = texts[11]
		}
		scores = append(scores, score)
	}
	return scores, nil
}

var scoreWordMap = map[string]float64{
	"优": 90, "优-": 87, "良+": 83, "良": 80, "良-": 76,
	"中+": 73, "中": 70, "中-": 66, "及格": 60,
}

// ParseScoreNumber 把「优/良+/85/85.5」等成绩文本折算成分数。
func ParseScoreNumber(raw string) (float64, bool) {
	s := strings.TrimSpace(strings.ReplaceAll(raw, "，", ","))
	if v, ok := scoreWordMap[s]; ok {
		return v, true
	}
	s = strings.ReplaceAll(s, ",", ".")
	v, err := strconv.ParseFloat(s, 64)
	if err != nil {
		return 0, false
	}
	return v, true
}

// IsPassedText 判断「合格/通过」类文本。
func IsPassedText(raw string) bool {
	s := strings.TrimSpace(raw)
	return s == "合格" || s == "通过"
}

// ParseSemesterStart 从教学周历页解析第 1 周周一。
//
// 强智教务的周历页是一张「周次 × 星期」表：第一列是周次，后面 7 列是星期，
// 只有周六/周日格子带「08月29日」这样的日期，需要按列偏移反推周一。
func ParseSemesterStart(page []byte, term string) (time.Time, bool) {
	doc, err := ParseHTML(page)
	if err == nil {
		if t, ok := semesterStartFromWeekTable(doc, term); ok {
			return t, true
		}
	}
	// 兜底：旧的标题/正文日期格式。
	text := string(page)
	var candidates []time.Time
	re := regexp.MustCompile(`title="(\d{4})年(\d{1,2})月(\d{1,2})"`)
	for _, m := range re.FindAllStringSubmatch(text, -1) {
		y, _ := strconv.Atoi(m[1])
		mo, _ := strconv.Atoi(m[2])
		d, _ := strconv.Atoi(m[3])
		candidates = append(candidates, time.Date(y, time.Month(mo), d, 0, 0, 0, 0, week.Shanghai))
	}
	if len(candidates) == 0 {
		re2 := regexp.MustCompile(`(\d{4})[-/](\d{1,2})[-/](\d{1,2})`)
		for _, m := range re2.FindAllStringSubmatch(text, -1) {
			y, _ := strconv.Atoi(m[1])
			mo, _ := strconv.Atoi(m[2])
			d, _ := strconv.Atoi(m[3])
			candidates = append(candidates, time.Date(y, time.Month(mo), d, 0, 0, 0, 0, week.Shanghai))
		}
	}
	if len(candidates) == 0 {
		return time.Time{}, false
	}
	sort.Slice(candidates, func(i, j int) bool { return candidates[i].Before(candidates[j]) })
	t := candidates[0]
	weekday := int(t.Weekday())
	if weekday == 0 {
		weekday = 7
	}
	t = t.AddDate(0, 0, -(weekday - 1))
	return t, true
}

var weekDateCellRe = regexp.MustCompile(`(\d{1,2})\s*月\s*(\d{1,2})\s*日`)

// semesterStartFromWeekTable 解析「周次 × 星期」表，返回第 1 周周一。
func semesterStartFromWeekTable(doc *html.Node, term string) (time.Time, bool) {
	var best time.Time
	var found bool
	EachNode(doc, func(table *html.Node) {
		if found || table.Type != html.ElementNode || table.Data != "table" {
			return
		}
		rows := TableRows(table)
		if len(rows) < 2 {
			return
		}
		dayCols := map[int]int{} // 列号 -> 星期偏移（0=周一）
		for _, row := range rows {
			cells := RowCells(row)
			if len(cells) < 5 {
				continue
			}
			// 识别表头行：包含「星期一」等列名。
			headerHits := 0
			header := map[int]int{}
			for i, c := range cells {
				name := strings.TrimSpace(Text(c))
				if offset, ok := weekdayColumnOffset(name); ok {
					header[i] = offset
					headerHits++
				}
			}
			if headerHits >= 5 {
				dayCols = header
				continue
			}
			if len(dayCols) == 0 {
				continue
			}
			weekNo := 0
			for _, c := range cells {
				text := strings.TrimSpace(Text(c))
				if n, err := strconv.Atoi(text); err == nil {
					weekNo = n
					break
				}
			}
			if weekNo < 1 || weekNo > 30 {
				continue
			}
			for i, c := range cells {
				offset, ok := dayCols[i]
				if !ok {
					continue
				}
				text := strings.TrimSpace(Text(c))
				m := weekDateCellRe.FindStringSubmatch(text)
				if m == nil {
					continue
				}
				month, _ := strconv.Atoi(m[1])
				day, _ := strconv.Atoi(m[2])
				year := academicYearForDate(term, month)
				date := time.Date(year, time.Month(month), day, 0, 0, 0, 0, week.Shanghai)
				monday := date.AddDate(0, 0, -offset)
				if monday.Weekday() != time.Monday {
					continue
				}
				if weekNo == 1 {
					best = monday
					found = true
					return
				}
				if !found {
					best = monday
				}
			}
		}
	})
	return best, found
}

func weekdayColumnOffset(name string) (int, bool) {
	name = strings.TrimSpace(name)
	for i, wd := range []string{"一", "二", "三", "四", "五", "六", "日"} {
		if name == "星期"+wd || name == "周"+wd {
			return i, true
		}
	}
	return 0, false
}

// academicYearForDate 根据学期名和月份推断该日期属于哪一年。
// 例：2026-2027-1 的 8 月属于 2026；2025-2026-2 的 2 月属于 2026。
func academicYearForDate(term string, month int) int {
	term = strings.TrimSpace(term)
	re := regexp.MustCompile(`^(\d{4})\s*-\s*(\d{4})\s*-\s*(\d)$`)
	if m := re.FindStringSubmatch(term); m != nil {
		first, _ := strconv.Atoi(m[1])
		second, _ := strconv.Atoi(m[2])
		termNo := m[3]
		if termNo == "1" {
			if month >= 7 {
				return first
			}
			return second
		}
		return second
	}
	now := time.Now().In(week.Shanghai)
	if month >= 7 {
		return now.Year()
	}
	return now.Year() - 1
}

// ParseFormValues 收集页面里所有表单字段的当前值，供「切换学期」等整页 POST 使用。
func ParseFormValues(page []byte) (url.Values, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, err
	}
	values := url.Values{}
	EachNode(doc, func(n *html.Node) {
		if n.Type != html.ElementNode {
			return
		}
		name := Attr(n, "name")
		if name == "" {
			return
		}
		switch n.Data {
		case "input":
			switch strings.ToLower(Attr(n, "type")) {
			case "submit", "button", "reset", "file", "image":
				return
			case "checkbox", "radio":
				if _, ok := lookupAttr(n, "checked"); ok {
					values.Set(name, Attr(n, "value"))
				}
			default:
				values.Set(name, Attr(n, "value"))
			}
		case "select":
			var selected, first string
			for c := n.FirstChild; c != nil; c = c.NextSibling {
				if c.Type != html.ElementNode || c.Data != "option" {
					continue
				}
				value := Attr(c, "value")
				if value == "" {
					value = strings.TrimSpace(Text(c))
				}
				if first == "" {
					first = value
				}
				if _, ok := lookupAttr(c, "selected"); ok && selected == "" {
					selected = value
				}
			}
			if selected == "" {
				selected = first
			}
			if selected != "" {
				values.Set(name, selected)
			}
		case "textarea":
			values.Set(name, Text(n))
		}
	})
	return values, nil
}

// 兼容 html.Node 的小别名，避免本文件重复引入。
func lookupAttr(n *html.Node, key string) (string, bool) {
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return a.Val, true
		}
	}
	return "", false
}
