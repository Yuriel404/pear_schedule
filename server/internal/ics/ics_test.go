package ics

import (
	"context"
	"database/sql"
	"net/http"
	"net/url"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"njshare/internal/database"
	"njshare/internal/schedule"
)

func newTestICSDB(t *testing.T, dir string) *sql.DB {
	t.Helper()
	db, err := database.Open(filepath.Join(dir, "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	return db
}

func samplePayload() *schedule.Payload {
	return &schedule.Payload{
		Version:       1,
		Title:         "2026 秋",
		SemesterStart: "2026-08-31",
		SectionTimes: []schedule.SectionTime{
			{Section: 1, Start: "08:00", End: "08:50"},
			{Section: 2, Start: "09:00", End: "09:50"},
			{Section: 3, Start: "10:10", End: "11:00"},
		},
		Courses: []schedule.Course{
			{
				Title: "电机学", Teacher: "耿伟伟", Location: "II-405",
				DayIndex: 0, StartSection: 1, SectionCount: 2,
				Weeks: []int{1, 2},
			},
			{
				Title: "控制工程基础, 双语;测试", Location: "II-218",
				DayIndex: 2, StartSection: 3, SectionCount: 1,
				Weeks: []int{1}, Note: "带教材",
			},
		},
	}
}

func TestRenderEventsAndTimes(t *testing.T) {
	result, err := Render(samplePayload(), RenderOptions{
		Code:      "abc",
		StartDate: time.Date(2026, 8, 31, 0, 0, 0, 0, cst),
		Now:       time.Date(2026, 11, 27, 0, 0, 0, 0, time.UTC),
	})
	if err != nil {
		t.Fatalf("渲染失败：%v", err)
	}
	if result.Events != 3 {
		t.Fatalf("事件数不正确：%d", result.Events)
	}
	text := string(result.Data)
	if !strings.HasPrefix(text, "BEGIN:VCALENDAR\r\n") {
		t.Fatalf("文件头不正确：%q", text[:40])
	}
	if !strings.HasSuffix(text, "END:VCALENDAR\r\n") {
		t.Fatal("文件尾不正确")
	}
	// 第 1 周周一 08:00（东八区）等于 UTC 00:00。
	if !strings.Contains(text, "DTSTART:20260831T000000Z") {
		t.Fatalf("起始时刻不正确：\n%s", text)
	}
	if !strings.Contains(text, "DTEND:20260831T015000Z") {
		t.Fatalf("结束时刻不正确：\n%s", text)
	}
	// 第 2 周周一顺延 7 天。
	if !strings.Contains(text, "DTSTART:20260907T000000Z") {
		t.Fatalf("第 2 周日期不正确")
	}
	// 第 1 周周三（dayIndex 2）第 3 节 10:10 至 11:00，东八区折成 UTC 02:10。
	if !strings.Contains(text, "DTSTART:20260902T021000Z") {
		t.Fatalf("周三课程日期或时刻不正确：\n%s", text)
	}
	if strings.Count(text, "BEGIN:VEVENT") != 3 {
		t.Fatalf("VEVENT 数量不正确")
	}
}

func TestRenderEscapesText(t *testing.T) {
	payload := samplePayload()
	result, err := Render(payload, RenderOptions{
		StartDate: time.Date(2026, 8, 31, 0, 0, 0, 0, cst),
	})
	if err != nil {
		t.Fatalf("渲染失败：%v", err)
	}
	text := string(result.Data)
	if !strings.Contains(text, `SUMMARY:控制工程基础\, 双语\;测试`) {
		t.Fatalf("逗号与分号未转义：\n%s", text)
	}
	if !strings.Contains(text, "教师：耿伟伟") {
		t.Fatalf("说明缺少教师")
	}
}

func TestRenderFoldsLongLines(t *testing.T) {
	payload := samplePayload()
	payload.Courses[0].Title = strings.Repeat("课", 80)
	result, err := Render(payload, RenderOptions{
		StartDate: time.Date(2026, 8, 31, 0, 0, 0, 0, cst),
	})
	if err != nil {
		t.Fatalf("渲染失败：%v", err)
	}
	for _, line := range strings.Split(string(result.Data), "\r\n") {
		if len([]byte(line)) > 75 {
			t.Fatalf("存在过长的行（%d 字节）：%q", len([]byte(line)), line)
		}
	}
}

func TestRenderRejectsMissingTime(t *testing.T) {
	payload := samplePayload()
	payload.SectionTimes = nil
	if _, err := Render(payload, RenderOptions{
		StartDate: time.Date(2026, 8, 31, 0, 0, 0, 0, cst),
	}); err == nil {
		t.Fatal("缺少节次时间时应报错")
	}
}

func TestRenderRequiresStartDate(t *testing.T) {
	if _, err := Render(samplePayload(), RenderOptions{}); err == nil {
		t.Fatal("缺少开学日期时应报错")
	}
}

func TestServiceLifecycle(t *testing.T) {
	dir := t.TempDir()
	config, err := OpenStorageConfig(dir)
	if err != nil {
		t.Fatalf("读取配置失败：%v", err)
	}
	service, err := NewService(newTestICSDB(t, dir), dir, config)
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	link, err := service.Create(context.Background(), samplePayload(), CreateOptions{
		Owner:   "同学",
		TTL:     time.Minute,
		BaseURL: "https://share.example.com",
	})
	if err != nil {
		t.Fatalf("创建失败：%v", err)
	}
	if link.URL != "https://share.example.com/s/"+link.Code+".ics" {
		t.Fatalf("短链格式不正确：%s", link.URL)
	}
	data, record, err := service.Read(context.Background(), link.Code)
	if err != nil {
		t.Fatalf("读取失败：%v", err)
	}
	if record.EventCount != 3 || !strings.Contains(string(data), "BEGIN:VEVENT") {
		t.Fatalf("读取内容不正确：%d", record.EventCount)
	}
	latest, err := service.Store().Peek(link.Code)
	if err != nil {
		t.Fatalf("重新读取元数据失败：%v", err)
	}
	if latest.Views != 1 {
		t.Fatalf("浏览次数未累加：%d", latest.Views)
	}
	if err := service.Delete(context.Background(), link.Code); err != nil {
		t.Fatalf("删除失败：%v", err)
	}
	if _, _, err := service.Read(context.Background(), link.Code); err == nil {
		t.Fatal("删除后仍可读取")
	}
}

func TestServiceRejectsExpired(t *testing.T) {
	dir := t.TempDir()
	config, _ := OpenStorageConfig(dir)
	service, err := NewService(newTestICSDB(t, dir), dir, config)
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	link, err := service.Create(context.Background(), samplePayload(), CreateOptions{TTL: time.Minute})
	if err != nil {
		t.Fatalf("创建失败：%v", err)
	}
	// 直接把过期时间改到过去，避免依赖真实等待。
	record, err := service.Store().Peek(link.Code)
	if err != nil {
		t.Fatalf("读取元数据失败：%v", err)
	}
	record.ExpiresAt = time.Now().Add(-time.Minute).Unix()
	if err := service.Store().put(record); err != nil {
		t.Fatalf("改写元数据失败：%v", err)
	}
	if _, _, err := service.Read(context.Background(), link.Code); err == nil {
		t.Fatal("过期后仍可读取")
	}
}

// AWS 官方示例：GET /test.txt 的空载荷签名。
// https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
func TestSignV4MatchesAWSExample(t *testing.T) {
	target, err := url.Parse("https://examplebucket.s3.amazonaws.com/test.txt")
	if err != nil {
		t.Fatalf("URL 解析失败：%v", err)
	}
	request, err := http.NewRequest(http.MethodGet, target.String(), nil)
	if err != nil {
		t.Fatalf("构造请求失败：%v", err)
	}
	request.Header.Set("Range", "bytes=0-9")
	signTime := time.Date(2013, 5, 24, 0, 0, 0, 0, time.UTC)
	if err := signV4(request, nil, signTime, "us-east-1", "s3",
		"AKIAIOSFODNN7EXAMPLE", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"); err != nil {
		t.Fatalf("签名失败：%v", err)
	}
	want := "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"
	got := request.Header.Get("Authorization")
	if !strings.Contains(got, "Signature="+want) {
		t.Fatalf("签名不一致：\n%s\n期望包含 %s", got, want)
	}
	if !strings.Contains(got, "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date") {
		t.Fatalf("参与签名的头不正确：%s", got)
	}
}

func TestS3URLStyles(t *testing.T) {
	config := StorageConfig{
		Driver: "s3", S3Endpoint: "https://s3.example.com", S3Bucket: "bucket",
		S3Region: "auto", S3AccessKey: "key", S3SecretKey: "secret",
		S3PathPrefix: "cal",
	}
	backend, err := newS3Backend(config)
	if err != nil {
		t.Fatalf("构造失败：%v", err)
	}
	virtual := backend.urlOf("abc.ics").String()
	if virtual != "https://bucket.s3.example.com/cal/abc.ics" {
		t.Fatalf("虚拟主机风格地址不正确：%s", virtual)
	}
	config.S3ForcePathStyle = true
	backend, _ = newS3Backend(config)
	pathStyle := backend.urlOf("abc.ics").String()
	if pathStyle != "https://s3.example.com/bucket/cal/abc.ics" {
		t.Fatalf("路径风格地址不正确：%s", pathStyle)
	}
}

func TestStorageConfigMasksSecrets(t *testing.T) {
	dir := t.TempDir()
	config, err := OpenStorageConfig(dir)
	if err != nil {
		t.Fatalf("读取配置失败：%v", err)
	}
	if err := config.Update(func(value *StorageConfig) {
		value.Driver = "s3"
		value.S3Endpoint = "https://s3.example.com"
		value.S3Bucket = "bucket"
		value.S3AccessKey = "AKIAEXAMPLEKEY"
		value.S3SecretKey = "verysecretvalue"
	}); err != nil {
		t.Fatalf("保存失败：%v", err)
	}
	masked := config.Masked()
	if strings.Contains(masked.S3SecretKey, "verysecret") {
		t.Fatalf("密钥未脱敏：%s", masked.S3SecretKey)
	}
	if !strings.HasSuffix(masked.S3SecretKey, "alue") {
		t.Fatalf("脱敏格式不正确：%s", masked.S3SecretKey)
	}
	// 传入空密钥表示保持原值。
	if err := config.Update(func(value *StorageConfig) { value.S3SecretKey = "" }); err != nil {
		t.Fatalf("更新失败：%v", err)
	}
	if config.Snapshot().S3SecretKey != "verysecretvalue" {
		t.Fatalf("空密钥不应覆盖原值：%s", config.Snapshot().S3SecretKey)
	}
}
