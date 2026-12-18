package campus

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// newExperimentTestServer 起一个假 syjx/ehall2 服务，并返回 BaseURL 指向它的客户端。
func newExperimentTestServer(
	t *testing.T,
	handler func(t *testing.T, w http.ResponseWriter, r *http.Request, baseURL string),
) (*httptest.Server, *ExperimentService) {
	t.Helper()
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handler(t, w, r, server.URL)
	}))
	t.Cleanup(server.Close)
	service := NewExperimentService()
	service.BaseURL = server.URL
	return server, service
}

// writeExperimentJSON 写一段 JSON 假响应。
func writeExperimentJSON(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

// writeExperimentHTML 写一段 HTML 假响应。
func writeExperimentHTML(t *testing.T, w http.ResponseWriter, body string) {
	t.Helper()
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	if _, err := w.Write([]byte(body)); err != nil {
		t.Errorf("写入假响应失败：%v", err)
	}
}

// experimentTaskRows 是一份合成的实验任务表（含 <br> 换行与未排课行）。
const experimentTaskRows = `<tr>
	<th>编号</th><th>实验名称</th><th>学时</th><th>实验教师</th>
	<th>实验时间及报告提交截止日期</th><th>实验地点</th><th>操作</th><th>考核</th>
</tr>
<tr>
	<td>1</td><td>伯努利实验</td><td>2</td><td>张三</td>
	<td>2026-10-26<br>20:40-22:10 第10周星期一13-晚上2节<br>(实验:2026-11-30)</td>
	<td>401栋209</td><td>完成</td><td>预习报告 实验报告</td>
</tr>
<tr>
	<td>2</td><td>未排课实验</td><td>2</td><td></td><td></td><td></td>
	<td>未开课</td><td>预习报告</td>
</tr>
<tr>
	<td>3</td><td>单数字分钟实验</td><td>2</td><td>李四</td>
	<td>2026-11-11<br>9:0-10:0 第12周星期三11-12节<br>(实验:2026-11-30)</td>
	<td>鼎新楼</td><td></td><td></td>
</tr>`

// experimentPage 生成带表单、下拉框与任务表的实验任务页。
func experimentPage(rows string) string {
	return `<!DOCTYPE html><html><body><form method="post" action="./xkkebiao.aspx?sid=SID-1&amp;screen=SCR-1">
<input type="hidden" name="__VIEWSTATE" value="VS-1" />
<input type="hidden" name="__VIEWSTATEGENERATOR" value="VG-1" />
<select name="ddlxq"><option selected value="2026-2027-1">2026-2027-1夏秋学期</option></select>
<select name="ddlkc"><option selected value="0">[未完成][01022201]工程流体力学基础:2学分4学时</option></select>
<table>` + rows + `</table></form></body></html>`
}

func TestNewExperimentServiceDefaults(t *testing.T) {
	service := NewExperimentService()
	if service.BaseURL != DefaultExperimentBaseURL {
		t.Fatalf("BaseURL = %q, want %q", service.BaseURL, DefaultExperimentBaseURL)
	}
	if service.HTTP == nil {
		t.Fatal("HTTP 客户端不应为 nil")
	}
	if service.HTTP.Timeout != experimentTimeout {
		t.Fatalf("HTTP 超时 = %v, want %v", service.HTTP.Timeout, experimentTimeout)
	}
}

func TestExperimentListSuccess(t *testing.T) {
	_, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		if r.Method != http.MethodGet {
			t.Errorf("method = %s, want GET", r.Method)
		}
		if r.URL.Path != "/student/xkkebiao.aspx" {
			t.Errorf("path = %s", r.URL.Path)
		}
		if got := r.URL.Query().Get("sid"); got != "SID-1" {
			t.Errorf("sid = %q", got)
		}
		if got := r.URL.Query().Get("screen"); got != "SCR-1" {
			t.Errorf("screen = %q", got)
		}
		if got := r.Header.Get("Accept"); !strings.Contains(got, "text/html") {
			t.Errorf("Accept = %q", got)
		}
		if !strings.Contains(r.Header.Get("User-Agent"), "Chrome") {
			t.Errorf("User-Agent 应伪装成桌面 Chrome，得到 %q", r.Header.Get("User-Agent"))
		}
		writeExperimentHTML(t, w, experimentPage(experimentTaskRows))
	})
	service.sid = "SID-1"
	service.screen = "SCR-1"
	service.loggedIn = true

	tasks, err := service.List(context.Background())
	if err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if len(tasks) != 3 {
		t.Fatalf("len(tasks) = %d, want 3", len(tasks))
	}

	first := tasks[0]
	if first.CourseCode != "01022201" || first.CourseName != "工程流体力学基础" {
		t.Errorf("课程信息 = %q/%q", first.CourseCode, first.CourseName)
	}
	if first.Index != "1" || first.Name != "伯努利实验" || first.Hours != "2" || first.Teacher != "张三" {
		t.Errorf("实验基本信息不对：%+v", first)
	}
	if first.Location != "401栋209" {
		t.Errorf("Location = %q", first.Location)
	}
	if first.When != "2026-10-26 20:40-22:10 第10周星期一13-晚上2节 (实验:2026-11-30)" {
		t.Errorf("When 原文 = %q", first.When)
	}
	if first.Date != "2026-10-26" || first.StartTime != "20:40" || first.EndTime != "22:10" {
		t.Errorf("日期/时刻解析不对：%+v", first)
	}
	if first.Week != 10 || first.Weekday != 1 {
		t.Errorf("周次/星期解析不对：week=%d weekday=%d", first.Week, first.Weekday)
	}
	if first.Deadline != "2026-11-30" {
		t.Errorf("Deadline = %q", first.Deadline)
	}
	if !first.Done {
		t.Error("操作列为「完成」时 Done 应为 true")
	}

	unscheduled := tasks[1]
	if unscheduled.Date != "" || unscheduled.StartTime != "" || unscheduled.EndTime != "" {
		t.Errorf("未排课实验不应有日期/时刻：%+v", unscheduled)
	}
	if unscheduled.Week != 0 || unscheduled.Weekday != 0 || unscheduled.Deadline != "" {
		t.Errorf("未排课实验的周次/星期/截止日期应为零值：%+v", unscheduled)
	}
	if unscheduled.Done {
		t.Error("操作列为「未开课」时 Done 应为 false")
	}

	oddClock := tasks[2]
	if oddClock.StartTime != "09:00" || oddClock.EndTime != "10:00" {
		t.Errorf("单位数分钟应补零：%q-%q", oddClock.StartTime, oddClock.EndTime)
	}
	if oddClock.Week != 12 || oddClock.Weekday != 3 {
		t.Errorf("第三行周次/星期解析不对：week=%d weekday=%d", oddClock.Week, oddClock.Weekday)
	}
}

