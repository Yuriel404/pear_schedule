package share

import (
	"context"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
	"njshare/internal/schedule"
)

func testPayload(title string) *schedule.Payload {
	return &schedule.Payload{
		Title: title,
		Courses: []schedule.Course{{
			Title:        "测试课程",
			DayIndex:     0,
			StartSection: 1,
			SectionCount: 1,
			Weeks:        []int{1, 2},
		}},
	}
}

func TestStoreSwitchBackendCopiesRecords(t *testing.T) {
	dirA := t.TempDir()
	dirB := t.TempDir()
	backendA, err := contentstore.NewLocal("shares", dirA)
	if err != nil {
		t.Fatalf("创建后端 A 失败：%v", err)
	}
	backendB, err := contentstore.NewLocal("shares", dirB)
	if err != nil {
		t.Fatalf("创建后端 B 失败：%v", err)
	}
	db, err := database.Open(filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	store, err := NewStore(db, backendA)
	if err != nil {
		t.Fatalf("创建存储失败：%v", err)
	}
	first, err := store.Create(testPayload("第一份"), time.Hour, "我", "127.0.0.1", "test")
	if err != nil {
		t.Fatalf("创建第一份失败：%v", err)
	}
	if err := store.SwitchBackend(context.Background(), backendB); err != nil {
		t.Fatalf("切换后端失败：%v", err)
	}
	if store.BackendName() != "local" {
		t.Fatalf("后端名不正确：%s", store.BackendName())
	}
	second, err := store.Create(testPayload("第二份"), time.Hour, "我", "127.0.0.1", "test")
	if err != nil {
		t.Fatalf("创建第二份失败：%v", err)
	}
	reopened, err := NewStore(db, backendB)
	if err != nil {
		t.Fatalf("重新打开失败：%v", err)
	}
	for _, code := range []string{first.Code, second.Code} {
		if _, err := reopened.Peek(code); err != nil {
			t.Fatalf("新数据库连接缺少记录 %s：%v", code, err)
		}
	}
	raw, err := backendB.Get(context.Background(), PayloadObjectKey(first.Code))
	if err != nil || !strings.Contains(string(raw), "第一份") {
		t.Fatalf("正文未复制到后端 B：err=%v body=%s", err, raw)
	}
}
