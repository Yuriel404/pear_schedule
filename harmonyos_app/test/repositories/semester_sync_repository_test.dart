import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/semester_sync_plan.dart';
import 'package:njust_schedule/repositories/semester_sync_repository.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/remote_content_service.dart';

class _FakeStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

/// 云端校历：只有 2026-2027-1 这一个学期。
const _catalog = {
  'semesters': [
    {'term': '2026-2027-1', 'startDate': '2026-08-24'},
  ],
};

Future<_Fixture> _fixture(
  Object payload, {
  _FakeStorage? storage,
  SettingsRepository? settings,
  JwcSemesterDateFetcher? fetchFromAcademicAffairs,
}) async {
  final resolvedStorage = storage ?? _FakeStorage();
  final resolvedSettings =
      settings ??
      LocalSettingsRepository(resolvedStorage, ImagePickerService());
  // 开学日期只有在同意协议后才会参与恢复，这里先同意（数据收集选择无关本用例，
  // 一律不收集），专注同步逻辑本身。
  await resolvedSettings.acceptCurrentPolicy(dataCollection: false);
  final remote = RemoteContentService(
    client: MockClient(
      (request) async =>
          http.Response.bytes(utf8.encode(jsonEncode(payload)), 200),
    ),
  );
  final repository = LocalSemesterSyncRepository(
    remote,
    resolvedSettings,
    resolvedStorage,
    fetchFromAcademicAffairs: fetchFromAcademicAffairs,
  );
  await repository.restore();
  await repository.ensureCatalog();
  return _Fixture(resolvedStorage, resolvedSettings, repository);
}

/// 与界面 evaluate 相同的路径：先按学期补拉（含教务处），再做判断。
Future<SemesterSyncPlan?> _plan(_Fixture fixture, String term) async {
  await fixture.repository.ensureCatalog(semester: term);
  return fixture.repository.planFor(term);
}

class _Fixture {
  _Fixture(this.storage, this.settings, this.repository);
  final _FakeStorage storage;
  final SettingsRepository settings;
  final LocalSemesterSyncRepository repository;
}

