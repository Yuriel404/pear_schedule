package snapshot

import (
	"testing"
	"time"

	"njust-cli/internal/model"
)

func testSchedule() *model.Schedule {
	s := model.NewSchedule()
	s.Courses = []model.Course{
		{Source: model.SourceRemote, Title: "高等数学", DayIndex: 0, StartSection: 1, SectionCount: 2, Weeks: []int{1, 2, 3}},
		{Source: model.SourceRemote, Title: "大学英语", DayIndex: 2, StartSection: 4, SectionCount: 2, Weeks: nil},
	}
	return s
}

func TestSnapshotRoundTrip(t *testing.T) {
	sn, err := FromSchedule(testSchedule(), "小明", time.UnixMilli(1700000000000))
	if err != nil {
		t.Fatal(err)
	}
	code, err := sn.Encode()
	if err != nil {
		t.Fatal(err)
	}
	if len(code) <= len(Prefix) || code[:6] != Prefix {
		t.Fatalf("code missing prefix: %q", code)
	}
	decoded, err := Decode(code)
	if err != nil {
		t.Fatal(err)
	}
	if decoded.Owner != "小明" || decoded.CreatedAt != 1700000000000 {
		t.Fatalf("decoded meta = %+v", decoded)
	}
	if len(decoded.Courses) != 2 {
		t.Fatalf("courses = %d", len(decoded.Courses))
	}
	if decoded.Courses[0].StartSection != 0 {
		t.Fatalf("snapshot startSection should be 0-based, got %d", decoded.Courses[0].StartSection)
	}
	back := decoded.ToSchedule()
	if back.Courses[0].StartSection != 1 {
		t.Fatalf("round-trip startSection = %d, want 1", back.Courses[0].StartSection)
	}
	if len(back.Courses[0].Weeks) != 3 {
		t.Fatalf("round-trip weeks = %v", back.Courses[0].Weeks)
	}
}

func TestDecodeRejectsBadInput(t *testing.T) {
	for _, raw := range []string{"", "hello", "NJSC1:@@@", "NJSC1:" + "e30"} {
		if _, err := Decode(raw); err == nil {
			t.Fatalf("expected error for %q", raw)
		}
	}
}

func TestColorForStable(t *testing.T) {
	for _, title := range []string{"高等数学", "测试", "a", "“特殊字符”", "🎓课程"} {
		c := colorFor(title)
		found := false
		for _, p := range palette {
			if p == c {
				found = true
				break
			}
		}
		if !found {
			t.Fatalf("colorFor(%q) = %#x not in palette", title, c)
		}
		if c != colorFor(title) {
			t.Fatalf("colorFor(%q) is not stable", title)
		}
	}
}

func TestCommonFreeSlots(t *testing.T) {
	a, _ := FromSchedule(testSchedule(), "A", time.Now())
	b := &Snapshot{Owner: "B", Courses: []Course{
		{Title: "物理", DayIndex: 0, StartSection: 0, SectionCount: 2, Weeks: []int{1}},
	}}
	slots := CommonFreeSlots([]*Snapshot{a, b}, 1, 13)
	if len(slots) == 0 {
		t.Fatal("no free slots")
	}
	// 周一 1-2 节被两人占用，第一段空闲应从第 3 节开始。
	first := slots[0]
	if first.DayIndex != 0 || first.StartSection != 3 || first.SectionCount != 11 {
		t.Fatalf("first free slot = %+v", first)
	}
}
