package share

import (
	"context"
	"encoding/json"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
)

func TestLegacyJSONRecordMigratesToSQLiteAndPayloadObject(t *testing.T) {
	dir := t.TempDir()
	backend, err := contentstore.NewLocal("shares", dir)
	if err != nil {
		t.Fatalf("创建后端失败：%v", err)
	}
	payload, err := json.Marshal(testPayload("迁移课表"))
	if err != nil {
		t.Fatalf("序列化正文失败：%v", err)
	}
	code := "0123456789abcdef0123456789abcdef"
	legacy, err := json.Marshal(Record{
		Code: code, CreatedAt: time.Now().Unix(), ExpiresAt: time.Now().Add(time.Hour).Unix(),
		Owner: "旧数据", Title: "迁移课表", CourseCount: 1, Payload: payload,
	})
	if err != nil {
		t.Fatalf("序列化旧记录失败：%v", err)
	}
	if err := backend.Put(context.Background(), code+".json", legacy, "application/json; charset=utf-8"); err != nil {
		t.Fatalf("写入旧记录失败：%v", err)
	}
	db, err := database.Open(filepath.Join(dir, "njshare.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	defer db.Close()
	store, err := NewStore(db, backend)
	if err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	record, err := store.Peek(code)
	if err != nil {
		t.Fatalf("迁移后找不到记录：%v", err)
	}
	if record.PayloadKey != PayloadObjectKey(code) {
		t.Fatalf("正文键不正确：%q", record.PayloadKey)
	}
	raw, err := backend.Get(context.Background(), PayloadObjectKey(code))
	if err != nil || !strings.Contains(string(raw), "迁移课表") {
		t.Fatalf("正文对象未迁移：err=%v body=%s", err, raw)
	}
	if _, err := backend.Get(context.Background(), code+".json"); err == nil {
		t.Fatal("旧元数据文件应已删除")
	}
}
