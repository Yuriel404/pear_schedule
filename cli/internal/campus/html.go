package campus

import (
	"bytes"
	"strings"

	"golang.org/x/net/html"
)

// 本文件是包内自用的极简 DOM 辅助：图书馆馆藏接口返回的是 HTML 表格片段，
// 只需要「按 id / 标签找元素、取文本」这几件事，不引入额外依赖。

// parseHTMLDocument 容错解析一段 HTML。
func parseHTMLDocument(data []byte) (*html.Node, error) {
	return html.Parse(bytes.NewReader(data))
}

// walkHTML 深度优先遍历节点（含自身）。
func walkHTML(node *html.Node, visit func(*html.Node)) {
	if node == nil {
		return
	}
	visit(node)
	for child := node.FirstChild; child != nil; child = child.NextSibling {
		walkHTML(child, visit)
	}
}

// htmlAttribute 取元素属性值（属性名大小写不敏感）。
func htmlAttribute(node *html.Node, key string) string {
	if node == nil {
		return ""
	}
	for _, attribute := range node.Attr {
		if strings.EqualFold(attribute.Key, key) {
			return attribute.Val
		}
	}
	return ""
}

// findHTMLByID 找第一个指定 id 的元素。
func findHTMLByID(root *html.Node, id string) *html.Node {
	var found *html.Node
	walkHTML(root, func(node *html.Node) {
		if found == nil && node.Type == html.ElementNode && htmlAttribute(node, "id") == id {
			found = node
		}
	})
	return found
}

// findFirstHTMLTag 找第一个指定标签名的元素。
func findFirstHTMLTag(root *html.Node, tag string) *html.Node {
	var found *html.Node
	walkHTML(root, func(node *html.Node) {
		if found == nil && node.Type == html.ElementNode && node.Data == tag {
			found = node
		}
	})
	return found
}

// findHTMLTags 返回所有指定标签名的元素，按文档顺序。
func findHTMLTags(root *html.Node, tag string) []*html.Node {
	var found []*html.Node
	walkHTML(root, func(node *html.Node) {
		if node.Type == html.ElementNode && node.Data == tag {
			found = append(found, node)
		}
	})
	return found
}

// htmlChildElements 返回直接子元素（不含文本节点）。
func htmlChildElements(node *html.Node) []*html.Node {
	var children []*html.Node
	if node == nil {
		return children
	}
	for child := node.FirstChild; child != nil; child = child.NextSibling {
		if child.Type == html.ElementNode {
			children = append(children, child)
		}
	}
	return children
}

// htmlText 返回节点下全部文本（不插换行；<br> 两侧文本会直接相连）。
func htmlText(node *html.Node) string {
	var builder strings.Builder
	walkHTML(node, func(child *html.Node) {
		if child.Type == html.TextNode {
			builder.WriteString(child.Data)
		}
	})
	return builder.String()
}

// cleanHTMLText 归一化文本：&nbsp; 变普通空格，连续空白压成一个，去首尾空白。
func cleanHTMLText(text string) string {
	text = strings.ReplaceAll(text, "\u00a0", " ")
	return strings.Join(strings.Fields(text), " ")
}
