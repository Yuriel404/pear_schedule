package parse

import (
	"strings"
	"testing"
)

func TestParseOfficialCourseOutlineHTML(t *testing.T) {
	html := `<html><body>
<h2>2022 版课程教学大纲</h2>
<input name="kcbh" value="11123301">
<input name="kcmc" value="高等数学（Ⅰ）">
<input name="kcywmc" value="Advanced Mathematics">
<input name="xf" value="5">
<input name="kkdw" value="数学与统计学院">
<input name="kclb" value="理论课">
<input name="fzr" value="孙和军">
<input name="shr" value="许春根">
<input name="zxs" value="80">
<input name="khfs" value="考试">
<input name="cjjzfs" value="百分制">
<input name="khfs1" value="期末闭卷考试"><input name="cjzb1" value="50">
<input name="khfs2" value="平时作业"><input name="cjzb2" value="20">
<input name="khfs3" value=""><input name="cjzb3" value="0">
<textarea name="kcjs">课程简介</textarea>
<textarea name="jxmb">教学目标</textarea>
<textarea name="dymb">课程思政</textarea>
<textarea name="mbsm">目标一</textarea>
<textarea name="mbsm">目标二</textarea>
<table>
<tr class="kcap">
<td>1</td>
<td><textarea name="jxnr">第一章 函数</textarea><textarea name="szrrd">思政一</textarea></td>
<td><input name="jk" value="10"><input name="sy" value="2"><input name="sj" value="1"><input name="practice" value="0"><input name="kw" value="1"></td>
</tr>
<tr class="kcap">
<td>2</td>
<td><textarea name="jxnr">第二章 极限</textarea><textarea name="szrrd"></textarea></td>
<td><input name="jk" value="20"><input name="sy" value="0"><input name="sj" value="0"><input name="practice" value="0"><input name="kw" value="0"></td>
</tr>
</table>
<input name="sm" value="高等数学（上）"><input name="zz" value="同济大学"><input name="isbn" value="978-7-04-000000-0"><input name="cbs" value="高等教育出版社"><input name="cbnd" value="2020">
<input name="symc" value="函数实验"><textarea name="synr">用软件画图</textarea><input name="syxs" value="2">
<select name="sylx"><option>演示</option><option selected>上机</option></select>
</body></html>`
	outline, err := ParseOfficialCourseOutlineHTML([]byte(html), "11123301")
	if err != nil {
		t.Fatal(err)
	}
	if outline.Name != "高等数学（Ⅰ）" || outline.Credit != "5" || outline.Department != "数学与统计学院" {
		t.Fatalf("outline = %+v", outline)
	}
	if outline.Version != "2022 版" {
		t.Fatalf("version = %q", outline.Version)
	}
	if outline.ExamWeight != "期末闭卷考试 50%；平时作业 20%" {
		t.Fatalf("examWeight = %q", outline.ExamWeight)
	}
	if len(outline.Goals) != 2 {
		t.Fatalf("goals = %v", outline.Goals)
	}
	if len(outline.Chapters) != 2 || outline.Chapters[0].No != "1" || outline.Chapters[0].Hours["lecture"] != "10" {
		t.Fatalf("chapters = %+v", outline.Chapters)
	}
	if outline.Chapters[0].Hours["total"] != "14" {
		t.Fatalf("chapter total = %q", outline.Chapters[0].Hours["total"])
	}
	if outline.LectureHours != "30" || outline.LabHours != "2" || outline.PcHours != "1" {
		t.Fatalf("sums = %s/%s/%s", outline.LectureHours, outline.LabHours, outline.PcHours)
	}
	if len(outline.Books) != 1 || outline.Books[0].ISBN != "978-7-04-000000-0" {
		t.Fatalf("books = %+v", outline.Books)
	}
	if len(outline.Labs) != 1 || outline.Labs[0]["type"] != "上机" {
		t.Fatalf("labs = %+v", outline.Labs)
	}
	if !strings.Contains(outline.Intro, "课程简介") || outline.Objectives != "教学目标" {
		t.Fatalf("intro/objectives = %q/%q", outline.Intro, outline.Objectives)
	}
}

func TestParseOfficialCourseOutlineCodeMismatch(t *testing.T) {
	html := `<html><body><input name="kcbh" value="11123301"><input name="kcmc" value="高数"></body></html>`
	if _, err := ParseOfficialCourseOutlineHTML([]byte(html), "99999999"); err == nil {
		t.Fatal("expected code mismatch error")
	}
	if _, err := ParseOfficialCourseOutlineHTML([]byte(`<html></html>`), ""); err == nil {
		t.Fatal("expected empty page error")
	}
}
