import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/account_scoped_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(const {});
  });

  test('旧版全局协作存档一次性迁入当前学号分档，迁移后删除全局键', () async {
    SharedPreferences.setMockInitialValues({
      'peer_schedule_snapshots': <String>['NJSC1:peer'],
      'share_room_session': '{"code":"12345678"}',
      'share_room_cache': '{"code":"12345678"}',
    });

    await migrateLegacyCollaborationStorage('20260001');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('peer_schedule_snapshots::20260001'), [
      'NJSC1:peer',
    ]);
    expect(
      prefs.getString('share_room_session::20260001'),
      '{"code":"12345678"}',
    );
    expect(
      prefs.getString('share_room_cache::20260001'),
      '{"code":"12345678"}',
    );
    expect(prefs.containsKey('peer_schedule_snapshots'), isFalse);
    expect(prefs.containsKey('share_room_session'), isFalse);
    expect(prefs.containsKey('share_room_cache'), isFalse);

    // 之后另一个学号访问时不会再认领这些数据。
    expect(prefs.getStringList('peer_schedule_snapshots::20260002'), isNull);
    expect(prefs.getString('share_room_session::20260002'), isNull);
  });

  test('目标分档已有数据时保留分档数据，只清全局键', () async {
    SharedPreferences.setMockInitialValues({
      'share_room_session': '{"code":"old"}',
      'share_room_session::20260001': '{"code":"current"}',
    });

    await migrateLegacyCollaborationStorage('20260001');

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('share_room_session::20260001'),
      '{"code":"current"}',
    );
    expect(prefs.containsKey('share_room_session'), isFalse);
  });

  test('没有学号与演示账号都不迁移，避免把真实账号数据归给 guest/demo', () async {
    SharedPreferences.setMockInitialValues({
      'share_room_session': '{"code":"real"}',
    });

    await migrateLegacyCollaborationStorage(null);
    await migrateLegacyCollaborationStorage('demo');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('share_room_session'), '{"code":"real"}');
    expect(prefs.containsKey('share_room_session::guest'), isFalse);
    expect(prefs.containsKey('share_room_session::demo'), isFalse);
  });
}
