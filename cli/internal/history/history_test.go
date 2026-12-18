package history

import (
	"strings"
	"testing"
)

func TestParseToday(t *testing.T) {
	body := `{"meta":{"total":2,"page":1,"page_size":100,"total_pages":1,"has_more":false,"query":{"date":"12-13"},"timezone":"Asia/Shanghai","data_version":"v1"},"data":[{"id":243454,"date":"12-13","month":12,"day":13,"event_year":1982,"title":"1982年12月13日，院烟火药剂研究室计划任务书下达","content":"1982年12月13日，经兵器部批准……","source_url":"https://www.njust.edu.cn/","publish_time":"2020-10-20 14:12:24.0"},{"id":243456,"date":"12-13","month":12,"day":13,"event_year":2005,"title":"2005年12月13日，大学生拼叠和平鸽","content":"2005年12月13日，一百多名学生……","source_url":"https://www.njust.edu.cn/","publish_time":"2020-10-20 14:12:24.0"}]}`
	events, err := ParseToday([]byte(body))
	if err != nil {
		t.Fatal(err)
	}
	if len(events) != 2 {
		t.Fatalf("events = %d", len(events))
	}
	if events[0].Year != 1982 || !strings.Contains(events[0].Title, "烟火药剂") {
		t.Fatalf("event[0] = %+v", events[0])
	}
	if summary := events[1].Summary(5); !strings.HasPrefix(summary, "2005年") || !strings.HasSuffix(summary, "…") {
		t.Fatalf("summary = %q", summary)
	}
}

func TestParseTodayEmpty(t *testing.T) {
	events, err := ParseToday([]byte(`{"meta":{},"data":[]}`))
	if err != nil {
		t.Fatal(err)
	}
	if len(events) != 0 {
		t.Fatalf("events = %+v", events)
	}
}
