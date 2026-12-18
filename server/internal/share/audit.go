package share

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// AuditEntry 是一条审计记录。
type AuditEntry struct {
	Time   int64  `json:"ts"`
	Action string `json:"action"`
	Code   string `json:"code,omitempty"`
	IP     string `json:"ip,omitempty"`
	Detail string `json:"detail,omitempty"`
}

// AuditLog 以 JSONL 追加方式记录关键操作，超过上限时截断最旧的一半。
type AuditLog struct {
	path     string
	mu       sync.Mutex
	maxLines int
}

// NewAuditLog 打开日志文件。
func NewAuditLog(dir string) (*AuditLog, error) {
	if err := os.MkdirAll(dir, 0o750); err != nil {
		return nil, err
	}
	return &AuditLog{path: filepath.Join(dir, "audit.jsonl"), maxLines: 20000}, nil
}

// Append 写一条记录。
func (l *AuditLog) Append(entry AuditEntry) {
	if entry.Time == 0 {
		entry.Time = time.Now().Unix()
	}
	body, err := json.Marshal(entry)
	if err != nil {
		return
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	file, err := os.OpenFile(l.path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o640)
	if err != nil {
		return
	}
	_, _ = file.Write(append(body, '\n'))
	_ = file.Close()
	l.trimIfNeeded()
}

func (l *AuditLog) trimIfNeeded() {
	info, err := os.Stat(l.path)
	if err != nil || info.Size() < 4<<20 {
		return
	}
	raw, err := os.ReadFile(l.path)
	if err != nil {
		return
	}
	lines := 0
	start := 0
	for i := len(raw) - 1; i >= 0; i-- {
		if raw[i] == '\n' {
			lines++
			if lines == l.maxLines/2 {
				start = i + 1
				break
			}
		}
	}
	if start == 0 {
		return
	}
	_ = os.WriteFile(l.path+".tmp", raw[start:], 0o640)
	_ = os.Rename(l.path+".tmp", l.path)
}

// AuditFilter 是审计日志筛选条件。字符串条件按包含匹配，动作按精确匹配。
type AuditFilter struct {
	Action string
	Code   string
	IP     string
	Query  string
	From   int64
	To     int64
	Limit  int
	Offset int
}

// Filter 返回符合条件的最新在前记录与总数。
func (l *AuditLog) Filter(filter AuditFilter) ([]AuditEntry, int) {
	l.mu.Lock()
	raw, err := os.ReadFile(l.path)
	l.mu.Unlock()
	if err != nil {
		return []AuditEntry{}, 0
	}
	lines := splitLines(raw)
	action := strings.ToLower(strings.TrimSpace(filter.Action))
	code := strings.ToLower(strings.TrimSpace(filter.Code))
	ip := strings.ToLower(strings.TrimSpace(filter.IP))
	query := strings.ToLower(strings.TrimSpace(filter.Query))
	matched := make([]AuditEntry, 0, len(lines))
	for _, line := range lines {
		var entry AuditEntry
		if json.Unmarshal(line, &entry) != nil {
			continue
		}
		if action != "" && strings.ToLower(entry.Action) != action {
			continue
		}
		if code != "" && !strings.Contains(strings.ToLower(entry.Code), code) {
			continue
		}
		if ip != "" && !strings.Contains(strings.ToLower(entry.IP), ip) {
			continue
		}
		if filter.From > 0 && entry.Time < filter.From {
			continue
		}
		if filter.To > 0 && entry.Time > filter.To {
			continue
		}
		if query != "" {
			haystack := strings.ToLower(entry.Action + " " + entry.Code + " " + entry.IP + " " + entry.Detail)
			if !strings.Contains(haystack, query) {
				continue
			}
		}
		matched = append(matched, entry)
	}
	// 最新在前。
	for i, j := 0, len(matched)-1; i < j; i, j = i+1, j-1 {
		matched[i], matched[j] = matched[j], matched[i]
	}
	total := len(matched)
	offset := filter.Offset
	if offset < 0 {
		offset = 0
	}
	if offset >= total {
		return []AuditEntry{}, total
	}
	end := total
	if filter.Limit > 0 && offset+filter.Limit < end {
		end = offset + filter.Limit
	}
	return matched[offset:end], total
}

// Tail 读取最近 limit 条。
func (l *AuditLog) Tail(limit int) []AuditEntry {
	l.mu.Lock()
	defer l.mu.Unlock()
	raw, err := os.ReadFile(l.path)
	if err != nil {
		return nil
	}
	lines := splitLines(raw)
	if len(lines) > limit {
		lines = lines[len(lines)-limit:]
	}
	entries := make([]AuditEntry, 0, len(lines))
	for _, line := range lines {
		var entry AuditEntry
		if json.Unmarshal(line, &entry) == nil {
			entries = append(entries, entry)
		}
	}
	// 时间倒序，最新在前。
	for i, j := 0, len(entries)-1; i < j; i, j = i+1, j-1 {
		entries[i], entries[j] = entries[j], entries[i]
	}
	return entries
}

// Stats 统计各动作次数。
func (l *AuditLog) Stats() map[string]int {
	l.mu.Lock()
	defer l.mu.Unlock()
	out := make(map[string]int)
	raw, err := os.ReadFile(l.path)
	if err != nil {
		return out
	}
	for _, line := range splitLines(raw) {
		var entry AuditEntry
		if json.Unmarshal(line, &entry) == nil && entry.Action != "" {
			out[entry.Action]++
		}
	}
	return out
}

func splitLines(raw []byte) [][]byte {
	out := make([][]byte, 0, 64)
	start := 0
	for i, b := range raw {
		if b == '\n' {
			if i > start {
				out = append(out, raw[start:i])
			}
			start = i + 1
		}
	}
	if start < len(raw) {
		out = append(out, raw[start:])
	}
	return out
}
