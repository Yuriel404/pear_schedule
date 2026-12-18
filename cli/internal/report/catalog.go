package report

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"sync"

	"njust-cli/assets"
	"njust-cli/internal/model"
)

// Catalog 是课程类别映射库：教务课程号（或开课院系）→ 类别名。
//
// 移植自 App 的 lib/services/course_category_catalog.dart，数据来自内嵌的
// cli/assets/course_categories.json（由 tool/build_course_categories.py 从课程
// 大纲站生成）。报告优先按课程号归类，查不到才退回关键词规则，避免「球」命中
// 「地球科学」这类按字面瞎猜。
//
// 零值（或解析失败）的 Catalog 是空库：所有查询都返回未命中，调用方自然退回
// 关键词规则，报告不会因为 asset 坏了而不可用。
type Catalog struct {
	categories   []string
	byCode       map[string]int
	byDepartment map[string]int
}

var (
	catalogOnce   sync.Once
	cachedCatalog *Catalog
)

// LoadCatalog 解析内嵌的 assets/course_categories.json 并缓存；失败返回空库。
//
// 与 Dart 的 CourseCategoryCatalog.load() 同语义：只解析一次，解析失败不抛错。
func LoadCatalog() *Catalog {
	catalogOnce.Do(func() {
		cachedCatalog = ParseCatalog(assets.CourseCategoriesJSON)
	})
	return cachedCatalog
}

// ParseCatalog 解析类别库 JSON。结构不符或 JSON 损坏时返回空库（不报错）。
//
// 单独暴露是为了让测试和离线场景可以喂自定义映射，不依赖内嵌 asset。
func ParseCatalog(data []byte) *Catalog {
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.UseNumber()
	var decoded map[string]any
	if err := decoder.Decode(&decoded); err != nil || decoded == nil {
		return &Catalog{}
	}

	rawCategories, ok := decoded["categories"].([]any)
	if !ok || len(rawCategories) == 0 {
		return &Catalog{}
	}
	categories := make([]string, len(rawCategories))
	for i, item := range rawCategories {
		categories[i] = jsonText(item)
	}

	return &Catalog{
		categories:   categories,
		byCode:       readIndexMap(decoded["courses"], len(categories)),
		byDepartment: readIndexMap(decoded["departments"], len(categories)),
	}
}

// jsonText 复刻 Dart 的 `item?.toString() ?? ”`（分类名一定是字符串，这里只
// 是让结构异常的 asset 也能解析出可读值）。
func jsonText(value any) string {
	if value == nil {
		return ""
	}
	if number, ok := value.(json.Number); ok {
		return number.String()
	}
	return fmt.Sprint(value)
}

// readIndexMap 解析「名字 → categories 下标」映射。
//
// 与 Dart 实现对齐：值必须是整数（JSON 整数或可被 int.tryParse 的字符串），
// 缺项、负数、越界、空名字全部跳过；`3.0` 这种浮点写法在 Dart 里会解析失败，
// 这里也跳过。
func readIndexMap(raw any, categoryCount int) map[string]int {
	rawMap, ok := raw.(map[string]any)
	if !ok {
		return map[string]int{}
	}
	out := make(map[string]int, len(rawMap))
	for key, value := range rawMap {
		index, ok := jsonIndex(value)
		if !ok || index < 0 || index >= categoryCount {
			continue
		}
		name := strings.TrimSpace(key)
		if name == "" {
			continue
		}
		out[name] = index
	}
	return out
}

// jsonIndex 把 JSON 值转成下标：整数数字或整数数字字符串，其余（浮点、布尔、
// null、对象）视为无效，与 Dart 的 `value is int ? value : int.tryParse('$value')`
// 保持一致。
func jsonIndex(value any) (int, bool) {
	switch typed := value.(type) {
	case json.Number:
		parsed, err := typed.Int64()
		if err != nil {
			return 0, false
		}
		if parsed < 0 || parsed > int64(^uint(0)>>1) {
			return 0, false
		}
		return int(parsed), true
	case string:
		parsed, err := strconv.Atoi(typed)
		if err != nil {
			return 0, false
		}
		return parsed, true
	default:
		return 0, false
	}
}

// Categories 返回类别名表（顺序与 JSON 里的 categories 一致，只读）。
func (c *Catalog) Categories() []string {
	if c == nil {
		return nil
	}
	return c.categories
}

