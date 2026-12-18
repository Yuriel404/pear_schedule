package ics

import "testing"

func TestValidateUploadedICS(t *testing.T) {
	valid := []byte("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:a@example.com\r\n" +
		"DESCRIPTION:普通课程链接 https://example.com/课程\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
	if count, err := validateUploadedICS(valid); err != nil || count != 1 {
		t.Fatalf("合法日历应通过：count=%d err=%v", count, err)
	}
	cases := map[string][]byte{
		"nul":          append([]byte("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\n"), 0, 'x'),
		"trailing":     []byte("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n<script>alert(1)</script>"),
		"attach":       []byte("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nATTACH:https://evil.example/a.exe\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"),
		"no-event":     []byte("BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n"),
		"no-end":       []byte("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nEND:VEVENT\r\n"),
		"wrong-prefix": []byte("<html>BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nEND:VEVENT\r\nEND:VCALENDAR"),
	}
	for name, data := range cases {
		if _, err := validateUploadedICS(data); err == nil {
			t.Fatalf("%s 应被拒绝", name)
		}
	}
}
