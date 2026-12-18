package parse

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"golang.org/x/net/html"
)

// OfficialCourseOutline 是本科教务「课程总库」官方大纲页的解析结果。
//
// 字段名与镜像版 CourseOutline 对齐，另含成绩占比、课程思政、审核人等
// 官方页独有的字段。页面有两套模板：旧版 tr.kcap 与 2022 版无 class 的章节行。
type OfficialCourseOutline struct {
	Code       string
	Name       string
	NameEn     string
	Credit     string
	Department string
	Category   string
	Teacher    string
	Reviewer   string
	Version    string
	Language   string

	TotalHours   string
	LectureHours string
	LabHours     string
	PcHours      string

	ExamType   string
	GradeMode  string
	ExamWeight string

	Goals      []string
	Intro      string
	Objectives string
	Ideology   string

	Chapters []OutlineChapter
	Books    []OutlineBook
	Labs     []map[string]string

	SourceURL string
}

// ParseOfficialCourseOutlineHTML 解析官方课程大纲页；expectedCode 非空时校验课程号。
func ParseOfficialCourseOutlineHTML(page []byte, expectedCode string) (*OfficialCourseOutline, error) {
	doc, err := ParseHTML(page)
	if err != nil {
		return nil, fmt.Errorf("官方大纲页解析失败：%w", err)
	}
	field := func(name string) string {
		if input := findInputByName(doc, name); input != "" {
			return cleanText(input)
		}
		if textarea := findTextareaByName(doc, name); textarea != "" {
			return cleanText(textarea)
		}
		if text := findSelectSelectedText(doc, name); text != "" {
			return cleanText(text)
		}
		return ""
	}
	outline := &OfficialCourseOutline{
		Code:       field("kcbh"),
		Name:       field("kcmc"),
		NameEn:     field("kcywmc"),
		Credit:     field("xf"),
		Department: field("kkdw"),
		Category:   field("kclb"),
		Teacher:    field("fzr"),
		Reviewer:   field("shr"),
		Version:    outlineVersion(doc),
		Language:   field("skyz"),
		TotalHours: field("zxs"),
		ExamType:   field("khfs"),
		GradeMode:  firstNonEmpty(field("cjjzfs"), field("cjjz")),
		Intro:      field("kcjs"),
		Objectives: field("jxmb"),
		Ideology:   field("dymb"),
	}
	if outline.Code == "" && outline.Name == "" {
		return nil, fmt.Errorf("官方大纲页缺少课程编号与课程名称")
	}
	expected := strings.TrimSpace(expectedCode)
	if expected != "" && outline.Code != "" && expected != outline.Code {
		return nil, fmt.Errorf("官方大纲课程号不一致：页面为 %s，期望 %s", outline.Code, expected)
	}
	outline.Goals = findAllTextareas(doc, "mbsm")
	outline.Chapters = officialChapters(doc)
	outline.Books = officialBooks(doc)
	outline.Labs = officialLabs(doc)
	outline.ExamWeight = officialExamWeight(doc)
	outline.LectureHours = sumChapterHours(outline.Chapters, "lecture")
	outline.LabHours = sumChapterHours(outline.Chapters, "lab")
	outline.PcHours = sumChapterHours(outline.Chapters, "pc")
	return outline, nil
}

func findInputByName(root *html.Node, name string) string {
	var value string
	EachNode(root, func(n *html.Node) {
		if value != "" || n.Type != html.ElementNode || n.Data != "input" {
			return
		}
		if strings.EqualFold(Attr(n, "name"), name) {
			value = Attr(n, "value")
		}
	})
	return value
}

func findTextareaByName(root *html.Node, name string) string {
	var value string
	EachNode(root, func(n *html.Node) {
		if value != "" || n.Type != html.ElementNode || n.Data != "textarea" {
			return
		}
		if strings.EqualFold(Attr(n, "name"), name) {
			value = Text(n)
		}
	})
	return value
}

func selectedOptionText(selectNode *html.Node) string {
	var first string
	for c := selectNode.FirstChild; c != nil; c = c.NextSibling {
		if c.Type != html.ElementNode || c.Data != "option" {
			continue
		}
		text := strings.TrimSpace(Text(c))
		if first == "" {
			first = text
		}
		if _, ok := lookupAttr(c, "selected"); ok {
			return text
		}
	}
	return first
}

func findSelectSelectedText(root *html.Node, name string) string {
	var value string
	EachNode(root, func(n *html.Node) {
		if value != "" || n.Type != html.ElementNode || n.Data != "select" {
			return
		}
		if !strings.EqualFold(Attr(n, "name"), name) {
			return
		}
		var first string
		for c := n.FirstChild; c != nil; c = c.NextSibling {
			if c.Type != html.ElementNode || c.Data != "option" {
				continue
			}
			text := strings.TrimSpace(Text(c))
			if first == "" {
				first = text
			}
			if _, ok := lookupAttr(c, "selected"); ok {
				value = text
				return
			}
		}
		value = first
	})
	return value
}

func findAllTextareas(root *html.Node, name string) []string {
	var out []string
	EachNode(root, func(n *html.Node) {
		if n.Type == html.ElementNode && n.Data == "textarea" && strings.EqualFold(Attr(n, "name"), name) {
			if text := cleanText(Text(n)); text != "" {
				out = append(out, text)
			}
		}
	})
	return out
}

func allElementsByName(root *html.Node, tag, name string) []*html.Node {
	var out []*html.Node
	EachNode(root, func(n *html.Node) {
		if n.Type == html.ElementNode && n.Data == tag && strings.EqualFold(Attr(n, "name"), name) {
			out = append(out, n)
		}
	})
	return out
}

var outlineVersionRe = regexp.MustCompile(`(20\d{2})\s*版\s*课程教学大纲`)