func TestExperimentListEmptyTable(t *testing.T) {
	_, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeExperimentHTML(t, w, experimentPage(
			`<tr><th>编号</th><th>实验名称</th><th>学时</th><th>实验教师</th>
			<th>实验时间及报告提交截止日期</th><th>实验地点</th><th>操作</th></tr>`,
		))
	})
	service.sid = "SID-1"
	service.screen = "SCR-1"
	service.loggedIn = true

	tasks, err := service.List(context.Background())
	if err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if len(tasks) != 0 {
		t.Fatalf("len(tasks) = %d, want 0", len(tasks))
	}
	if tasks == nil {
		t.Fatal("空结果应返回空切片而不是 nil")
	}
}

func TestExperimentListSessionExpired(t *testing.T) {
	_, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeExperimentHTML(t, w,
			`<script language=javascript>alert('您已长时间没有操作本系统，请重新登陆');top.location.href='../login.aspx';</script>`)
	})
	service.sid = "SID-1"
	service.screen = "SCR-1"
	service.loggedIn = true

	_, err := service.List(context.Background())
	if !errors.Is(err, ErrExperimentSessionExpired) {
		t.Fatalf("err = %v, want ErrExperimentSessionExpired", err)
	}
}

func TestExperimentListNotLoggedIn(t *testing.T) {
	service := NewExperimentService()
	_, err := service.List(context.Background())
	if err == nil || !strings.Contains(err.Error(), "AutoLogin") {
		t.Fatalf("未登录时应提示先 AutoLogin，得到 %v", err)
	}
}