// IsEmpty 表示库中没有可用的课程号 / 院系映射。
func (c *Catalog) IsEmpty() bool {
	if c == nil {
		return true
	}
	return len(c.byCode) == 0 && len(c.byDepartment) == 0
}

// CategoryOfCode 按课程号查类别；查不到返回 ("", false)。
func (c *Catalog) CategoryOfCode(code string) (string, bool) {
	if c == nil {
		return "", false
	}
	key := strings.TrimSpace(code)
	if key == "" {
		return "", false
	}
	index, ok := c.byCode[key]
	if !ok || index < 0 || index >= len(c.categories) {
		return "", false
	}
	return c.categories[index], true
}

// CategoryOfDepartment 按开课院系查类别；查不到返回 ("", false)。
func (c *Catalog) CategoryOfDepartment(department string) (string, bool) {
	if c == nil {
		return "", false
	}
	key := strings.TrimSpace(department)
	if key == "" {
		return "", false
	}
	index, ok := c.byDepartment[key]
	if !ok || index < 0 || index >= len(c.categories) {
		return "", false
	}
	return c.categories[index], true
}

// 课程构成分类的兜底关键词表，顺序即优先级（先命中先归类）。
//
// 只在映射库查不到这门课的课程号时使用，所以规则刻意保守：宁可按字面判成
// 「专业课」，也不要靠单个字乱猜。与 Dart 的 _politicsKeywords 等词表逐字一致。
var (
	politicsKeywords = []string{
		"习近平",
		"马克思主义",
		"毛泽东思想",
		"中国特色社会主义",
		"思想道德与法治",
		"中国近现代史纲要",
		"形势与政策",
		"军事理论",
		"军事思想",
		"军事技能",
		"军事训练",
		"军事体育",
		"军事法",
		"军事高技术",
		"战争简史",
		"人民军队",
		"国家安全教育",
		"党史",
		"共和国史",
	}
	practiceKeywords = []string{
		"实验",
		"实习",
		"实训",
		"课程设计",
		"上机",
		"大作业",
		"毕业设计",
		"实践",
	}
	basicKeywords = []string{
		"高等数学",
		"高数",
		"线性代数",
		"概率论",
		"数理统计",
		"复变函数",
		"数理方程",
		"大学物理",
		"普通物理",
		"大学化学",
		"无机化学",
		"有机化学",
		"分析化学",
		"物理化学",
		"工程力学",
		"工程制图",
		"大学计算机",
	}
	languageKeywords = []string{
		"大学英语",
		"英语",
		"日语",
		"德语",
		"法语",
		"俄语",
		"外语",
		"汉语",
	}
	sportsKeywords = []string{
		"体育",
		"健美操",
		"瑜伽",
		"田径",
		"太极",
		"武术",
		"游泳",
		"龙舟",
		"舞龙",
		"舞狮",
		"篮球",
		"足球",
		"排球",
		"羽毛球",
		"网球",
		"乒乓球",
		"棒球",
		"垒球",
		"橄榄球",
		"高尔夫",
	}
)

// categoryFor 决定一门课的类别：映射库命中课程号时优先，否则退回课名关键词。
//
// 与 Dart 的 `categoryCatalog?.categoryOfCode(course.courseCode) ?? _categoryOf(title)`
// 等价：返回空字符串也是「命中」（asset 里 categories 含空项时），只有未命中
// 才会落到关键词规则。
func categoryFor(catalog *Catalog, course model.Course) string {
	if catalog != nil {
		if name, ok := catalog.CategoryOfCode(course.CourseCode); ok {
			return name
		}
	}
	return keywordCategory(course.Title)
}

// keywordCategory 按课名关键词归类，顺序即优先级，兜底「专业课」。
func keywordCategory(title string) string {
	if containsAny(title, politicsKeywords) {
		return "思政"
	}
	if containsAny(title, practiceKeywords) {
		return "实验实践"
	}
	if containsAny(title, basicKeywords) {
		return "数理基础"
	}
	if containsAny(title, languageKeywords) {
		return "外语"
	}
	if containsAny(title, sportsKeywords) {
		return "体育"
	}
	return "专业课"
}

func containsAny(title string, keywords []string) bool {
	for _, keyword := range keywords {
		if strings.Contains(title, keyword) {
			return true
		}
	}
	return false
}