func outlineVersion(doc *html.Node) string {
	var version string
	EachNode(doc, func(n *html.Node) {
		if version != "" || n.Type != html.ElementNode {
			return
		}
		if n.Data == "th" || n.Data == "td" || n.Data == "h1" || n.Data == "h2" || n.Data == "div" {
			if m := outlineVersionRe.FindStringSubmatch(Text(n)); m != nil {
				version = m[1] + " 版"
			}
		}
	})
	return version
}

func officialChapters(doc *html.Node) []OutlineChapter {
	var rows []*html.Node
	EachNode(doc, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "tr" {
			return
		}
		if HasClass(n, "kcap") || (findTextareaByName(n, "jxnr") != "" && findTextareaByName(n, "szrrd") != "") {
			rows = append(rows, n)
		}
	})
	var chapters []OutlineChapter
	for _, row := range rows {
		ch := OutlineChapter{Hours: map[string]string{}}
		ch.Title = cleanText(findTextareaByName(row, "jxnr"))
		ch.Ideology = cleanText(findTextareaByName(row, "szrrd"))
		if ch.Title == "" {
			continue
		}
		// 序号：行内第一个非空 td 的数字。
		for _, cell := range RowCells(row) {
			text := strings.TrimSpace(Text(cell))
			if _, err := strconv.Atoi(text); err == nil {
				ch.No = text
				break
			}
		}
		ch.Hours["lecture"] = cleanText(findInputByName(row, "jk"))
		ch.Hours["lab"] = cleanText(findInputByName(row, "sy"))
		ch.Hours["pc"] = cleanText(findInputByName(row, "sj"))
		ch.Hours["practice"] = cleanText(findInputByName(row, "practice"))
		ch.Hours["extra"] = cleanText(findInputByName(row, "kw"))
		ch.Hours["total"] = chapterTotal(ch.Hours)
		chapters = append(chapters, ch)
	}
	return chapters
}

func officialBooks(doc *html.Node) []OutlineBook {
	titles := allElementsByName(doc, "input", "sm")
	editors := allElementsByName(doc, "input", "zz")
	isbns := allElementsByName(doc, "input", "isbn")
	presses := allElementsByName(doc, "input", "cbs")
	years := allElementsByName(doc, "input", "cbnd")
	var books []OutlineBook
	for i, node := range titles {
		book := OutlineBook{Title: cleanText(Attr(node, "value"))}
		if i < len(editors) {
			book.Editor = cleanText(Attr(editors[i], "value"))
		}
		if i < len(isbns) {
			book.ISBN = cleanText(Attr(isbns[i], "value"))
		}
		if i < len(presses) {
			book.Press = cleanText(Attr(presses[i], "value"))
		}
		if i < len(years) {
			book.Year = cleanText(Attr(years[i], "value"))
		}
		if book.Title != "" {
			books = append(books, book)
		}
	}
	return books
}

func officialLabs(doc *html.Node) []map[string]string {
	names := allElementsByName(doc, "input", "symc")
	contents := allElementsByName(doc, "textarea", "synr")
	hours := allElementsByName(doc, "input", "syxs")
	types := allElementsByName(doc, "select", "sylx")
	var labs []map[string]string
	for i, node := range names {
		lab := map[string]string{
			"name": cleanText(Attr(node, "value")),
		}
		if i < len(contents) {
			lab["content"] = cleanText(Text(contents[i]))
		}
		if i < len(hours) {
			lab["hours"] = cleanText(Attr(hours[i], "value"))
		}
		if i < len(types) {
			lab["type"] = cleanText(selectedOptionText(types[i]))
		}
		if lab["name"] != "" || lab["content"] != "" {
			labs = append(labs, lab)
		}
	}
	return labs
}

func officialExamWeight(doc *html.Node) string {
	var parts []string
	for i := 1; i <= 7; i++ {
		method := cleanText(findInputByName(doc, fmt.Sprintf("khfs%d", i)))
		weight := cleanText(findInputByName(doc, fmt.Sprintf("cjzb%d", i)))
		if weight == "" || weight == "0" {
			continue
		}
		label := method
		if strings.HasPrefix(label, "考核方式") {
			if m := regexp.MustCompile(`[（(]([^（）()]+)[）)]\s*$`).FindStringSubmatch(label); m != nil {
				label = m[1]
			}
		}
		parts = append(parts, label+" "+weight+"%")
	}
	return strings.Join(parts, "；")
}

func chapterTotal(hours map[string]string) string {
	total := 0.0
	found := false
	for _, key := range []string{"lecture", "lab", "pc", "practice", "extra"} {
		raw := strings.TrimSpace(hours[key])
		if raw == "" {
			continue
		}
		value, err := strconv.ParseFloat(raw, 64)
		if err != nil {
			continue
		}
		total += value
		found = true
	}
	if !found {
		return ""
	}
	return strconv.FormatFloat(total, 'f', -1, 64)
}

func sumChapterHours(chapters []OutlineChapter, key string) string {
	total := 0.0
	found := false
	for _, chapter := range chapters {
		raw := strings.TrimSpace(chapter.Hours[key])
		if raw == "" {
			continue
		}
		value, err := strconv.ParseFloat(raw, 64)
		if err != nil {
			continue
		}
		total += value
		found = true
	}
	if !found {
		return ""
	}
	return strconv.FormatFloat(total, 'f', -1, 64)
}

func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if strings.TrimSpace(value) != "" {
			return value
		}
	}
	return ""
}

func cleanText(value string) string {
	value = strings.ReplaceAll(value, "\u00a0", " ")
	value = strings.ReplaceAll(value, "\r\n", "\n")
	value = strings.ReplaceAll(value, "\r", "\n")
	return strings.TrimSpace(value)
}
