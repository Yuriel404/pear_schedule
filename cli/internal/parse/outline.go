package parse

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
)

// CourseOutline 是课程大纲镜像（`kcdg.njust.store/json/{code}.json`）的解析结果。
//
// 镜像顶层给课程基础信息（code/name/nameEn/credit/dept），`outline` 给教学大纲
// 细节，`chapters` / `books` / `labs` 是章节、教材、实验列表。字段一律是字符串：
// 源站没上传的字段就是空串，调用方按空值决定展示。
type CourseOutline struct {
	Code       string
	Name       string
	NameEn     string
	Credit     string
	Department string

	Category     string
	Teacher      string
	Reviewer     string
	TotalHours   string
	LectureHours string
	LabHours     string
	ExamType     string
	GradeMode    string
	Version      string
	Intro        string
	Objectives   string

	Goals    []string
	Chapters []OutlineChapter
	Books    []OutlineBook
	Labs     []map[string]string

	// Source 是镜像里记录的官方源地址（含 jx02id），用于打开官方完整大纲。
	Source string

	// Raw 保留镜像原始 JSON，供上游展示源站额外字段。
	Raw map[string]any `json:"raw,omitempty"`
}

// OutlineChapter 是课程大纲的一章：序号 / 标题 / 课程思政 / 各学时。
type OutlineChapter struct {
	No       string
	Title    string
	Ideology string
	Hours    map[string]string
}

// OutlineBook 是一门教材/参考书。
type OutlineBook struct {
	Title  string
	Editor string
	ISBN   string
	Press  string
	Year   string
}

// jsonText 把任意 JSON 值转成去掉首尾空白的字符串（镜像里字段类型并不严格）。
func jsonText(value any) string {
	switch v := value.(type) {
	case nil:
		return ""
	case string:
		return strings.TrimSpace(v)
	case json.Number:
		return strings.TrimSpace(v.String())
	case bool:
		if v {
			return "true"
		}
		return "false"
	case float64:
		return formatJSONFloat(v)
	default:
		return strings.TrimSpace(fmt.Sprint(v))
	}
}

func formatJSONFloat(f float64) string {
	if f == float64(int64(f)) && f > -1e15 && f < 1e15 {
		return strconv.FormatInt(int64(f), 10)
	}
	return strconv.FormatFloat(f, 'f', -1, 64)
}

func jsonMap(value any) map[string]any {
	m, _ := value.(map[string]any)
	return m
}

func jsonList(value any) []any {
	list, _ := value.([]any)
	return list
}

// jsonTextMap 把对象里的非空值转成 map[string]string（空键/空值丢弃）。
func jsonTextMap(value any) map[string]string {
	raw := jsonMap(value)
	out := make(map[string]string, len(raw))
	for key, item := range raw {
		key = strings.TrimSpace(key)
		text := jsonText(item)
		if key == "" || text == "" {
			continue
		}
		out[key] = text
	}
	return out
}

// ParseCourseOutlineJSON 解析课程大纲镜像的单课 JSON。
//
// 顶层必须是 JSON 对象；code 与 name 都为空视为无效数据（可能命中了错误页或
// 未收录课程）。outline / chapters / books / labs 缺失时对应字段为空，不算错误。
func ParseCourseOutlineJSON(body []byte) (*CourseOutline, error) {
	trimmed := bytes.TrimSpace(body)
	if len(trimmed) == 0 {
		return nil, fmt.Errorf("课程大纲数据为空")
	}
	decoder := json.NewDecoder(bytes.NewReader(trimmed))
	decoder.UseNumber()
	var payload any
	if err := decoder.Decode(&payload); err != nil {
		return nil, fmt.Errorf("课程大纲 JSON 解析失败：%w", err)
	}
	root, ok := payload.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("课程大纲顶层不是 JSON 对象")
	}

	outline := &CourseOutline{
		Code:       jsonText(root["code"]),
		Name:       jsonText(root["name"]),
		NameEn:     jsonText(root["nameEn"]),
		Credit:     jsonText(root["credit"]),
		Department: jsonText(root["dept"]),
		Source:     jsonText(root["source"]),
		Raw:        root,
	}
	if outline.Code == "" && outline.Name == "" {
		return nil, fmt.Errorf("课程大纲缺少课程编号和课程名称")
	}

	details := jsonMap(root["outline"])
	outline.Category = jsonText(details["category"])
	outline.Teacher = jsonText(details["teacher"])
	outline.Reviewer = jsonText(details["reviewer"])
	outline.TotalHours = jsonText(details["totalHours"])
	outline.LectureHours = jsonText(details["lectureHours"])
	outline.LabHours = jsonText(details["labHours"])
	outline.ExamType = jsonText(details["examType"])
	outline.GradeMode = jsonText(details["gradeMode"])
	outline.Version = jsonText(details["version"])
	outline.Intro = jsonText(details["intro"])
	outline.Objectives = jsonText(details["objectives"])

	for _, goal := range jsonList(details["goals"]) {
		if text := jsonText(goal); text != "" {
			outline.Goals = append(outline.Goals, text)
		}
	}

	for _, item := range jsonList(root["chapters"]) {
		chapter, ok := item.(map[string]any)
		if !ok {
			continue
		}
		outline.Chapters = append(outline.Chapters, OutlineChapter{
			No:       jsonText(chapter["no"]),
			Title:    jsonText(chapter["title"]),
			Ideology: jsonText(chapter["ideology"]),
			Hours:    jsonTextMap(chapter["hours"]),
		})
	}

	for _, item := range jsonList(root["books"]) {
		book, ok := item.(map[string]any)
		if !ok {
			continue
		}
		outline.Books = append(outline.Books, OutlineBook{
			Title:  jsonText(book["title"]),
			Editor: jsonText(book["editor"]),
			ISBN:   jsonText(book["isbn"]),
			Press:  jsonText(book["press"]),
			Year:   jsonText(book["year"]),
		})
	}

	// 实验列表在镜像里没有固定字段名：保留原始键值，页面按内容展示。
	for _, item := range jsonList(root["labs"]) {
		if lab, ok := item.(map[string]any); ok {
			outline.Labs = append(outline.Labs, jsonTextMap(lab))
		}
	}

	return outline, nil
}
