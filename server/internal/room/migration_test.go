package room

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

func TestLegacyRoomJSONMigratesToSQLite(t *testing.T) {
	dir := t.TempDir()
	backend, err := contentstore.NewLocal("rooms", dir)
	if err != nil {
		t.Fatalf("创建后端失败：%v", err)
	}
	legacy := Room{
		Code: "12345678", CreatedAt: time.Now().Unix(), ExpiresAt: time.Now().Add(time.Hour).Unix(),
		OwnerID: "owner1",
		Members: []Member{{
			ID: "owner1", Nickname: "我", JoinedAt: time.Now().Unix(), UpdatedAt: time.Now().Unix(),
			TokenHash: hashToken("token"), Snapshot: sampleSnapshot("迁移快照"),
		}},
	}
	body, _ := json.Marshal(legacy)
	if err := backend.Put(context.Background(), "12345678.json", body, "application/json; charset=utf-8"); err != nil {
		t.Fatalf("写入旧房间失败：%v", err)
	}
	db, err := database.Open(filepath.Join(dir, "njshare.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	defer db.Close()
	service, err := NewService(db, func() time.Duration { return time.Hour }, backend)
	if err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	view, err := service.Get(legacy.Code)
	if err != nil {
		t.Fatalf("读取迁移房间失败：%v", err)
	}
	if len(view.Members) != 1 || view.Members[0].SnapshotKey == "" {
		t.Fatalf("成员快照未迁移：%+v", view)
	}
	raw, err := service.ReadSnapshot(context.Background(), view.Members[0].SnapshotKey)
	if err != nil || !strings.Contains(string(raw), "迁移快照") {
		t.Fatalf("快照对象内容异常：err=%v body=%s", err, raw)
	}
	if _, err := backend.Get(context.Background(), legacy.Code+".json"); err == nil {
		t.Fatal("旧房间 JSON 应已删除")
	}
}

func TestListAndStats(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, err := service.Create("甲乙", sampleSnapshot("课"))
	if err != nil {
		t.Fatalf("创建失败：%v", err)
	}
	if _, err := service.Join(created.Code, "丙丁", sampleSnapshot("课")); err != nil {
		t.Fatalf("加入失败：%v", err)
	}
	items, total := service.List("丙", 0, 10)
	if total != 1 || len(items) != 1 || items[0].Members != 2 || !strings.Contains(items[0].Nicknames, "丙丁") {
		t.Fatalf("列表结果异常：total=%d items=%+v", total, items)
	}
	items, total = service.List("%", 0, 10)
	if total != 0 || len(items) != 0 {
		t.Fatalf("LIKE 通配符应按字面量处理：total=%d items=%+v", total, items)
	}
	stats := service.Stats()
	if stats.Rooms != 1 || stats.Members != 2 || stats.Active != 1 {
		t.Fatalf("统计结果异常：%+v", stats)
	}
}
