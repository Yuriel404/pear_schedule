package jwc

import (
	"context"
	"fmt"
	"net/url"
	"strconv"
	"strings"

	"njust-cli/internal/parse"
)

// 蹭课 / 教室 / 大纲三组查询用到的地址（与现有课表接口同域同前缀，代理无需改动）。
const (
	// TeacherDirectoryURL 是教师名单页：`select[name=jg0101id]` 含全部教师。
	TeacherDirectoryURL = BaseURL + "/njlgdx/kbcx/kbxx_teacher"
	// TeacherScheduleURL 是按教师查课表的 ifr 页，参数 xnxqh / jg0101id / pageIndex。
	TeacherScheduleURL = BaseURL + "/njlgdx/kbcx/kbxx_teacher_ifr"
	// ClassroomPageURL 是教室课表表单页（楼栋联动请求的 Referer）。
	ClassroomPageURL = BaseURL + "/njlgdx/kbcx/kbxx_classroom"
	// ClassroomBuildingsURL 按校区返回教学楼 JSON（dm / dmmc）。
	ClassroomBuildingsURL = BaseURL + "/njlgdx/kbcx/getJxlByAjax"
	// ClassroomScheduleURL 是按教学楼查教室课表的 ifr 页。
	ClassroomScheduleURL = BaseURL + "/njlgdx/kbcx/kbxx_classroom_ifr"
	// FreeClassroomURL 查某校区某周某天的空闲教室。
	FreeClassroomURL = BaseURL + "/njlgdx/kbxx/jsjy_query2"
	// CourseOutlineMirrorBase 是课程大纲镜像站（GitHub Pages，公开只读）。
	CourseOutlineMirrorBase = "https://kcdg.njust.store"
)

// 教师课表最多翻页数：按教师查询通常只有 1 页，这里只兜住极端情况。
const maxTeacherSchedulePages = 10

// resolveTerm 解析学期：传空时取教务当前学期（与 FetchExams 的做法一致）。
func (c *Client) resolveTerm(ctx context.Context, term string) (string, error) {
	if resolved := strings.TrimSpace(term); resolved != "" {
		return resolved, nil
	}
	_, current, err := c.Terms(ctx)
	if err != nil {
		return "", err
	}
	if strings.TrimSpace(current) == "" {
		return "", fmt.Errorf("教务没有返回当前学期")
	}
	return current, nil
}

func validateWeek(week int) error {
	if week < 1 || week > 30 {
		return fmt.Errorf("周次需在 1-30 之间，收到 %d", week)
	}
	return nil
}

// TeacherDirectory 抓取全校教师名单与院系下拉（教师名单页一次性返回，约 4190 人）。
//
// 名单是本地检索的唯一来源：一条都没解析出来视为失败（多为未登录或页面改版）。
func (c *Client) TeacherDirectory(ctx context.Context) ([]parse.TeacherRef, []parse.DepartmentRef, error) {
	page, err := c.get(ctx, TeacherDirectoryURL, TeacherDirectoryURL)
	if err != nil {
		return nil, nil, err
	}
	teachers, departments, err := parse.ParseTeacherDirectoryHTML(page)
	if err != nil {
		return nil, nil, fmt.Errorf("解析教师名单失败：%w", err)
	}
	if len(teachers) == 0 {
		return nil, nil, fmt.Errorf("未能解析到教师名单（可能未登录或页面改版）")
	}
	return teachers, departments, nil
}

