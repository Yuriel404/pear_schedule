import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/schedule_snapshot.dart';
import 'package:njust_schedule/services/peer_schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScheduleSnapshot _snapshot(String owner, int createdAt) {
  return ScheduleSnapshot(
    owner: owner,
    createdAt: createdAt,
    courses: [
      SnapshotCourse(
        title: owner,
        dayIndex: 0,
        startSection: 0,
        sectionCount: 2,
        weeks: const [1],
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(const {});
  });

  test('重新分享时同名课表只保留最新一份', () async {
    final service = PeerScheduleService();
    await service.add(_snapshot('康翔', 100));
    final peers = await service.add(_snapshot('康翔', 200));

    expect(peers, hasLength(1));
    expect(peers.single.createdAt, 200);
  });

  test('不同昵称的课表同时保留，并按最新导入排序', () async {
    final service = PeerScheduleService();
    await service.add(_snapshot('甲', 100));
    final peers = await service.add(_snapshot('乙', 200));

    expect(peers.map((peer) => peer.owner), ['乙', '甲']);
  });

  test('按学号分档：换号看不到上一个账号导入的同学课表', () async {
    var current = '20260001';
    final service = PeerScheduleService(accountKeyProvider: () => current);
    await service.add(_snapshot('甲', 100));

    current = '20260002';
    expect(await service.loadAll(), isEmpty);
    await service.add(_snapshot('乙', 200));
    expect((await service.loadAll()).map((peer) => peer.owner), ['乙']);

    current = '20260001';
    expect((await service.loadAll()).map((peer) => peer.owner), ['甲']);
  });

  test('未登录时落到 guest 分档', () async {
    final service = PeerScheduleService(accountKeyProvider: () => null);
    await service.add(_snapshot('访客同学', 100));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('peer_schedule_snapshots::guest'), isNotNull);
    expect(prefs.getStringList('peer_schedule_snapshots'), isNull);
  });
}
