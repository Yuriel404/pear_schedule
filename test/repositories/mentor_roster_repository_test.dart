import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/repositories/mentor_roster_repository.dart';
import 'package:njust_schedule/services/mentor_mirror_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

const _rosterJson = '''
{
  "fetchedAt": "2026-12-09T23:03:53.035000",
  "yxsh": "106",
  "name": "计算机科学与工程学院",
  "disciplines": [
    {
      "department": "计算机科学与工程学院",
      "discipline": "0812 计算机科学与技术",
      "supervisors": [
        {"name": "陈强", "doctoral": true,
         "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=2", "key": "k2"},
        {"name": "张三", "doctoral": false,
         "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=3", "key": "k3"},
        {"name": "李四", "doctoral": false,
         "url": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=4"}
      ]
    }
  ],
  "sourceUrl": "https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106"
}
''';

const _profileJson = '''
{
  "fetchedAt": "2026-12-09T23:03:53.034000",
  "name": "陈强",
  "yxsh": "106",
  "college": "计算机科学与工程学院",
  "discipline": "0812 计算机科学与技术",
  "doctoral": true,
  "sections": [
    {"caption": "", "fields": [
      {"label": "姓 名", "value": "陈强"},
      {"label": "技术职称", "value": "教授"},
      {"label": "研究方向", "value": "机器学习"}
    ]},
    {"caption": "学术兼职", "items": [["一行文本"], ["另一行"]]}
  ],
  "updatedAt": "2026-11-28",
  "photoUrl": "https://gsmis.njust.edu.cn/public/GetPhotoFile.aspx?file=x",
  "sourceUrl": "https://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=2"
}
''';

const _spaFallback = '<!doctype html><html><body>首页</body></html>';

/// 按路径分流的假镜像：名单、档案、照片各一份。
MentorMirrorService _service({
  String rosterBody = _rosterJson,
  String profileBody = _profileJson,
  List<int>? photoBytes,
  void Function(Uri url)? onRequest,
}) => MentorMirrorService(
  client: MockClient((request) async {
    onRequest?.call(request.url);
    final path = request.url.path;
    if (path.startsWith('/data/roster/')) {
      return http.Response.bytes(
        utf8.encode(rosterBody),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.startsWith('/data/profile/')) {
      return http.Response.bytes(
        utf8.encode(profileBody),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.startsWith('/data/photo/')) {
      // 无照片时源站返回的是首页兜底，状态码同样是 200，只有类型能区分。
      if (photoBytes == null) {
        return http.Response.bytes(
          utf8.encode(_spaFallback),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      }
      return http.Response.bytes(
        photoBytes,
        200,
        headers: {'content-type': 'image/webp'},
      );
    }
    return http.Response('not found', 404);
  }),
  baseUrl: 'https://mirror.test',
);

void main() {
  group('MentorRosterRepository 名单', () {
    test('refresh 后写入存档，另一实例能从盘读回', () async {
      final storage = _FakeStorage();
      final stamp = DateTime.parse('2026-12-09T10:00:00');
      final repository = MentorRosterRepository(
        storage,
        _service(),
        now: () => stamp,
      );

      final roster = await repository.refreshRoster('106');
      expect(roster.name, '计算机科学与工程学院');
      expect(roster.disciplines, hasLength(1));
      expect(roster.supervisorCount, 3);
      expect(roster.doctoralCount, 1);
      expect(roster.masterCount, 2);
      expect(roster.cachedAt, stamp);
      // 「更新于」用的是镜像给的内容时间，不是这次请求的时间。
      expect(roster.fetchedAt, DateTime.parse('2026-12-09T23:03:53.035'));
      expect(
        roster.sourceUrl,
        'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106',
      );

      // 没有档案键的导师只能去源站看，档案键原样保留。
      expect(roster.disciplines.first.supervisors[2].hasProfile, isFalse);

      final reopened = MentorRosterRepository(storage, _service());
      final restored = reopened.cachedRoster('106');
      expect(restored, isNotNull);
      expect(restored!.disciplines.first.supervisors, hasLength(3));
      expect(restored.name, '计算机科学与工程学院');
    });

    test('同一实例第二次读命中内存', () async {
      var calls = 0;
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(onRequest: (_) => calls++),
      );

      final first = await repository.refreshRoster('106');
      final second = repository.cachedRoster('106');

      expect(calls, 1);
      expect(second, same(first));
    });

    test('名单取不到时抛异常，不返回空名单', () async {
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(rosterBody: _spaFallback),
      );

      await expectLater(
        repository.refreshRoster('106'),
        throwsA(isA<MentorMirrorException>()),
      );
    });

    test('七天以内算新鲜', () async {
      final stamp = DateTime.parse('2026-12-09T10:00:00');
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(),
        now: () => stamp,
      );
      final roster = await repository.refreshRoster('106');

      expect(repository.isFresh(roster.cachedAt), isTrue);
      expect(
        MentorRosterRepository(
          _FakeStorage(),
          _service(),
          now: () => stamp.add(const Duration(days: 8)),
        ).isFresh(roster.cachedAt),
        isFalse,
      );
    });
  });

  group('MentorRosterRepository 档案', () {
    test('refresh 后写入存档，两种小节形态都能读回', () async {
      final storage = _FakeStorage();
      final repository = MentorRosterRepository(storage, _service());

      final profile = await repository.refreshProfile('k2');
      expect(profile.name, '陈强');
      expect(profile.college, '计算机科学与工程学院');
      expect(profile.doctoral, isTrue);
      expect(profile.updatedAt, '2026-11-28');
      expect(profile.researchAreas, '机器学习');
      expect(profile.sections[0].fields, hasLength(3));
      expect(profile.sections[1].items, hasLength(2));
      expect(profile.sourceUrl, contains('TutorInfo.aspx'));

      final reopened = MentorRosterRepository(storage, _service());
      final restored = reopened.cachedProfile('k2');
      expect(restored, isNotNull);
      expect(restored!.sections[1].items.map((i) => i.text), ['一行文本', '另一行']);
    });

    test('档案取不到时抛异常', () async {
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(profileBody: _spaFallback),
      );

      await expectLater(
        repository.refreshProfile('k2'),
        throwsA(isA<MentorMirrorException>()),
      );
    });

    test('存档损坏时当作没有缓存', () async {
      final storage = _FakeStorage();
      await storage.setString('mentor_profile_v2_k2', '{不是 JSON');

      final repository = MentorRosterRepository(storage, _service());
      expect(repository.cachedProfile('k2'), isNull);
      expect(storage.getString('mentor_profile_v2_k2'), isNull);
    });
  });

  group('MentorRosterRepository 照片', () {
    test('有照片时返回字节，第二次不再请求', () async {
      var calls = 0;
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(
          photoBytes: const [1, 2, 3, 4],
          onRequest: (url) {
            if (url.path.startsWith('/data/photo/')) calls++;
          },
        ),
      );

      expect(await repository.photo('k2'), [1, 2, 3, 4]);
      expect(await repository.photo('k2'), [1, 2, 3, 4]);
      expect(calls, 1);
    });

    test('没有照片时返回 null，不把兜底页当图片', () async {
      final repository = MentorRosterRepository(_FakeStorage(), _service());

      expect(await repository.photo('k9'), isNull);
    });

    test('空档案键不发请求', () async {
      var calls = 0;
      final repository = MentorRosterRepository(
        _FakeStorage(),
        _service(onRequest: (_) => calls++),
      );

      expect(await repository.photo('  '), isNull);
      expect(calls, 0);
    });
  });
}

class _FakeStorage implements PreferencesService {
  final Map<String, Object> _values = {};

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