// TeacherSchedule 查询某教师某学期的全部课程。
//
// 最多翻 10 页；跨页按行指纹去重，遇到空页、或与上一页完全相同时停止
// （页码越过最后一页时教务可能回第一页内容）。term 为空时取当前学期。
func (c *Client) TeacherSchedule(ctx context.Context, teacherID, term string) ([]parse.TeacherCourse, error) {
	teacher := strings.TrimSpace(teacherID)
	if teacher == "" {
		return nil, fmt.Errorf("未指定要查询的教师")
	}
	resolvedTerm, err := c.resolveTerm(ctx, term)
	if err != nil {
		return nil, err
	}

	var out []parse.TeacherCourse
	seen := map[string]bool{}
	previousFingerprint := ""
	for page := 1; page <= maxTeacherSchedulePages; page++ {
		query := url.Values{}
		query.Set("xnxqh", resolvedTerm)
		query.Set("jg0101id", teacher)
		query.Set("pageIndex", strconv.Itoa(page))
		body, err := c.get(ctx, TeacherScheduleURL+"?"+query.Encode(), TeacherDirectoryURL)
		if err != nil {
			return nil, err
		}
		pages, _, hasPager := parse.ParseTeacherPageInfo(body)
		entries, parseErr := parse.ParseTeacherScheduleHTML(body)
		if parseErr != nil {
			// 第一页连分页文案都看不到，说明整页结构不对（登录页/改版），报错；
			// 后面几页异常、或第一页有分页文案但表格结构异常，都当「没有更多」，
			// 不能让一次翻页失败把前面已拿到的课全丢掉。
			if page == 1 && !hasPager {
				return nil, fmt.Errorf("教师课表页解析失败：%w", parseErr)
			}
			break
		}
		fingerprint := teacherScheduleFingerprint(entries)
		if page > 1 && fingerprint == previousFingerprint {
			break
		}
		previousFingerprint = fingerprint
		for _, entry := range entries {
			key := teacherCourseFingerprint(entry)
			if seen[key] {
				continue
			}
			seen[key] = true
			out = append(out, entry)
		}
		if len(entries) == 0 {
			break
		}
		// 有分页文案时以它为准；没有时靠下一页「空或重复」收尾，避免漏课。
		if hasPager && page >= pages {
			break
		}
	}
	return out, nil
}

// teacherCourseFingerprint 是一行课表的指纹，用于跨页去重。
//
// 刻意不含序号（翻页后序号接着往下数，带上会把同一门课当成两行）。
func teacherCourseFingerprint(entry parse.TeacherCourse) string {
	return strings.Join([]string{
		entry.CourseName, entry.Teacher, entry.Department, entry.TimeRaw,
		entry.Location, entry.WeekRaw, entry.WeekType, entry.GroupName,
		strconv.Itoa(entry.DayIndex), strconv.Itoa(entry.StartSection),
		strconv.Itoa(entry.SectionCount),
	}, "\x1f")
}

// teacherScheduleFingerprint 是一整页课表的指纹，用于判断「翻页翻回同一页」。
func teacherScheduleFingerprint(entries []parse.TeacherCourse) string {
	var b strings.Builder
	for _, entry := range entries {
		b.WriteString(teacherCourseFingerprint(entry))
		b.WriteByte('\n')
	}
	return b.String()
}

// Buildings 取某校区的教学楼列表。
//
// campus：`01` 钟山校区 / `4y` 江阴校区（其它值原样提交，由教务判断）。
func (c *Client) Buildings(ctx context.Context, campus string) ([]parse.Building, error) {
	campus = strings.TrimSpace(campus)
	if campus == "" {
		return nil, fmt.Errorf("未指定校区（01=钟山，4y=江阴）")
	}
	body, err := c.postForm(ctx, ClassroomBuildingsURL, url.Values{"xqid": {campus}}, ClassroomPageURL)
	if err != nil {
		return nil, err
	}
	buildings, err := parse.ParseBuildingsJSON(body)
	if err != nil {
		return nil, err
	}
	return buildings, nil
}