func TestExperimentListPostbackCourse(t *testing.T) {
	_, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, _ string) {
		if r.URL.Path != "/student/xkkebiao.aspx" {
			t.Errorf("path = %s", r.URL.Path)
		}
		switch r.Method {
		case http.MethodGet:
			// 首屏只有下拉框，没有任务表。
			writeExperimentHTML(t, w, `<!DOCTYPE html><html><body><form method="post" action="./xkkebiao.aspx?sid=SID-1&amp;screen=SCR-1">
<input type="hidden" name="__VIEWSTATE" value="VS-1" />
<input type="hidden" name="__VIEWSTATEGENERATOR" value="VG-1" />
<select name="ddlxq"><option selected value="2026-2027-1">2026-2027-1夏秋学期</option></select>
<select name="ddlkc">
	<option value="0">[未完成][01022201]工程流体力学基础:2学分4学时</option>
	<option value="36199" selected>[未完成][01026301]控制工程基础:3学分6学时</option>
</select>
<table><tr><td>暂无数据</td></tr></table></form></body></html>`)
		case http.MethodPost:
			if err := r.ParseForm(); err != nil {
				t.Errorf("回发表单解析失败：%v", err)
				return
			}
			if got := r.PostForm.Get("__EVENTTARGET"); got != "ddlkc" {
				t.Errorf("__EVENTTARGET = %q, want ddlkc", got)
			}
			if got := r.PostForm.Get("__VIEWSTATE"); got != "VS-1" {
				t.Errorf("__VIEWSTATE = %q, want VS-1", got)
			}
			if got := r.PostForm.Get("ddlkc"); got != "36199" {
				t.Errorf("ddlkc = %q, want 36199（当前选中课程）", got)
			}
			// 回发后出现的任务表属于「控制工程基础」这门课。
			writeExperimentHTML(t, w, `<!DOCTYPE html><html><body>
<form method="post" action="./xkkebiao.aspx?sid=SID-1&amp;screen=SCR-1">
<select name="ddlkc"><option selected value="36199">[未完成][01026301]控制工程基础:3学分6学时</option></select>
<table><tr><th>编号</th><th>实验名称</th><th>学时</th><th>实验教师</th>
<th>实验时间及报告提交截止日期</th><th>实验地点</th><th>操作</th></tr>
<tr><td>1</td><td>控制系统实验</td><td>2</td><td>王五</td>
<td>2026-12-01<br>14:00-15:35 第14周星期二5-6节<br>(实验:2026-12-10)</td>
<td>鼎新楼301</td><td>完成</td></tr></table></form></body></html>`)
		default:
			t.Errorf("未预期的方法：%s", r.Method)
		}
	})
	service.sid = "SID-1"
	service.screen = "SCR-1"
	service.loggedIn = true

	tasks, err := service.List(context.Background())
	if err != nil {
		t.Fatalf("List 失败：%v", err)
	}
	if len(tasks) != 1 {
		t.Fatalf("len(tasks) = %d, want 1", len(tasks))
	}
	if tasks[0].CourseCode != "01026301" || tasks[0].CourseName != "控制工程基础" {
		t.Errorf("回发后应使用新的课程标签：%+v", tasks[0])
	}
	if tasks[0].Name != "控制系统实验" || tasks[0].Date != "2026-12-01" {
		t.Errorf("回发后任务解析不对：%+v", tasks[0])
	}
}

func TestExperimentListNoTaskTable(t *testing.T) {
	_, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		writeExperimentHTML(t, w, `<html><body><table><tr><td>没有表头</td></tr></table></body></html>`)
	})
	service.sid = "SID-1"
	service.screen = "SCR-1"
	service.loggedIn = true

	_, err := service.List(context.Background())
	if err == nil || !strings.Contains(err.Error(), "没有找到实验任务表") {
		t.Fatalf("找不到任务表应返回明确错误，得到 %v", err)
	}
}

func TestExperimentAutoLoginSuccess(t *testing.T) {
	server, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver/login":
			if cookie := cookieValueFromRequest(r, "CASTGC"); cookie != "TGT-test" {
				t.Errorf("换票请求没带 CASTGC，得到 %q", cookie)
			}
			if got := r.URL.Query().Get("service"); !strings.Contains(got, "/login") {
				t.Errorf("service = %q，应指向 ehall2 登录", got)
			}
			http.Redirect(w, r, base+"/login", http.StatusFound)
		case "/login":
			writeExperimentHTML(t, w, `<html><body>ehall2 首页</body></html>`)
		case "/getLoginUserAndGuest":
			if got := r.Header.Get("X-Requested-With"); got != "XMLHttpRequest" {
				t.Errorf("X-Requested-With = %q", got)
			}
			writeExperimentJSON(t, w, `{"data":{"wid":"26900L33"}}`)
		case "/serviceShow":
			if got := r.URL.Query().Get("serviceId"); got != experimentServiceID {
				t.Errorf("serviceId = %q", got)
			}
			// serviceUrl 里的 &amp; 需要还原成 &，参数名 amp_sec_version_ 保留。
			serviceURL := base + "/casLogin.aspx?gid_=gid-1&amp_sec_version_=1"
			writeExperimentJSON(t, w, fmt.Sprintf(`{"data":{"grantData":[{"serviceUrl":%q}]}}`, serviceURL))
		case "/casLogin.aspx":
			if r.URL.Query().Get("ticket") == "" {
				// 首次进来带 gid_ 与 amp_sec_version_（已由 &amp; 还原成 &）。
				if r.URL.Query().Get("amp_sec_version_") != "1" {
					t.Errorf("&amp; 未还原成 &，实际查询串 %q", r.URL.RawQuery)
				}
				http.Redirect(w, r, base+"/casLogin.aspx?gid_=gid-1&ticket=ST-1", http.StatusFound)
				return
			}
			http.Redirect(w, r, base+"/student/xsDefault.aspx?sid=SID-7&screen=SCR-9", http.StatusFound)
		case "/student/xsDefault.aspx":
			writeExperimentHTML(t, w, `<html><body><iframe src="/student/xs_left.aspx?sid=SID-7&amp;screen=SCR-9"></iframe></body></html>`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	service.ehall2BaseURL = server.URL
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	if err := service.AutoLogin(context.Background(), jar); err != nil {
		t.Fatalf("AutoLogin 失败：%v", err)
	}
	if !service.loggedIn || service.sid != "SID-7" || service.screen != "SCR-9" {
		t.Fatalf("登录状态 = %v，sid = %q，screen = %q", service.loggedIn, service.sid, service.screen)
	}
	if service.jar == nil {
		t.Fatal("AutoLogin 后应记住注入的 CookieJar")
	}
}

func TestExperimentAutoLoginWithoutCastgc(t *testing.T) {
	var calls int
	server, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, _ *http.Request, _ string) {
		calls++
	})
	service.idsBaseURL = server.URL + "/authserver"
	service.ehall2BaseURL = server.URL
	err := service.AutoLogin(context.Background(), newTestCookieJar(t))
	if !errors.Is(err, ErrExperimentSessionExpired) {
		t.Fatalf("err = %v, want ErrExperimentSessionExpired", err)
	}
	if calls != 0 {
		t.Fatalf("缺少 CASTGC 时不应发请求，实际 %d 次", calls)
	}
}

