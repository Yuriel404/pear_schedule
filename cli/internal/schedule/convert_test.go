package schedule

import "testing"

func TestColorForStable(t *testing.T) {
	for _, title := range []string{"高等数学", "电机学", "a", "“特殊字符”", "🎓课程"} {
		c := ColorFor(title)
		found := false
		for _, p := range palette {
			if p == c {
				found = true
				break
			}
		}
		if !found {
			t.Fatalf("ColorFor(%q) = %#x not in palette", title, c)
		}
		if c != ColorFor(title) {
			t.Fatalf("ColorFor(%q) is not stable", title)
		}
	}
}