// ClassroomSchedule 查某栋教学楼某周的全周课表（xq=1..7）。
//
// 接口没有校区参数，xqid 置空：教务按 jzwid（教学楼编号）过滤即可。
// term 为空时取当前学期；week 需在 1-30。
func (c *Client) ClassroomSchedule(ctx context.Context, buildingID, term string, week int) ([]parse.ClassroomCourse, error) {
	building := strings.TrimSpace(buildingID)
	if building == "" {
		return nil, fmt.Errorf("未指定教学楼编号")
	}
	if err := validateWeek(week); err != nil {
		return nil, err
	}
	resolvedTerm, err := c.resolveTerm(ctx, term)
	if err != nil {
		return nil, err
	}
	form := url.Values{
		"xnxqh": {resolvedTerm},
		"skyx":  {""},
		"xqid":  {""},
		"jzwid": {building},
		"zc1":   {strconv.Itoa(week)},
		"zc2":   {strconv.Itoa(week)},
		"xq":    {"1"},
		"xq2":   {"7"},
		// 空串 = 不限节次；与教务表单的「请选择」等价。
		"jc1": {""},
		"jc2": {""},
	}
	body, err := c.postForm(ctx, ClassroomScheduleURL, form, ClassroomPageURL)
	if err != nil {
		return nil, err
	}
	return parse.ParseClassroomScheduleHTML(body)
}

// FreeClassrooms 查某校区某周某天的空闲教室。
//
// campus：`01` 钟山 / `4y` 江阴；weekday 1=周一 … 7=周日；week 需在 1-30。
// term 为空时取当前学期。
func (c *Client) FreeClassrooms(ctx context.Context, campus, term string, week, weekday int) ([]parse.FreeClassroom, error) {
	campus = strings.TrimSpace(campus)
	if campus == "" {
		return nil, fmt.Errorf("未指定校区（01=钟山，4y=江阴）")
	}
	if err := validateWeek(week); err != nil {
		return nil, err
	}
	if weekday < 1 || weekday > 7 {
		return nil, fmt.Errorf("星期需在 1-7 之间，收到 %d", weekday)
	}
	resolvedTerm, err := c.resolveTerm(ctx, term)
	if err != nil {
		return nil, err
	}
	form := url.Values{
		"typewhere": {"jszq"},
		"xnxqh":     {resolvedTerm},
		"xqbh":      {campus},
		// 教学区编号：教务表单出现过 jxqbh / jnxqbh 两种拼写，空值都带上无副作用。
		"jxqbh":  {""},
		"jnxqbh": {""},
		"jxlbh":  {""},
		"jsbh":   {""},
		"jszt":   {""},
		"jc":     {""},
		"jc2":    {""},
		"bjfh":   {">"},
		"rnrs":   {"0"},
		"zc":     {strconv.Itoa(week)},
		"zc2":    {strconv.Itoa(week)},
		"xq":     {strconv.Itoa(weekday)},
		"xq2":    {strconv.Itoa(weekday)},
	}
	body, err := c.postForm(ctx, FreeClassroomURL, form, FreeClassroomURL)
	if err != nil {
		return nil, err
	}
	return parse.ParseFreeClassroomsHTML(body)
}

// CourseOutlineMirror 从镜像站读取课程大纲 JSON。
//
// 镜像按课程编号静态发布在 GitHub Pages 上：未收录的编号返回 404 的 HTML 页。
// 现有 c.get 只回包体、不回状态码，因此按「空包体 / HTML 页」区分未收录，
// 其余解析失败按数据格式异常上报。
func (c *Client) CourseOutlineMirror(ctx context.Context, code string) (*parse.CourseOutline, error) {
	trimmedCode := strings.TrimSpace(code)
	if trimmedCode == "" {
		return nil, fmt.Errorf("缺少课程编号，暂时无法查看课程大纲")
	}
	rawURL := CourseOutlineMirrorBase + "/json/" + url.PathEscape(trimmedCode) + ".json"
	body, err := c.get(ctx, rawURL, "")
	if err != nil {
		return nil, err
	}
	text := strings.TrimSpace(string(body))
	if text == "" {
		return nil, fmt.Errorf("课程大纲服务返回了空内容，请稍后重试")
	}
	if strings.HasPrefix(text, "<") {
		// 镜像站对未收录的课程返回 GitHub Pages 的「Page not found」HTML 页。
		return nil, fmt.Errorf("课程大纲库中没有找到课程编号 %s", trimmedCode)
	}
	outline, err := parse.ParseCourseOutlineJSON(body)
	if err != nil {
		return nil, fmt.Errorf("课程大纲数据格式异常：%w", err)
	}
	return outline, nil
}