void main() {
  group('四种情况矩阵', () {
    test('教务处 = 校历 = 本地 → 不提示', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));
      expect(await _plan(fixture, '2026-2027-1'), isNull);
    });

    test('教务处 = 校历 ≠ 本地 → 提示采用参考日期，两个来源都展示', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));

      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.referenceMismatch);
      expect(p.hasConflict, isFalse);
      expect(p.jwcDate, DateTime(2026, 8, 24));
      expect(p.cloudDate, DateTime(2026, 8, 24));
      expect(p.localDate, DateTime(2026, 9, 4));
      expect(p.referenceDate, DateTime(2026, 8, 24));
      expect(p.confirmLabel, '使用参考日期');
      expect(p.cancelLabel, '保留本地设置');

      // 采用参考日期后不再提示。
      await fixture.repository.applyCloudDate(
        p.semester,
        p.referenceDate!,
        source: 'cloud',
      );
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      expect(await _plan(fixture, '2026-2027-1'), isNull);
    });

    test('教务处 ≠ 校历 = 本地 → 提示来源差异（冲突），不强制修改', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 31),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));

      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.sourceConflict);
      expect(p.hasConflict, isTrue);
      expect(p.jwcDate, DateTime(2026, 8, 31));
      expect(p.cloudDate, DateTime(2026, 8, 24));
      expect(p.localDate, DateTime(2026, 8, 24));

      // 保留本地之后，同一组来源日期不再询问；本地值原封不动。
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      expect(await _plan(fixture, '2026-2027-1'), isNull);
      expect(fixture.settings.semesterStartDate, DateTime(2026, 8, 24));
    });

    test('教务处 ≠ 校历 ≠ 本地 → 冲突弹窗；采用教务处后来源标注为教务处同步', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 31),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));

      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.sourceConflict);

      await fixture.repository.applyCloudDate(
        p.semester,
        p.jwcDate!,
        source: 'jwc',
      );
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      expect(await _plan(fixture, '2026-2027-1'), isNull);
      expect(fixture.repository.sourceLabel('2026-2027-1'), '教务处同步');
      expect(fixture.settings.semesterStartDate, DateTime(2026, 8, 31));
    });

    test('本地未设置 + 两个来源一致 → 也是参考弹窗，取消是「稍后自己设置」', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.referenceMismatch);
      expect(p.localDate, isNull);
      expect(p.confirmLabel, '使用参考日期');
      expect(p.cancelLabel, '稍后自己设置');
    });
  });

  group('单来源与缺失', () {
    test('只有云端校历且与本地不同 → 参考弹窗（教务处行为 null，不占行）', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => null,
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));
      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.referenceMismatch);
      expect(p.jwcDate, isNull);
      expect(p.cloudDate, DateTime(2026, 8, 24));
      expect(p.referenceDate, DateTime(2026, 8, 24));
    });

    test('云端没有该学期但教务处有 → 用教务处做参考', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2020, 2, 24),
      );
      final p = await _plan(fixture, '2019-2020-2');
      expect(p!.kind, SemesterSyncKind.referenceMismatch);
      expect(p.jwcDate, DateTime(2020, 2, 24));
      expect(p.cloudDate, isNull);
      expect(p.referenceDate, DateTime(2020, 2, 24));
    });

    test('两个来源都没有该学期 → missing，一次会话只提示一次', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => null,
      );
      final first = await _plan(fixture, '2025-2026-2');
      expect(first!.kind, SemesterSyncKind.missing);
      expect(first.needsPrompt, isFalse);
      expect(await _plan(fixture, '2025-2026-2'), isNull);
    });

    test('教务处一次会话只查一次；手动强制重拉时再查', () async {
      var calls = 0;
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async {
          calls++;
          return null;
        },
      );
      await _plan(fixture, '2026-2027-1');
      await _plan(fixture, '2026-2027-1');
      expect(calls, 1);
      await fixture.repository.ensureCatalog(
        force: true,
        semester: '2026-2027-1',
      );
      expect(calls, 2);
    });

    test('云端校历完全拉不到但教务处可用 → 仍能给出参考', () async {
      final fixture = await _fixture(
        <String, Object?>{'broken': true},
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      final p = await _plan(fixture, '2026-2027-1');
      expect(p!.kind, SemesterSyncKind.referenceMismatch);
      expect(p.cloudDate, isNull);
      expect(p.jwcDate, DateTime(2026, 8, 24));
    });
  });

  group('开关与手动设置', () {
    test('关闭后不提示，也不改动本地', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));
      await fixture.repository.setEnabled(false);
      expect(await _plan(fixture, '2026-2027-1'), isNull);
      expect(fixture.settings.semesterStartDate, DateTime(2026, 9, 4));
    });

    test('学生手动改了日期 → 自动路径不再打扰，手动核对仍会重审', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));
      final p = (await _plan(fixture, '2026-2027-1'))!;
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      expect(await _plan(fixture, '2026-2027-1'), isNull);

      // 学生手动换了日期：这是"坚持自己的想法"，自动路径永久静默，
      // 不再因为云端不同而打扰；只有手动核对（forceReview）才会重新询问。
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 11));
      await fixture.repository.noteManualSetting('2026-2027-1');
      expect(await _plan(fixture, '2026-2027-1'), isNull);
      final review = fixture.repository.planFor(
        '2026-2027-1',
        forceReview: true,
      );
      expect(review!.kind, SemesterSyncKind.referenceMismatch);
    });

    test('手动同步强制重审：即使同一批数据之前决定过也会再弹窗', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 31),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));
      final p = (await _plan(fixture, '2026-2027-1'))!;
      expect(p.kind, SemesterSyncKind.sourceConflict);

      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      // 自动路径：同一批数据不再问。
      expect(await _plan(fixture, '2026-2027-1'), isNull);
      // 手动核对（forceReview）：绕过"已决定"抑制，只要不同就再弹。
      await fixture.repository.ensureCatalog(
        force: true,
        semester: '2026-2027-1',
      );
      final review = fixture.repository.planFor(
        '2026-2027-1',
        forceReview: true,
      );
      expect(review!.kind, SemesterSyncKind.sourceConflict);
      expect(review.jwcDate, DateTime(2026, 8, 31));
      expect(review.cloudDate, DateTime(2026, 8, 24));
    });

    test('切换学期清零：本地日期与已决定记录一并失效，恢复询问', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 9, 4));
      final p = (await _plan(fixture, '2026-2027-1'))!;
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );
      expect(await _plan(fixture, '2026-2027-1'), isNull);

      // 模拟切换学期：清零日期 + 忘掉决定 → 回到"本地未设置"的初始状态，
      // 参考数据与本地不同（本地为 null）→ 照常询问。
      await fixture.settings.clearSemesterStartDate();
      await fixture.repository.forgetDecisions('2026-2027-1');
      final fresh = await _plan(fixture, '2026-2027-1');
      expect(fresh!.kind, SemesterSyncKind.referenceMismatch);
      expect(fresh.localDate, isNull);
      expect(fresh.cancelLabel, '稍后自己设置');
    });
  });

  group('planFor 为空时的解释（手动点击要回显）', () {
    test('完全一致：说"与参考数据一致，无需更新"', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));
      expect(await _plan(fixture, '2026-2027-1'), isNull);

      final message = fixture.repository.explainQuiet('2026-2027-1');
      expect(message, contains('一致'));
      expect(message, contains('无需更新'));
    });

    test('已处理过冲突组合：说明各来源日期与当前保留值', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 31),
      );
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));
      final p = (await _plan(fixture, '2026-2027-1'))!;
      await fixture.repository.rememberDecision(
        p.semester,
        jwcDate: p.jwcDate,
        cloudDate: p.cloudDate,
      );

      final message = fixture.repository.explainQuiet('2026-2027-1');
      expect(message, contains('教务处系统 2026-08-31'));
      expect(message, contains('云端校历 2026-08-24'));
      expect(message, contains('2026-08-24'));
    });

    test('两个来源都没有：沿用 missing 的友好提示', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => null,
      );
      expect((await _plan(fixture, '2025-2026-2'))!.kind, SemesterSyncKind.missing);
      expect(
        fixture.repository.explainQuiet('2025-2026-2'),
        contains('教务处系统与云端校历均未提供 2025-2026-2'),
      );
    });

    test('确实没拿到任何数据时才说"校历数据"', () async {
      final fixture = await _fixture(<String, Object?>{'broken': true});
      expect(fixture.repository.explainQuiet('2026-2027-1'), contains('校历数据'));
    });

    test('同步被关闭时说明开关状态', () async {
      final fixture = await _fixture(_catalog);
      await fixture.repository.setEnabled(false);
      expect(fixture.repository.explainQuiet('2026-2027-1'), contains('已关闭'));
    });
  });

  group('来源标注存档', () {
    test('教务处来源采用后跨冷启动仍标注为教务处同步', () async {
      final fixture = await _fixture(
        _catalog,
        fetchFromAcademicAffairs: (_) async => DateTime(2026, 8, 24),
      );
      await fixture.repository.applyCloudDate(
        '2026-2027-1',
        DateTime(2026, 8, 24),
        source: 'jwc',
      );

      final rebooted = LocalSemesterSyncRepository(
        RemoteContentService(
          client: MockClient(
            (request) async =>
                http.Response.bytes(utf8.encode(jsonEncode(_catalog)), 200),
          ),
        ),
        fixture.settings,
        fixture.storage,
      );
      await rebooted.restore();
      expect(rebooted.sourceLabel('2026-2027-1'), '教务处同步');
    });

    test('旧版存档（只有 cloud 布尔值）读回仍标为云端同步', () async {
      final fixture = await _fixture(_catalog);
      await fixture.settings.setSemesterStartDate(DateTime(2026, 8, 24));
      // 模拟新版本上线前的旧存档：没有 source 字段，只有 cloud 布尔。
      await fixture.storage.setString(
        'semester_start_date_tracked',
        jsonEncode({
          '2026-2027-1': {'date': '2026-08-24', 'cloud': true},
        }),
      );

      final rebooted = LocalSemesterSyncRepository(
        RemoteContentService(
          client: MockClient(
            (request) async =>
                http.Response.bytes(utf8.encode(jsonEncode(_catalog)), 200),
          ),
        ),
        fixture.settings,
        fixture.storage,
      );
      await rebooted.restore();
      expect(rebooted.sourceLabel('2026-2027-1'), '云端同步');
    });
  });
}
