import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/repositories/mentor_directory_repository.dart';
import 'package:njust_schedule/services/mentor_directory_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

const _html = '''
<html><body>
<a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101">机械工程学院</a>
<a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106">计算机科学与工程学院</a>
</body></html>
''';

MentorDirectoryService _service({int status = 200, String body = _html}) =>
    MentorDirectoryService(
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(body),
          status,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      ),
    );

void main() {
  group('MentorDirectoryRepository', () {
    test('没有存档时 restore 返回 null', () async {
      final storage = _FakeStorage();
      final repository = MentorDirectoryRepository(storage, _service());

      expect(await repository.restore(), isNull);
      expect(repository.cached, isNull);
    });

    test('refresh 后写入磁盘，新实例冷启动能读回', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-01T09:00:00');
      final repository = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );

      final directory = await repository.refresh();
      expect(directory.colleges, hasLength(2));
      expect(directory.fetchedAt, fetchedAt);

      // 同一个实例：走内存。
      expect(await repository.restore(), same(directory));

      // 新实例模拟冷启动：只能从磁盘读。
      final reopened = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      final restored = await reopened.restore();
      expect(restored, isNotNull);
      expect(restored!.colleges.map((c) => c.name), ['机械工程学院', '计算机科学与工程学院']);
    });

    test('七天以内的存档算新鲜，超过七天算过期', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-01T09:00:00');
      final repository = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      final directory = await repository.refresh();

      expect(
        MentorDirectoryRepository(
          storage,
          _service(),
          now: () => fetchedAt.add(const Duration(days: 6, hours: 23)),
        ).isFresh(directory),
        isTrue,
      );
      expect(
        MentorDirectoryRepository(
          storage,
          _service(),
          now: () => fetchedAt.add(const Duration(days: 7)),
        ).isFresh(directory),
        isFalse,
      );
      expect(
        MentorDirectoryRepository(
          storage,
          _service(),
          now: () => fetchedAt.add(const Duration(days: 30)),
        ).isFresh(directory),
        isFalse,
      );
    });

    test('抓取时间晚于当前时间（设备时钟回拨）按新鲜处理', () async {
      final fetchedAt = DateTime.parse('2026-12-01T09:00:00');
      final repository = MentorDirectoryRepository(
        _FakeStorage(),
        _service(),
        now: () => fetchedAt.subtract(const Duration(days: 3)),
      );
      final directory = await repository.refresh();

      expect(repository.isFresh(directory), isTrue);
    });

    test('存档损坏时 restore 返回 null，不抛异常', () async {
      final storage = _FakeStorage();
      await storage.setString(MentorDirectoryRepository.cacheKey, '{不是 JSON');

      final repository = MentorDirectoryRepository(storage, _service());
      expect(await repository.restore(), isNull);

      await storage.setString(
        MentorDirectoryRepository.cacheKey,
        jsonEncode({'colleges': <Object>[]}),
      );
      final second = MentorDirectoryRepository(storage, _service());
      expect(await second.restore(), isNull);
    });

    test('抓取失败时异常向上抛出，旧存档保留', () async {
      final storage = _FakeStorage();
      final fetchedAt = DateTime.parse('2026-12-01T09:00:00');
      final ok = MentorDirectoryRepository(
        storage,
        _service(),
        now: () => fetchedAt,
      );
      await ok.refresh();

      final failing = MentorDirectoryRepository(
        storage,
        _service(status: 412),
        now: () => fetchedAt.add(const Duration(days: 9)),
      );

      await expectLater(
        failing.refresh(),
        throwsA(isA<MentorDirectoryException>()),
      );

      final restored = await failing.restore();
      expect(restored, isNotNull);
      expect(restored!.colleges, hasLength(2));
    });

    test('写盘失败时仍返回本次结果', () async {
      final storage = _FakeStorage()..failWrites = true;
      final repository = MentorDirectoryRepository(storage, _service());

      final directory = await repository.refresh();

      expect(directory.colleges, hasLength(2));
      expect(repository.cached, same(directory));
    });
  });
}

class _FakeStorage implements PreferencesService {
  final Map<String, Object> _values = {};

  /// 模拟磁盘写失败（例如存储受限）。
  bool failWrites = false;

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  Future<bool> setString(String key, String value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    if (failWrites) return false;
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}
