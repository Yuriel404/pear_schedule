package mentor

import (
	"fmt"
	"regexp"
	"strings"

	"golang.org/x/net/html"

	"njust-cli/internal/parse"
)

var selectionWindowRe = regexp.MustCompile(`互选时间\s*[：:]\s*([^\s]+(?:\s*[～~]\s*[^\s]+)?)`)

// ParseSelection 解析研究生门户「师生互选信息管理」页面。
//
// 页面结构简单：一行互选时间 + 一张表头为「导师姓名/导师研究方向/志愿顺序/
// 导师接受/终选导师/安排方式」的表格。字段按表头定位，不依赖列序。
func ParseSelection(body []byte) (Selection, error) {
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return Selection{}, fmt.Errorf("师生互选页解析失败：%w", err)
	}
	selection := Selection{}
	parse.EachNode(doc, func(n *html.Node) {
		if selection.Window != "" || n.Type != html.TextNode {
			return
		}
		text := n.Data
		idx := strings.Index(text, "互选时间")
		if idx < 0 {
			return
		}
		value := text[idx+len("互选时间"):]
		value = strings.TrimLeft(value, "：: ")
		if cut := strings.IndexAny(value, "\r\n"); cut >= 0 {
			value = value[:cut]
		}
		selection.Window = cleanText(value)
	})
	if selection.Window == "" {
		if m := selectionWindowRe.FindStringSubmatch(cleanText(parse.Text(doc))); m != nil {
			selection.Window = cleanText(m[1])
		}
	}
	table := findSelectionTable(doc)
	if table == nil {
		if selection.Window == "" {
			return Selection{}, fmt.Errorf("师生互选页里没有解析到导师信息（页面结构可能变化）")
		}
		return selection, nil
	}
	rows := parse.TableRows(table)
	if len(rows) == 0 {
		return selection, nil
	}
	header := map[string]int{}
	for i, cell := range parse.RowCells(rows[0]) {
		header[cleanText(parse.Text(cell))] = i
	}
	col := func(name string) int {
		if index, ok := header[name]; ok {
			return index
		}
		return -1
	}
	mentorCol := col("导师姓名")
	areaCol := col("导师研究方向")
	prefCol := col("志愿顺序")
	acceptCol := col("导师接受")
	finalCol := col("终选导师")
	arrangeCol := col("安排方式")
	for _, row := range rows[1:] {
		cells := parse.RowCells(row)
		value := func(index int) string {
			if index < 0 || index >= len(cells) {
				return ""
			}
			return cleanText(parse.Text(cells[index]))
		}
		entry := SelectionEntry{
			Mentor:       value(mentorCol),
			ResearchArea: value(areaCol),
			Preference:   value(prefCol),
			Accepted:     value(acceptCol),
			FinalMentor:  value(finalCol),
			Arrangement:  value(arrangeCol),
		}
		if entry.Mentor == "" {
			continue
		}
		selection.Entries = append(selection.Entries, entry)
	}
	return selection, nil
}

func findSelectionTable(root *html.Node) *html.Node {
	var table *html.Node
	parse.EachNode(root, func(n *html.Node) {
		if table != nil || n.Type != html.ElementNode || n.Data != "table" {
			return
		}
		headerText := ""
		for _, row := range parse.TableRows(n) {
			for _, cell := range parse.RowCells(row) {
				headerText += cleanText(parse.Text(cell)) + " "
			}
			break
		}
		if strings.Contains(headerText, "导师姓名") && strings.Contains(headerText, "志愿顺序") {
			table = n
		}
	})
	return table
}

// ChosenMentor 返回最终导师；尚未公布时返回第一志愿导师。
func (s Selection) ChosenMentor() string {
	for _, entry := range s.Entries {
		if entry.FinalMentor != "" && entry.FinalMentor != "未知" {
			return entry.FinalMentor
		}
	}
	if len(s.Entries) > 0 {
		return s.Entries[0].Mentor
	}
	return ""
}
