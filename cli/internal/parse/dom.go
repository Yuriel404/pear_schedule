package parse

import (
	"bytes"
	"regexp"
	"strings"

	"golang.org/x/net/html"
)

// ParseHTML 解析一段 HTML（容错解析器）。
func ParseHTML(data []byte) (*html.Node, error) {
	return html.Parse(bytes.NewReader(data))
}

// Attr 取属性值。
func Attr(n *html.Node, key string) string {
	if n == nil {
		return ""
	}
	for _, a := range n.Attr {
		if strings.EqualFold(a.Key, key) {
			return a.Val
		}
	}
	return ""
}

// HasClass 判断元素是否带某个 class。
func HasClass(n *html.Node, class string) bool {
	if n == nil {
		return false
	}
	for _, f := range strings.Fields(Attr(n, "class")) {
		if f == class {
			return true
		}
	}
	return false
}

// EachNode 深度优先遍历所有后代节点。
func EachNode(n *html.Node, fn func(*html.Node)) {
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		fn(c)
		EachNode(c, fn)
	}
}

// ByID 按 id 找第一个元素。
func ByID(n *html.Node, id string) *html.Node {
	var found *html.Node
	EachNode(n, func(c *html.Node) {
		if found == nil && c.Type == html.ElementNode && Attr(c, "id") == id {
			found = c
		}
	})
	return found
}

// ByTag 找第一个指定标签。
func ByTag(n *html.Node, tag string) *html.Node {
	var found *html.Node
	EachNode(n, func(c *html.Node) {
		if found == nil && c.Type == html.ElementNode && c.Data == tag {
			found = c
		}
	})
	return found
}

// FindClass 找第一个带指定 class 的元素。
func FindClass(n *html.Node, class string) *html.Node {
	var found *html.Node
	EachNode(n, func(c *html.Node) {
		if found == nil && c.Type == html.ElementNode && HasClass(c, class) {
			found = c
		}
	})
	return found
}

// ChildrenElements 返回直接子元素。
func ChildrenElements(n *html.Node) []*html.Node {
	var out []*html.Node
	for c := n.FirstChild; c != nil; c = c.NextSibling {
		if c.Type == html.ElementNode {
			out = append(out, c)
		}
	}
	return out
}

// Text 返回节点下全部文本（不含标签，不插入换行）。
func Text(n *html.Node) string {
	var b strings.Builder
	var walk func(*html.Node)
	walk = func(x *html.Node) {
		if x.Type == html.TextNode {
			b.WriteString(x.Data)
		}
		for c := x.FirstChild; c != nil; c = c.NextSibling {
			walk(c)
		}
	}
	walk(n)
	return b.String()
}

// TextLines 返回节点下的文本行（<br> 与块级元素换行），已去空行、去首尾空白。
func TextLines(n *html.Node) []string {
	var lines []string
	var buf strings.Builder
	flush := func() {
		s := strings.TrimSpace(buf.String())
		if s != "" {
			lines = append(lines, s)
		}
		buf.Reset()
	}
	var walk func(*html.Node)
	walk = func(x *html.Node) {
		switch x.Type {
		case html.TextNode:
			buf.WriteString(x.Data)
		case html.ElementNode:
			if x.Data == "br" {
				flush()
				return
			}
			for c := x.FirstChild; c != nil; c = c.NextSibling {
				walk(c)
			}
			if x.Data == "p" || x.Data == "div" || x.Data == "tr" || x.Data == "li" {
				flush()
			}
		}
	}
	walk(n)
	flush()
	return lines
}

// TableRows 返回直接或间接包含的 tr 元素。
func TableRows(table *html.Node) []*html.Node {
	var rows []*html.Node
	EachNode(table, func(n *html.Node) {
		if n.Type == html.ElementNode && n.Data == "tr" {
			rows = append(rows, n)
		}
	})
	return rows
}

// RowCells 返回一行里的 th/td 元素。
func RowCells(row *html.Node) []*html.Node {
	var cells []*html.Node
	for c := row.FirstChild; c != nil; c = c.NextSibling {
		if c.Type == html.ElementNode && (c.Data == "td" || c.Data == "th") {
			cells = append(cells, c)
		}
	}
	return cells
}

var separatorRe = regexp.MustCompile(`^-{10,}$`)

func isCourseSeparator(s string) bool {
	s = strings.ReplaceAll(s, " ", "")
	return separatorRe.MatchString(s)
}

var timeSlotRe = regexp.MustCompile(`星期([一二三四五六日])\s*[（(]\s*(\d+)\s*[-~]\s*(\d+)\s*小节\s*[）)]`)
var timeSlotLooseRe = regexp.MustCompile(`星期([一二三四五六日])\s*[（(]\s*(\d+)\s*小节\s*[）)]`)

var weekdayIndex = map[string]int{"一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6}

// ParseTimeSlots 从教务页面文本中解析「星期三(2-3小节)」形式的时段。
func ParseTimeSlots(s string) []ListSlot {
	var out []ListSlot
	for _, m := range timeSlotRe.FindAllStringSubmatch(s, -1) {
		day, ok := weekdayIndex[m[1]]
		if !ok {
			continue
		}
		start, count := parseSectionPair(m[2], m[3])
		if count <= 0 {
			continue
		}
		out = append(out, ListSlot{DayIndex: day, StartSection: start, SectionCount: count, Raw: m[0]})
	}
	for _, m := range timeSlotLooseRe.FindAllStringSubmatch(s, -1) {
		day, ok := weekdayIndex[m[1]]
		if !ok {
			continue
		}
		start := atoiSafe(m[2])
		if start <= 0 || start > 14 {
			continue
		}
		out = append(out, ListSlot{DayIndex: day, StartSection: start, SectionCount: 1, Raw: m[0]})
	}
	return out
}

func parseSectionPair(a, b string) (int, int) {
	start, end := atoiSafe(a), atoiSafe(b)
	if start < 1 || end > 14 || start > end {
		return 0, 0
	}
	return start, end - start + 1
}

func atoiSafe(s string) int {
	n := 0
	for _, r := range strings.TrimSpace(s) {
		if r < '0' || r > '9' {
			return n
		}
		n = n*10 + int(r-'0')
	}
	return n
}

// NormalizeCourseName 对课程名做全角/半角与空白归一，用于跨数据源匹配。
func NormalizeCourseName(s string) string {
	replacer := strings.NewReplacer(
		"（", "(", "）", ")", "［", "[", "］", "]", "　", "",
		" ", "", "\t", "", "\n", "", "\r", "",
	)
	return replacer.Replace(strings.TrimSpace(s))
}
