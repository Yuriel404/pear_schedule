package mentor

import (
	"strings"
	"testing"
)

func TestParseColleges(t *testing.T) {
	html := `<html><body>
<a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101"><span>机械工程学院</span></a>
<a href="/open/DsDir_View.aspx?yxsh=106">计算机科学与工程学院</a>
<a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101">机械工程学院</a>
<a href="https://gs.njust.edu.cn/other.htm">其它</a>
</body></html>`
	colleges := ParseColleges([]byte(html), DirectoryURL)
	if len(colleges) != 2 {
		t.Fatalf("colleges = %+v", colleges)
	}
	if colleges[0].Name != "机械工程学院" || !strings.HasPrefix(colleges[0].URL, "https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101") {
		t.Fatalf("college[0] = %+v", colleges[0])
	}
	index := &Index{Colleges: colleges}
	if _, ok := FindCollege(index, "计算机"); !ok {
		t.Fatal("FindCollege 计算机 failed")
	}
	if _, ok := FindCollege(index, "不存在"); ok {
		t.Fatal("unexpected match")
	}
}

func TestParseRoster(t *testing.T) {
	html := `<html><body><table>
<tr><th>院系</th><th>一级学科</th><th>导师名单</th></tr>
<tr><td>计算机科学与工程学院</td><td>计算机科学与技术</td><td>博导：<a href="TutorInfo.aspx?id=1">张三</a> 硕导：<a href="/open/TutorInfo.aspx?id=2">李四</a></td></tr>
<tr><td>软件工程</td><td>硕导：<a href="TutorInfo.aspx?id=3">王五</a></td></tr>
</table></body></html>`
	roster, err := ParseRoster([]byte(html), "https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106")
	if err != nil {
		t.Fatal(err)
	}
	if len(roster) != 2 {
		t.Fatalf("roster = %+v", roster)
	}
	first := roster[0]
	if first.Department != "计算机科学与工程学院" || first.Discipline != "计算机科学与技术" || len(first.Supervisors) != 2 {
		t.Fatalf("first = %+v", first)
	}
	if !first.Supervisors[0].Doctoral || first.Supervisors[0].Name != "张三" {
		t.Fatalf("supervisor[0] = %+v", first.Supervisors[0])
	}
	if first.Supervisors[1].Doctoral || !strings.HasPrefix(first.Supervisors[1].URL, "https://gsmis.njust.edu.cn/open/") {
		t.Fatalf("supervisor[1] = %+v", first.Supervisors[1])
	}
	if roster[1].Department != "计算机科学与工程学院" || roster[1].Discipline != "软件工程" {
		t.Fatalf("second = %+v", roster[1])
	}
}

func TestParseProfile(t *testing.T) {
	html := `<html><body>
<span style="font-weight:bold">基本信息</span>
<table><tr><td style="text-align:center">姓名</td><td>张三</td><td style="text-align:center">职称</td><td>教授</td></tr></table>
<span style="font-weight:bold">研究方向</span>
<table><tr><td style="text-align:center">方向</td><td>机器学习</td></tr></table>
</body></html>`
	profile, err := ParseProfile([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	if profile.Name != "张三" {
		t.Fatalf("name = %q", profile.Name)
	}
	if len(profile.Sections) != 2 {
		t.Fatalf("sections = %+v", profile.Sections)
	}
	if profile.Sections[0].Caption != "基本信息" || len(profile.Sections[0].Fields) != 2 {
		t.Fatalf("section[0] = %+v", profile.Sections[0])
	}
	if profile.Sections[1].Fields[0].Value != "机器学习" {
		t.Fatalf("section[1] = %+v", profile.Sections[1])
	}
}

func TestParseSelection(t *testing.T) {
	html := `<html><body>
<div>互选时间：2026-08-28 17:51～2026-09-14 00:00</div>
<table>
<tr><td>导师姓名</td><td>导师研究方向</td><td>志愿顺序</td><td>导师接受</td><td>终选导师</td><td>安排方式</td></tr>
<tr><td>马晓峰</td><td></td><td>第1志愿</td><td>未知</td><td>未知</td><td>网上互选</td></tr>
</table>
</body></html>`
	selection, err := ParseSelection([]byte(html))
	if err != nil {
		t.Fatal(err)
	}
	if selection.Window != "2026-08-28 17:51～2026-09-14 00:00" {
		t.Fatalf("window = %q", selection.Window)
	}
	if len(selection.Entries) != 1 || selection.Entries[0].Mentor != "马晓峰" {
		t.Fatalf("entries = %+v", selection.Entries)
	}
	if selection.ChosenMentor() != "马晓峰" {
		t.Fatalf("chosen = %q", selection.ChosenMentor())
	}
}

func TestLooksLikeChallenge(t *testing.T) {
	if !looksLikeChallenge([]byte(`<script>var x="FSSBBIl1UgzbN7NS"</script>`)) {
		t.Fatal("challenge marker not detected")
	}
	if looksLikeChallenge([]byte(`<html>导师名单</html>`)) {
		t.Fatal("false positive")
	}
}

func TestParseIndexAndLookups(t *testing.T) {
	body := `{"generatedAt":"2026-12-13T00:00:00Z","colleges":[{"yxsh":"106","name":"计算机科学与工程学院","disciplines":4,"supervisors":207,"url":"https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106"}],"people":[{"name":"马晓峰","yxsh":"104","college":"电子工程与光电技术学院","discipline":"0809 电子科学与技术","doctoral":false,"url":"https://gsmis.njust.edu.cn/open/TutorInfo.aspx?key=1","key":"2f3a15decfcf035ebfbaf792cad4c243521c4d15"},{"name":"马晓峰","yxsh":"104","college":"电子工程与光电技术学院","discipline":"0810 信息与通信工程","doctoral":true,"url":"https://gsmis.njust.edu.cn/open/TutorInfo.aspx?key=2","key":"43e75a2077161d69ba2f079e98f5ab0a3263c0e5"}]}`
	index, err := ParseIndex([]byte(body))
	if err != nil {
		t.Fatal(err)
	}
	if len(index.Colleges) != 1 || index.Colleges[0].Supervisors != 207 {
		t.Fatalf("colleges = %+v", index.Colleges)
	}
	if college, ok := FindCollege(index, "计算机"); !ok || college.Yxsh != "106" {
		t.Fatalf("FindCollege = %+v %v", college, ok)
	}
	people := FindPeople(index, "马晓峰")
	if len(people) != 2 {
		t.Fatalf("people = %+v", people)
	}
	if key := ProfileKeyFromURL("https://njust-supervisor.njust.store/data/profile.html?key=2f3a15decfcf035ebfbaf792cad4c243521c4d15"); key != "2f3a15decfcf035ebfbaf792cad4c243521c4d15" {
		t.Fatalf("key = %q", key)
	}
	if !LooksLikeProfileKey("2f3a15decfcf035ebfbaf792cad4c243521c4d15") {
		t.Fatal("LooksLikeProfileKey false")
	}
}
