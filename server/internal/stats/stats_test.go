package stats

import (
	"testing"
	"time"
)

func TestAddFlushAndTrend(t *testing.T) {
	dir := t.TempDir()
	store, err := Open(dir)
	if err != nil {
		t.Fatalf("打开失败：%v", err)
	}
	now := time.Date(2026, 12, 18, 10, 30, 0, 0, time.Local)
	store.now = func() time.Time { return now }
	store.Add("shareCreated", 2)
	store.Add("shareViewed", 5)
	store.Add("roomCreated", 1)
	if err := store.Flush(); err != nil {
		t.Fatalf("写入失败：%v", err)
	}

	reopened, err := Open(dir)
	if err != nil {
		t.Fatalf("重新打开失败：%v", err)
	}
	reopened.now = func() time.Time { return now }
	reopened.Add("icsCreated", 1)
	trend := reopened.Trend(3)
	if len(trend.Days) != 3 {
		t.Fatalf("天数不正确：%d", len(trend.Days))
	}
	if trend.Days[0].Date != "2026-12-16" || trend.Days[2].Date != "2026-12-18" {
		t.Fatalf("日期范围不正确：%+v", trend.Days)
	}
	if trend.Days[0].Metrics["shareCreated"] != 0 {
		t.Fatalf("空日期应补零：%+v", trend.Days[0].Metrics)
	}
	today := trend.Days[2].Metrics
	if today["shareCreated"] != 2 || today["shareViewed"] != 5 || today["roomCreated"] != 1 {
		t.Fatalf("今日统计不正确：%+v", today)
	}
	if _, ok := today["icsCreated"]; !ok {
		t.Fatalf("新增指标缺失：%+v", today)
	}
	if reopened.Dates()[0] != "2026-12-18" {
		t.Fatalf("日期索引不正确：%v", reopened.Dates())
	}
	if trend.Month != "2026-12" || trend.MonthTotals["shareCreated"] != 2 {
		t.Fatalf("月汇总不正确：%+v", trend)
	}
}