func TestExperimentAutoLoginNoEhallUser(t *testing.T) {
	server, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver/login":
			http.Redirect(w, r, base+"/login", http.StatusFound)
		case "/login":
			writeExperimentHTML(t, w, `<html><body>ehall2</body></html>`)
		case "/getLoginUserAndGuest":
			writeExperimentJSON(t, w, `{"data":{"wid":null}}`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	service.ehall2BaseURL = server.URL
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	err := service.AutoLogin(context.Background(), jar)
	if !errors.Is(err, ErrExperimentSessionExpired) {
		t.Fatalf("err = %v, want ErrExperimentSessionExpired", err)
	}
}

func TestExperimentAutoLoginNoServiceURL(t *testing.T) {
	server, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver/login":
			http.Redirect(w, r, base+"/login", http.StatusFound)
		case "/login":
			writeExperimentHTML(t, w, `<html><body>ehall2</body></html>`)
		case "/getLoginUserAndGuest":
			writeExperimentJSON(t, w, `{"data":{"wid":"26900L33"}}`)
		case "/serviceShow":
			writeExperimentJSON(t, w, `{"data":{"grantData":[]}}`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	service.ehall2BaseURL = server.URL
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	err := service.AutoLogin(context.Background(), jar)
	if !errors.Is(err, ErrExperimentSessionExpired) {
		t.Fatalf("err = %v, want ErrExperimentSessionExpired", err)
	}
}

func TestExperimentAutoLoginLandingExpired(t *testing.T) {
	server, service := newExperimentTestServer(t, func(t *testing.T, w http.ResponseWriter, r *http.Request, base string) {
		switch r.URL.Path {
		case "/authserver/login":
			http.Redirect(w, r, base+"/login", http.StatusFound)
		case "/login":
			writeExperimentHTML(t, w, `<html><body>ehall2</body></html>`)
		case "/getLoginUserAndGuest":
			writeExperimentJSON(t, w, `{"data":{"wid":"26900L33"}}`)
		case "/serviceShow":
			writeExperimentJSON(t, w, fmt.Sprintf(`{"data":{"grantData":[{"serviceUrl":%q}]}}`, base+"/casLogin.aspx"))
		case "/casLogin.aspx":
			writeExperimentHTML(t, w, `<script>alert('您已长时间没有操作本系统，请重新登陆');</script>`)
		default:
			t.Errorf("未预期的请求：%s", r.URL.Path)
		}
	})
	service.idsBaseURL = server.URL + "/authserver"
	service.ehall2BaseURL = server.URL
	jar := newTestCookieJar(t)
	seedCASTGC(t, jar, service.idsBaseURL)

	err := service.AutoLogin(context.Background(), jar)
	if !errors.Is(err, ErrExperimentSessionExpired) {
		t.Fatalf("err = %v, want ErrExperimentSessionExpired", err)
	}
}

func TestExperimentAutoLoginNilJar(t *testing.T) {
	service := NewExperimentService()
	if err := service.AutoLogin(context.Background(), nil); err == nil {
		t.Fatal("jar 为 nil 时应返回错误")
	}
}
