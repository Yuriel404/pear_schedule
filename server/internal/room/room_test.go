package room

import (
	"context"
	"encoding/json"
	"path/filepath"
	"regexp"
	"testing"
	"time"

	"njshare/internal/contentstore"
	"njshare/internal/database"
)

func sampleSnapshot(title string) Snapshot {
	return Snapshot{
		Owner:   "我",
		Created: time.Now().UnixMilli(),
		Courses: []SnapshotCourse{
			{Title: title, Day: 0, Start: 0, Count: 2, Weeks: []int{1, 2}},
		},
	}
}

func newTestService(t *testing.T, ttl time.Duration) *Service {
	t.Helper()
	dir := t.TempDir()
	db, err := database.Open(filepath.Join(dir, "test.db"))
	if err != nil {
		t.Fatalf("打开数据库失败：%v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	backend, err := contentstore.NewLocal("rooms", dir)
	if err != nil {
		t.Fatalf("创建快照后端失败：%v", err)
	}
	service, err := NewService(db, func() time.Duration { return ttl }, backend)
	if err != nil {
		t.Fatalf("初始化失败：%v", err)
	}
	return service
}

func TestCreateGeneratesSixDigitCode(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, err := service.Create("我", sampleSnapshot("电机学"))
	if err != nil {
		t.Fatalf("创建失败：%v", err)
	}
	if !regexp.MustCompile(`^\d{8}$`).MatchString(created.Code) {
		t.Fatalf("房间号不是 8 位数字：%s", created.Code)
	}
	if len(created.Token) != 48 {
		t.Fatalf("令牌长度不正确：%d", len(created.Token))
	}
	if created.Room.OwnerID != created.MemberID {
		t.Fatalf("创建者不是房主")
	}
	if len(created.Room.Members) != 1 || !created.Room.Members[0].Owner {
		t.Fatalf("成员列表不正确：%+v", created.Room.Members)
	}
}

func TestPasswordProtectedRoom(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, err := service.CreateAs("我", sampleSnapshot("电机学"), "", "", "1234")
	if err != nil {
		t.Fatalf("创建带密码房间失败：%v", err)
	}
	if !created.Room.HasPassword {
		t.Fatal("房间应标记为有密码")
	}
	if _, err := service.JoinAs(created.Code, "同学", sampleSnapshot("课"), "", "", "0000"); err != ErrWrongPIN {
		t.Fatalf("错误密码未被拒绝：%v", err)
	}
	joined, err := service.JoinAs(created.Code, "同学", sampleSnapshot("课"), "", "", "1234")
	if err != nil {
		t.Fatalf("正确密码加入失败：%v", err)
	}
	if _, err := service.GetForMember(created.Code, created.MemberID, created.Token); err != nil {
		t.Fatalf("成员令牌读取失败：%v", err)
	}
	if _, err := service.GetForMember(created.Code, "", ""); err != ErrForbidden {
		t.Fatalf("未带成员令牌应被拒绝：%v", err)
	}
	if _, err := service.GetForMember(created.Code, joined.MemberID, joined.Token); err != nil {
		t.Fatalf("新成员令牌读取失败：%v", err)
	}
}

func TestJoinAndGet(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	joined, err := service.Join(created.Code, "同学", sampleSnapshot("人工智能基础"))
	if err != nil {
		t.Fatalf("加入失败：%v", err)
	}
	if joined.MemberID == created.MemberID {
		t.Fatalf("成员 ID 重复")
	}
	view, err := service.Get(created.Code)
	if err != nil {
		t.Fatalf("读取失败：%v", err)
	}
	if len(view.Members) != 2 {
		t.Fatalf("成员数不正确：%d", len(view.Members))
	}
	if view.Members[1].Nickname != "同学" {
		t.Fatalf("昵称顺序或内容不正确：%+v", view.Members)
	}
}

func TestJoinRejectsDuplicateNickname(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	if _, err := service.Join(created.Code, "我", sampleSnapshot("人工智能基础")); err != ErrNicknameTaken {
		t.Fatalf("重复昵称未被拒绝：%v", err)
	}
}

func TestJoinRejectsFullRoom(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("成员0", sampleSnapshot("课"))
	for index := 1; index < MaxMembers; index++ {
		if _, err := service.Join(created.Code, "成员"+itoa(index), sampleSnapshot("课")); err != nil {
			t.Fatalf("第 %d 位成员加入失败：%v", index, err)
		}
	}
	if _, err := service.Join(created.Code, "多余的人", sampleSnapshot("课")); err != ErrFull {
		t.Fatalf("超出人数上限未被拒绝：%v", err)
	}
}

func TestUpdateRequiresToken(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	next := sampleSnapshot("电机学（改）")
	if _, err := service.Update(created.Code, created.MemberID, "错误令牌", nil, &next); err != ErrForbidden {
		t.Fatalf("错误令牌未被拒绝：%v", err)
	}
	view, err := service.Update(created.Code, created.MemberID, created.Token, nil, &next)
	if err != nil {
		t.Fatalf("更新失败：%v", err)
	}
	raw, err := service.ReadSnapshot(context.Background(), view.Members[0].SnapshotKey)
	if err != nil {
		t.Fatalf("读取更新后的快照失败：%v", err)
	}
	var saved Snapshot
	if err := json.Unmarshal(raw, &saved); err != nil {
		t.Fatalf("解析更新后的快照失败：%v", err)
	}
	if saved.Courses[0].Title != "电机学（改）" {
		t.Fatalf("快照未更新")
	}
}

func TestOwnerLeavingTransfersOwnership(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	joined, _ := service.Join(created.Code, "同学", sampleSnapshot("人工智能基础"))
	if err := service.Leave(created.Code, created.MemberID, created.Token); err != nil {
		t.Fatalf("退出失败：%v", err)
	}
	view, err := service.Get(created.Code)
	if err != nil {
		t.Fatalf("读取失败：%v", err)
	}
	if view.OwnerID != joined.MemberID {
		t.Fatalf("房主未转移：%s", view.OwnerID)
	}
	if len(view.Members) != 1 {
		t.Fatalf("成员数不正确：%d", len(view.Members))
	}
}

func TestLastMemberLeavingDeletesRoom(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	if err := service.Leave(created.Code, created.MemberID, created.Token); err != nil {
		t.Fatalf("退出失败：%v", err)
	}
	if _, err := service.Get(created.Code); err != ErrNotFound {
		t.Fatalf("房间应已删除：%v", err)
	}
}

func TestKickRequiresOwner(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	joined, _ := service.Join(created.Code, "同学", sampleSnapshot("人工智能基础"))
	if err := service.Kick(created.Code, joined.MemberID, joined.Token, created.MemberID); err != ErrForbidden {
		t.Fatalf("非房主不应能移除他人：%v", err)
	}
	if err := service.Kick(created.Code, created.MemberID, created.Token, joined.MemberID); err != nil {
		t.Fatalf("房主移除失败：%v", err)
	}
	view, _ := service.Get(created.Code)
	if len(view.Members) != 1 {
		t.Fatalf("移除后成员数不正确：%d", len(view.Members))
	}
}

func TestExpiredRoomIsGone(t *testing.T) {
	service := newTestService(t, -time.Minute)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	if _, err := service.Get(created.Code); err != ErrNotFound {
		t.Fatalf("过期房间仍可读取：%v", err)
	}
	if _, err := service.Join(created.Code, "同学", sampleSnapshot("人工智能基础")); err != ErrNotFound {
		t.Fatalf("过期房间仍可加入：%v", err)
	}
}

func TestCreateWithCustomLifetime(t *testing.T) {
	service := newTestService(t, time.Hour)
	before := time.Now()
	created, err := service.CreateAsWithLifetime(
		"我", sampleSnapshot("电机学"), "", "", "1234", 7*24*60,
	)
	if err != nil {
		t.Fatalf("创建自定义有效期房间失败：%v", err)
	}
	want := before.Add(7 * 24 * time.Hour).Unix()
	if diff := created.ExpiresAt - want; diff < -2 || diff > 2 {
		t.Fatalf("有效期不符合预期：得到 %d，期望约 %d", created.ExpiresAt, want)
	}
	if created.Room.ExpiresAt != created.ExpiresAt {
		t.Fatalf("房间视图与创建结果有效期不一致：%d != %d", created.Room.ExpiresAt, created.ExpiresAt)
	}
}

func TestPermanentRoomSurvivesExpiryAndPurge(t *testing.T) {
	// 默认 TTL 为负，永久房间仍应按 expires_at = 0 长期保留。
	service := newTestService(t, -time.Minute)
	created, err := service.CreateAsWithLifetime(
		"我", sampleSnapshot("电机学"), "", "", "1234", LifetimePermanent,
	)
	if err != nil {
		t.Fatalf("创建永久房间失败：%v", err)
	}
	if created.ExpiresAt != 0 || created.Room.ExpiresAt != 0 {
		t.Fatalf("永久房间的 expiresAt 应为 0：%d / %d", created.ExpiresAt, created.Room.ExpiresAt)
	}

	service.DeleteIfExpired(created.Code)
	if removed := service.Purge(0); removed != 0 {
		t.Fatalf("永久房间不应被清理：%d", removed)
	}
	if removed := service.Purge(365 * 24 * time.Hour); removed != 0 {
		t.Fatalf("永久房间不应被长期清理任务删除：%d", removed)
	}
	if _, err := service.Get(created.Code); err != nil {
		t.Fatalf("永久房间无法读取：%v", err)
	}
	if _, err := service.GetForMember(created.Code, created.MemberID, created.Token); err != nil {
		t.Fatalf("永久房间成员令牌读取失败：%v", err)
	}
	if _, err := service.JoinAs(
		created.Code, "同学", sampleSnapshot("人工智能基础"), "", "", "1234",
	); err != nil {
		t.Fatalf("永久房间无法加入：%v", err)
	}

	stats := service.Stats()
	if stats.Permanent != 1 || stats.Active < 1 {
		t.Fatalf("永久房间统计不正确：%+v", stats)
	}
	items, total := service.List("", 0, 10)
	if total != 1 || len(items) != 1 {
		t.Fatalf("后台房间列表不正确：total=%d items=%+v", total, items)
	}
	if items[0].ExpiresAt != 0 || items[0].Expired {
		t.Fatalf("后台应把永久房间标为有效：%+v", items[0])
	}
}

func TestPermanentRoomQuotaPerUser(t *testing.T) {
	service := newTestService(t, time.Hour)
	created := make([]*Created, 0, MaxPermanentPerUser)
	for index := 0; index < MaxPermanentPerUser; index++ {
		item, err := service.CreateAsWithLifetime(
			"我", sampleSnapshot("电机学"), "user-1", "20260001", "1234", LifetimePermanent,
		)
		if err != nil {
			t.Fatalf("第 %d 个永久房间创建失败：%v", index+1, err)
		}
		created = append(created, item)
	}
	if _, err := service.CreateAsWithLifetime(
		"我", sampleSnapshot("电机学"), "user-1", "20260001", "1234", LifetimePermanent,
	); err != ErrPermanentLimit {
		t.Fatalf("超出永久房间上限未被拒绝：%v", err)
	}
	if _, err := service.CreateAsWithLifetime(
		"同学", sampleSnapshot("课"), "user-2", "20260002", "1234", LifetimePermanent,
	); err != nil {
		t.Fatalf("其他账号不应受该账号上限影响：%v", err)
	}

	first := created[0]
	if err := service.Dissolve(first.Code, first.MemberID, first.Token); err != nil {
		t.Fatalf("解散永久房间失败：%v", err)
	}
	if _, err := service.CreateAsWithLifetime(
		"我", sampleSnapshot("电机学"), "user-1", "20260001", "1234", LifetimePermanent,
	); err != nil {
		t.Fatalf("解散后应释放永久房间名额：%v", err)
	}
}

func TestValidateLifetimeMinutes(t *testing.T) {
	for _, valid := range []int{LifetimePermanent, MinLifetimeMinutes, 720, MaxLifetimeMinutes} {
		if err := ValidateLifetimeMinutes(valid); err != nil {
			t.Fatalf("有效期 %d 应合法：%v", valid, err)
		}
	}
	for _, invalid := range []int{-2, MinLifetimeMinutes - 1, MaxLifetimeMinutes + 1} {
		if err := ValidateLifetimeMinutes(invalid); err != ErrInvalidLifetime {
			t.Fatalf("有效期 %d 应被拒绝：%v", invalid, err)
		}
	}
}

func TestSnapshotValidation(t *testing.T) {
	service := newTestService(t, time.Hour)
	bad := sampleSnapshot("课")
	bad.Courses[0].Day = 9
	if _, err := service.Create("我", bad); err == nil {
		t.Fatal("非法星期未被拒绝")
	}
	empty := Snapshot{}
	if _, err := service.Create("我", empty); err == nil {
		t.Fatal("空课表未被拒绝")
	}
}

func TestDissolveByAdmin(t *testing.T) {
	service := newTestService(t, time.Hour)
	created, _ := service.Create("我", sampleSnapshot("电机学"))
	if err := service.DissolveByAdmin(created.Code); err != nil {
		t.Fatalf("删除失败：%v", err)
	}
	if _, err := service.Get(created.Code); err != ErrNotFound {
		t.Fatalf("删除后仍可读取：%v", err)
	}
}

func itoa(value int) string {
	if value == 0 {
		return "0"
	}
	digits := make([]byte, 0, 8)
	for value > 0 {
		digits = append([]byte{byte('0' + value%10)}, digits...)
		value /= 10
	}
	return string(digits)
}
