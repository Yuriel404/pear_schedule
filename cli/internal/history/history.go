// Package history 访问南理工「校史上的今天」API（history.njust.store）。
package history

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

const (
	// BaseURL 是校史 API 根地址。
	BaseURL = "https://history.njust.store"
	// TodayURL 返回今天的校史条目。
	TodayURL = BaseURL + "/api/v1/history/today"
)

// Event 是一条校史记录。
type Event struct {
	ID          int    `json:"id"`
	Date        string `json:"date"`
	Month       int    `json:"month"`
	Day         int    `json:"day"`
	Year        int    `json:"event_year"`
	Title       string `json:"title"`
	Content     string `json:"content"`
	SourceURL   string `json:"source_url"`
	PublishTime string `json:"publish_time"`
}

type apiResponse struct {
	Meta struct {
		Total       int    `json:"total"`
		Page        int    `json:"page"`
		PageSize    int    `json:"page_size"`
		TotalPages  int    `json:"total_pages"`
		HasMore     bool   `json:"has_more"`
		DataVersion string `json:"data_version"`
	} `json:"meta"`
	Data []Event `json:"data"`
}

// FetchToday 获取「校史上的今天」。
func FetchToday(ctx context.Context) ([]Event, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, TodayURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36 LiKeCheng/1.0")
	req.Header.Set("Accept", "application/json")
	client := &http.Client{Timeout: 20 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("请求校史接口失败：%w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return nil, fmt.Errorf("读取校史接口失败：%w", err)
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("校史接口返回 HTTP %d", resp.StatusCode)
	}
	return ParseToday(body)
}

// ParseToday 解析 /api/v1/history/today 的 JSON。
func ParseToday(body []byte) ([]Event, error) {
	var payload apiResponse
	if err := json.Unmarshal(body, &payload); err != nil {
		return nil, fmt.Errorf("校史接口 JSON 解析失败：%w", err)
	}
	events := payload.Data
	for i := range events {
		events[i].Title = strings.TrimSpace(events[i].Title)
		events[i].Content = strings.TrimSpace(events[i].Content)
	}
	return events, nil
}

// Summary 返回一条适合单行展示的摘要（按 rune 截断）。
func (e Event) Summary(maxRunes int) string {
	text := strings.ReplaceAll(e.Content, "\n", " ")
	text = strings.Join(strings.Fields(text), " ")
	runes := []rune(text)
	if maxRunes > 0 && len(runes) > maxRunes {
		return string(runes[:maxRunes]) + "…"
	}
	return text
}
