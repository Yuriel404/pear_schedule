package share

import (
	"testing"
)

func TestAuditFilter(t *testing.T) {
	dir := t.TempDir()
	log, err := NewAuditLog(dir)
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	log.Append(AuditEntry{Time: 100, Action: "create", Code: "abc", IP: "1.1.1.1", Detail: "课程 2"})
	log.Append(AuditEntry{Time: 200, Action: "get", Code: "abc", IP: "2.2.2.2", Detail: "读取"})
	log.Append(AuditEntry{Time: 300, Action: "get", Code: "def", IP: "1.1.1.1", Detail: "读取房间"})

	items, total := log.Filter(AuditFilter{Action: "get", Limit: 10})
	if total != 2 || len(items) != 2 {
		t.Fatalf("按动作筛选失败：total=%d items=%d", total, len(items))
	}
	if items[0].Time != 300 || items[1].Time != 200 {
		t.Fatalf("应按时间倒序：%+v", items)
	}

	items, total = log.Filter(AuditFilter{Code: "abc", From: 150, To: 250, Limit: 10})
	if total != 1 || items[0].Time != 200 {
		t.Fatalf("按时间与分享码筛选失败：%+v total=%d", items, total)
	}

	items, total = log.Filter(AuditFilter{IP: "1.1.1.1", Query: "房间", Limit: 10})
	if total != 1 || items[0].Code != "def" {
		t.Fatalf("按 IP 与关键字筛选失败：%+v total=%d", items, total)
	}

	items, total = log.Filter(AuditFilter{Limit: 1, Offset: 1})
	if total != 3 || len(items) != 1 || items[0].Time != 200 {
		t.Fatalf("分页不正确：%+v total=%d", items, total)
	}
}
