package mentor

import (
	"fmt"
	"net/url"
	"strings"

	"golang.org/x/net/html"

	"njust-cli/internal/parse"
)

const (
	detailLinkMarker = "TutorInfo.aspx"
	rosterHeaderText = "导师名单"
	disciplineHeader = "一级学科"
)

// ParseRoster 解析 gsmis 的导师名单页。
//
// 页面是三列表格（院系 / 一级学科 / 导师名单），院系与学科用 rowspan 合并，
// 浏览器 DOM 里只在第一行保留单元格，因此按行继承院系；导师单元格文本形如
// 「博导：<a>甲</a> 硕导：<a>乙</a>」，按文档顺序遇到 博导/硕导 切换归属。
func ParseRoster(body []byte, pageURL string) ([]Discipline, error) {
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return nil, fmt.Errorf("名单页解析失败：%w", err)
	}
	base, err := url.Parse(pageURL)
	if err != nil {
		base, _ = url.Parse(DirectoryURL)
	}
	table := pickRosterTable(doc)
	if table == nil {
		return nil, fmt.Errorf("页面里没有找到导师名单表格")
	}
	var result []Discipline
	department := ""
	for _, row := range directRows(table) {
		cells := directCells(row)
		if len(cells) == 0 || isHeaderRow(cells) {
			continue
		}
		var disciplineCell, rosterCell *html.Node
		switch {
		case len(cells) >= 3:
			if value := cleanText(parse.Text(cells[0])); value != "" {
				department = value
			}
			disciplineCell, rosterCell = cells[1], cells[2]
		case len(cells) == 2:
			disciplineCell, rosterCell = cells[0], cells[1]
		default:
			continue
		}
		discipline := cleanText(parse.Text(disciplineCell))
		if discipline == "" {
			continue
		}
		supervisors := collectSupervisors(rosterCell, base)
		if len(supervisors) == 0 {
			continue
		}
		merged := false
		for i := range result {
			if result[i].Department != department || result[i].Discipline != discipline {
				continue
			}
			existing := result[i].Supervisors
			for _, ref := range supervisors {
				duplicate := false
				for _, item := range existing {
					if item.URL == ref.URL {
						duplicate = true
						break
					}
				}
				if !duplicate {
					existing = append(existing, ref)
				}
			}
			result[i].Supervisors = existing
			merged = true
			break
		}
		if !merged {
			result = append(result, Discipline{Department: department, Discipline: discipline, Supervisors: supervisors})
		}
	}
	if len(result) == 0 {
		return nil, fmt.Errorf("名单表格里没有解析到导师")
	}
	return result, nil
}

func pickRosterTable(root *html.Node) *html.Node {
	var best *html.Node
	bestCount := 0
	parse.EachNode(root, func(n *html.Node) {
		if n.Type != html.ElementNode || n.Data != "table" {
			return
		}
		count := 0
		parse.EachNode(n, func(a *html.Node) {
			if a.Type == html.ElementNode && a.Data == "a" && strings.Contains(parse.Attr(a, "href"), detailLinkMarker) {
				count++
			}
		})
		if count > bestCount {
			bestCount = count
			best = n
		}
	})
	return best
}

func directRows(table *html.Node) []*html.Node {
	var rows []*html.Node
	for _, child := range parse.ChildrenElements(table) {
		switch child.Data {
		case "tr":
			rows = append(rows, child)
		case "tbody", "thead":
			for _, row := range parse.ChildrenElements(child) {
				if row.Data == "tr" {
					rows = append(rows, row)
				}
			}
		}
	}
	return rows
}

func directCells(row *html.Node) []*html.Node {
	var cells []*html.Node
	for _, child := range parse.ChildrenElements(row) {
		if child.Data == "td" || child.Data == "th" {
			cells = append(cells, child)
		}
	}
	return cells
}

func isHeaderRow(cells []*html.Node) bool {
	allHeader := true
	for _, cell := range cells {
		if cell.Data != "th" {
			allHeader = false
		}
		text := cleanText(parse.Text(cell))
		if strings.Contains(text, rosterHeaderText) || strings.Contains(text, disciplineHeader) {
			return true
		}
	}
	return allHeader
}

func collectSupervisors(cell *html.Node, base *url.URL) []Supervisor {
	var refs []Supervisor
	doctoral := false
	var visit func(*html.Node)
	visit = func(n *html.Node) {
		switch n.Type {
		case html.TextNode:
			text := n.Data
			if strings.Contains(text, "硕导") {
				doctoral = false
			} else if strings.Contains(text, "博导") {
				doctoral = true
			}
		case html.ElementNode:
			if n.Data == "a" {
				href := parse.Attr(n, "href")
				name := cleanText(parse.Text(n))
				if href != "" && name != "" {
					if resolved := resolveURL(base, href); resolved != "" {
						refs = append(refs, Supervisor{Name: name, URL: resolved, Doctoral: doctoral})
					}
				}
				return
			}
			for c := n.FirstChild; c != nil; c = c.NextSibling {
				visit(c)
			}
		}
	}
	visit(cell)
	return refs
}

// ParseProfile 解析 gsmis 的导师档案页。
//
// 档案页由多张叶子表格组成，标签格用 text-align:center 标记，紧随其后的
// 左对齐格是取值；加粗 span 是分组小标题。
func ParseProfile(body []byte) (Profile, error) {
	doc, err := parse.ParseHTML(body)
	if err != nil {
		return Profile{}, fmt.Errorf("档案页解析失败：%w", err)
	}
	var sections []ProfileSection
	caption := ""
	parse.EachNode(doc, func(n *html.Node) {
		if n.Type != html.ElementNode {
			return
		}
		switch n.Data {
		case "table":
			if containsTable(n) {
				return
			}
			fields := collectFields(n)
			if len(fields) == 0 {
				return
			}
			sections = append(sections, ProfileSection{Caption: caption, Fields: fields})
			caption = ""
		case "span":
			if isBold(n) {
				text := cleanText(parse.Text(n))
				if text != "" && len([]rune(text)) <= 12 {
					caption = text
				}
			}
		}
	})
	if len(sections) == 0 {
		return Profile{}, fmt.Errorf("档案页里没有解析到字段")
	}
	profile := Profile{Sections: sections}
	for _, section := range sections {
		for _, field := range section.Fields {
			if strings.ReplaceAll(field.Label, " ", "") == "姓名" {
				profile.Name = field.Value
				return profile, nil
			}
		}
	}
	return profile, nil
}

func containsTable(table *html.Node) bool {
	found := false
	parse.EachNode(table, func(n *html.Node) {
		if !found && n != table && n.Type == html.ElementNode && n.Data == "table" {
			found = true
		}
	})
	return found
}

func collectFields(table *html.Node) []ProfileField {
	var fields []ProfileField
	parse.EachNode(table, func(row *html.Node) {
		if row.Type != html.ElementNode || row.Data != "tr" {
			return
		}
		label := ""
		for _, cell := range directCells(row) {
			text := cleanText(parse.Text(cell))
			style := strings.ReplaceAll(parse.Attr(cell, "style"), " ", "")
			if strings.Contains(style, "text-align:center") {
				if text != "" {
					label = text
				}
				continue
			}
			if label == "" {
				continue
			}
			if text == "" {
				label = ""
				continue
			}
			fields = append(fields, ProfileField{Label: label, Value: text})
			label = ""
		}
	})
	return fields
}

func isBold(n *html.Node) bool {
	style := strings.ReplaceAll(parse.Attr(n, "style"), " ", "")
	return strings.Contains(style, "font-weight:bold") || strings.Contains(style, "font-weight:700")
}
