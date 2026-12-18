package parse

import "testing"

const sampleCourseOutlineJSON = `{
  "code": "11123301",
  "slug": "advanced-mathematics",
  "name": "高等数学",
  "nameEn": "Advanced Mathematics",
  "credit": 5,
  "dept": "071",
  "active": true,
  "hasOriginal": true,
  "source": "jx02id=5A1FC66005D2432EAFF9E674E4F06B76",
  "seq": 3,
  "outline": {
    "version": "2024版",
    "lang": "中文",
    "category": "必修",
    "teacher": "张三",
    "reviewer": "李四",
    "totalHours": "80",
    "lectureHours": "64",
    "labHours": "16",
    "pcHours": "0",
    "examType": "考试",
    "gradeMode": "百分制",
    "isSkill": "否",
    "examWeight": "0.7",
    "goals": ["目标一", "目标二", ""],
    "intro": "课程简介",
    "objectives": "教学目标",
    "contents": "教学内容",
    "ideology": "课程思政"
  },
  "chapters": [
    {"no": "第一章", "title": "函数与极限", "ideology": "家国情怀",
     "hours": {"lecture": "8", "lab": "2", "pc": "0", "practice": "", "extra": "", "total": "10"}},
    {"title": "导数"}
  ],
  "books": [
    {"title": "高等数学（上）", "editor": "张三", "isbn": "978-7-04-000000-0", "press": "高等教育出版社", "year": 2021}
  ],
  "labs": [
    {"name": "实验一", "学时": "2", "空值": null, "空串": "", "备注": "见讲义"}
  ]
}`

func TestParseCourseOutlineJSON(t *testing.T) {
	outline, err := ParseCourseOutlineJSON([]byte(sampleCourseOutlineJSON))
	if err != nil {
		t.Fatal(err)
	}
	if outline.Code != "11123301" || outline.Name != "高等数学" || outline.NameEn != "Advanced Mathematics" {
		t.Fatalf("identity = %+v", outline)
	}
	// 数字字段按文本处理（镜像里 credit 可能写成数字）。
	if outline.Credit != "5" || outline.Department != "071" {
		t.Fatalf("credit/dept = %q/%q", outline.Credit, outline.Department)
	}
	if outline.Category != "必修" || outline.Teacher != "张三" || outline.Reviewer != "李四" {
		t.Fatalf("outline meta = %+v", outline)
	}
	if outline.TotalHours != "80" || outline.LectureHours != "64" || outline.LabHours != "16" {
		t.Fatalf("hours = %q/%q/%q", outline.TotalHours, outline.LectureHours, outline.LabHours)
	}
	if outline.ExamType != "考试" || outline.GradeMode != "百分制" || outline.Version != "2024版" {
		t.Fatalf("exam/version = %+v", outline)
	}
	if outline.Intro != "课程简介" || outline.Objectives != "教学目标" {
		t.Fatalf("intro/objectives = %q/%q", outline.Intro, outline.Objectives)
	}
	if !equalStrings(outline.Goals, []string{"目标一", "目标二"}) {
		t.Fatalf("goals = %v", outline.Goals)
	}

	if len(outline.Chapters) != 2 {
		t.Fatalf("chapters = %+v", outline.Chapters)
	}
	chapter := outline.Chapters[0]
	if chapter.No != "第一章" || chapter.Title != "函数与极限" || chapter.Ideology != "家国情怀" {
		t.Fatalf("chapter[0] = %+v", chapter)
	}
	if chapter.Hours["lecture"] != "8" || chapter.Hours["lab"] != "2" || chapter.Hours["total"] != "10" {
		t.Fatalf("chapter[0].Hours = %v", chapter.Hours)
	}
	// 空值学时被丢弃；缺 hours 的章节保留空 map。
	if _, ok := chapter.Hours["practice"]; ok {
		t.Fatalf("chapter[0].Hours 不应包含空值：%v", chapter.Hours)
	}
	if outline.Chapters[1].Hours == nil || len(outline.Chapters[1].Hours) != 0 {
		t.Fatalf("chapter[1].Hours = %v", outline.Chapters[1].Hours)
	}

	if len(outline.Books) != 1 {
		t.Fatalf("books = %+v", outline.Books)
	}
	book := outline.Books[0]
	if book.Title != "高等数学（上）" || book.Editor != "张三" || book.Press != "高等教育出版社" {
		t.Fatalf("book = %+v", book)
	}
	if book.ISBN != "978-7-04-000000-0" || book.Year != "2021" {
		t.Fatalf("book isbn/year = %q/%q", book.ISBN, book.Year)
	}

	if len(outline.Labs) != 1 {
		t.Fatalf("labs = %+v", outline.Labs)
	}
	lab := outline.Labs[0]
	if lab["name"] != "实验一" || lab["学时"] != "2" || lab["备注"] != "见讲义" {
		t.Fatalf("lab = %v", lab)
	}
	if _, ok := lab["空值"]; ok {
		t.Fatalf("lab 不应包含 null 字段：%v", lab)
	}
	if _, ok := lab["空串"]; ok {
		t.Fatalf("lab 不应包含空串字段：%v", lab)
	}

	if outline.Raw == nil {
		t.Fatal("Raw 应保留原始 JSON")
	}
	if code, ok := outline.Raw["code"].(string); !ok || code != "11123301" {
		t.Fatalf("Raw[code] = %v", outline.Raw["code"])
	}
}

func TestParseCourseOutlineJSONMinimal(t *testing.T) {
	outline, err := ParseCourseOutlineJSON([]byte(`{"code":"X1","name":"某课"}`))
	if err != nil {
		t.Fatal(err)
	}
	if outline.Code != "X1" || outline.Name != "某课" {
		t.Fatalf("outline = %+v", outline)
	}
	if outline.Category != "" || outline.Intro != "" || outline.TotalHours != "" {
		t.Fatalf("outline 字段应为空：%+v", outline)
	}
	if len(outline.Chapters) != 0 || len(outline.Books) != 0 || len(outline.Labs) != 0 || len(outline.Goals) != 0 {
		t.Fatalf("列表应为空：%+v", outline)
	}
}

func TestParseCourseOutlineJSONErrors(t *testing.T) {
	cases := map[string]string{
		"空内容":     "   ",
		"非法 JSON": "{not json",
		"顶层是数组":   `[{"code":"X"}]`,
		"缺编号与名称":  `{"credit":"2","outline":{"teacher":"张三"}}`,
	}
	for name, body := range cases {
		if _, err := ParseCourseOutlineJSON([]byte(body)); err == nil {
			t.Errorf("%s：want error", name)
		}
	}
}
