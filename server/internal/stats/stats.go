// Package stats 按天聚合运行计数，并持久化到 data/stats.json。
//
// 计数只在内存中累加，由主循环定期 Flush；进程退出时再写一次。
// 这样不会因为高频浏览请求每次都写盘，也能支撑趋势图与月统计。
package stats

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sort"
	"sync"
	"time"
)

// MetricNames 是当前会统计的指标。新增指标时同时补到这里，趋势接口会自动补零。
var MetricNames = []string{
	"shareCreated",
	"shareViewed",
	"icsCreated",
	"icsViewed",
	"roomCreated",
	"roomJoined",
	"roomViewed",
	"roomUpdated",
	"roomLeft",
	"wakeupImported",
	"wakeupFailed",
}

// Daily 是某一天的指标计数。
type Daily map[string]int64

// Store 是统计数据的内存缓存与持久化存储。
type Store struct {
	path  string
	mu    sync.Mutex
	daily map[string]Daily
	dirty bool
	now   func() time.Time
}

// Open 读取 stats.json；文件不存在时返回空统计。
func Open(dir string) (*Store, error) {
	path := filepath.Join(dir, "stats.json")
	store := &Store{
		path:  path,
		daily: make(map[string]Daily),
		now:   time.Now,
	}
	raw, err := os.ReadFile(path)
	if err == nil {
		var file struct {
			Daily map[string]Daily `json:"daily"`
		}
		if err := json.Unmarshal(raw, &file); err != nil {
			return nil, err
		}
		if file.Daily != nil {
			store.daily = file.Daily
		}
	} else if !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	return store, nil
}

// Add 给当天某个指标累加 delta。
func (s *Store) Add(metric string, delta int64) {
	if metric == "" || delta == 0 {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	key := s.now().Format("2006-01-02")
	day := s.daily[key]
	if day == nil {
		day = make(Daily)
		s.daily[key] = day
	}
	day[metric] += delta
	s.dirty = true
}

// Flush 把当前内存统计原子写入磁盘。没有变化时直接返回。
// 写入期间持有锁，避免定时刷新与退出刷新同时写同一个临时文件。
func (s *Store) Flush() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.dirty {
		return nil
	}
	body, err := json.MarshalIndent(struct {
		Daily map[string]Daily `json:"daily"`
	}{Daily: s.daily}, "", "  ")
	if err != nil {
		return err
	}
	temp := s.path + ".tmp"
	if err := os.WriteFile(temp, body, 0o600); err != nil {
		return err
	}
	if err := os.Rename(temp, s.path); err != nil {
		return err
	}
	s.dirty = false
	return nil
}

// DayPoint 是趋势接口中的一天。
type DayPoint struct {
	Date    string `json:"date"`
	Metrics Daily  `json:"metrics"`
}

// Trend 是趋势与本月汇总。
type Trend struct {
	Days        []DayPoint `json:"days"`
	Month       string     `json:"month"`
	MonthTotals Daily      `json:"monthTotals"`
	MonthDays   int        `json:"monthDays"`
}

// Trend 返回最近 days 天的逐日指标（从旧到新）与本月累计。
func (s *Store) Trend(days int) Trend {
	if days < 1 {
		days = 30
	}
	if days > 366 {
		days = 366
	}
	s.mu.Lock()
	now := s.now()
	snapshot := make(map[string]Daily, len(s.daily))
	for key, value := range s.daily {
		copied := make(Daily, len(value))
		for metric, count := range value {
			copied[metric] = count
		}
		snapshot[key] = copied
	}
	s.mu.Unlock()

	result := Trend{Days: make([]DayPoint, 0, days)}
	startOfToday := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location())
	for offset := days - 1; offset >= 0; offset-- {
		date := startOfToday.AddDate(0, 0, -offset).Format("2006-01-02")
		result.Days = append(result.Days, DayPoint{
			Date:    date,
			Metrics: completeDay(snapshot[date]),
		})
	}

	result.Month = now.Format("2006-01")
	result.MonthDays = now.Day()
	result.MonthTotals = make(Daily)
	for day := 1; day <= now.Day(); day++ {
		key := time.Date(now.Year(), now.Month(), day, 0, 0, 0, 0, now.Location()).Format("2006-01-02")
		for metric, count := range snapshot[key] {
			result.MonthTotals[metric] += count
		}
	}
	result.MonthTotals = completeDay(result.MonthTotals)
	return result
}

func completeDay(raw Daily) Daily {
	out := make(Daily, len(MetricNames)+len(raw))
	for _, name := range MetricNames {
		out[name] = raw[name]
	}
	for name, count := range raw {
		if _, exists := out[name]; !exists {
			out[name] = count
		}
	}
	return out
}

// Dates 返回已有数据的日期，便于排查与测试。
func (s *Store) Dates() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	dates := make([]string, 0, len(s.daily))
	for date := range s.daily {
		dates = append(dates, date)
	}
	sort.Strings(dates)
	return dates
}
