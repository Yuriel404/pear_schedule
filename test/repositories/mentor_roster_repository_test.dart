import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/mentor_roster.dart';
import 'package:njust_schedule/repositories/mentor_roster_repository.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 与解析测试共用同一份真实响应夹具。
String _rosterHtml() =>
    File('test/fixtures/mentor_roster_page.html').readAsStringSync();
String _profileHtml() =>
    File('test/fixtures/mentor_profile_page.html').readAsStringSync();

const _rosterUrl = 'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106';
const _profileUrl = 'https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=20476';

final DateTime _stamp = DateTime.utc(2026, 12, 8, 9, 30);

/// 记录调用次数，便于断言「七天内不再重复取」。
class _Fetcher {
  _Fetcher({String? roster, String? profile, this.failure})
    : _roster = roster ?? _rosterHtml(),
      _profile = profile ?? _profileHtml();

  final String _roster;
  final String _profile;
  final String? failure;
  int calls = 0;
  final List<String> urls = <String>[];

  Future<String> call(String url, {required List<String> readyMarkers}) async {
    calls++;
    urls.add(url);
    final error = failure;
    if (error != null) throw Exception(error);
    return url.contains('TutorInfo') ? _profile : _roster;
  }
}

void main() {
  group('MentorRosterRepository 名单', () {
    test('抓取后返回解析结果并落盘，冷启动能读回', () async {
      final storage = _FakeStorage();
      final fetcher = _Fetcher();
      final repository = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );

      expect(repository.cachedRoster(_rosterUrl), isNull);

      final roster = await repository.refreshRoster(_rosterUrl);
      expect(roster.disciplines, hasLength(4));
      expect(roster.fetchedAt, _stamp);
      expect(fetcher.calls, 1);

      // 内存命中。
      expect(repository.cachedRoster(_rosterUrl), same(roster));

      // 新实例模拟冷启动：只从磁盘读，不联网。
      final reopened = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );
      final restored = reopened.cachedRoster(_rosterUrl);
      expect(restored, isNotNull);
      expect(
        restored!.disciplines.map((d) => d.discipline).toList(),
        roster.disciplines.map((d) => d.discipline).toList(),
      );
      expect(fetcher.calls, 1);
    });

    test('存档键按 yxsh 区分学院，地址其他部分变化不影响命中', () async {
      final storage = _FakeStorage();
      final fetcher = _Fetcher();
      final repository = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );
      await repository.refreshRoster(_rosterUrl);

      final sameCollege = MentorRosterRepository(storage, fetcher.call);
      expect(
        sameCollege.cachedRoster(
          'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106&t=1',
        ),
        isNotNull,
      );
      expect(
        sameCollege.cachedRoster(
          'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101',
        ),
        isNull,
      );
    });

    test('七天以内算新鲜，满七天算过期', () async {
      final storage = _FakeStorage();
      final fetcher = _Fetcher();
      final repository = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );
      final roster = await repository.refreshRoster(_rosterUrl);

      final almost = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp.add(const Duration(days: 6, hours: 23)),
      );
      expect(almost.isFresh(roster.fetchedAt), isTrue);

      final expired = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp.add(const Duration(days: 7)),
      );
      expect(expired.isFresh(roster.fetchedAt), isFalse);
    });

    test('坏存档当作没有缓存，并清掉该键', () async {
      final storage = _FakeStorage();
      await storage.setString('mentor_roster_v1_106', '{不是 JSON');

      final repository = MentorRosterRepository(storage, _Fetcher().call);
      expect(repository.cachedRoster(_rosterUrl), isNull);
      expect(storage.getString('mentor_roster_v1_106'), isNull);
    });

    test('抓取失败时异常抛出，旧存档保留', () async {
      final storage = _FakeStorage();
      final ok = MentorRosterRepository(storage, _Fetcher().call);
      await ok.refreshRoster(_rosterUrl);

      final failing = MentorRosterRepository(
        storage,
        _Fetcher(failure: '加载超时，请稍后重试').call,
      );
      await expectLater(
        failing.refreshRoster(_rosterUrl),
        throwsA(isA<Exception>()),
      );
      expect(failing.cachedRoster(_rosterUrl), isNotNull);
    });
  });

  group('MentorRosterRepository 档案', () {
    test('档案往返后小节与字段完整', () async {
      final storage = _FakeStorage();
      final fetcher = _Fetcher();
      final repository = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );

      final profile = await repository.refreshProfile(_profileUrl);
      expect(profile.name, '陈强');
      expect(profile.sections, hasLength(4));
      expect(profile.fetchedAt, _stamp);
      expect(fetcher.urls.single, _profileUrl);

      final reopened = MentorRosterRepository(
        storage,
        fetcher.call,
        now: () => _stamp,
      );
      final restored = reopened.cachedProfile(_profileUrl);
      expect(restored, isNotNull);
      expect(restored!.name, '陈强');
      expect(restored.sections, hasLength(profile.sections.length));
      expect(
        restored.sections[1].caption,
        profile.sections[1].caption,
      );
      expect(restored.researchAreas, profile.researchAreas);
      expect(
        restored.sections.first.fields.first.label,
        profile.sections.first.fields.first.label,
      );
    });

    test('档案按 dsbh 区分导师', () async {
      final storage = _FakeStorage();
      final repository = MentorRosterRepository(storage, _Fetcher().call);
      await repository.refreshProfile(_profileUrl);

      expect(
        repository.cachedProfile(
          'https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=20477',
        ),
        isNull,
      );
    });

    test('档案条数超过上限时从最旧的开始删', () async {
      final storage = _FakeStorage();
      final repository = MentorRosterRepository(storage, _Fetcher().call);

      for (var i = 0; i < 125; i++) {
        await repository.refreshProfile(
          'https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=$i',
        );
      }

      final cached = storage.keys
          .where((key) => key.startsWith('mentor_profile_v1_'))
          .length;
      expect(cached, 120);
      expect(storage.getString('mentor_profile_v1_0'), isNull);
      expect(storage.getString('mentor_profile_v1_124'), isNotNull);
    });
  });

  group('存档序列化', () {
    test('档案 JSON 往返保持字段顺序', () {
      final profile = MentorProfile(
        name: '甲',
        fetchedAt: _stamp,
        sections: const [
          MentorProfileSection(
            caption: '',
            fields: [
              MentorProfileField(label: '技术职称', value: '教授'),
              MentorProfileField(label: 'Email', value: 'a@b.c'),
            ],
          ),
        ],
      );

      final restored = MentorProfile.fromJson(profile.toJson());
      expect(restored, isNotNull);
      expect(restored!.name, '甲');
      expect(
        restored.sections.single.fields.map((f) => f.label).toList(),
        ['技术职称', 'Email'],
      );
    });

    test('字段缺项时整份存档视为无效', () {
      expect(MentorProfile.fromJson({'name': '甲'}), isNull);
      expect(MentorProfileSection.fromJson({'caption': ''}), isNull);
      expect(MentorProfileField.fromJson({'label': '甲'}), isNull);
    });
  });
}

class _FakeStorage implements PreferencesService {
  final Map<String, Object> _values = {};

  Iterable<String> get keys => _values.keys;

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
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }
}
