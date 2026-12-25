import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/course_category_version.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/repositories/scores_repository.dart';
import 'package:njust_schedule/services/course_category_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/viewmodels/course_selection_view_model.dart';
import 'package:njust_schedule/viewmodels/session_actions.dart';

http.Response _response(List<Map<String, Object?>> rows) {
  return http.Response.bytes(utf8.encode(jsonEncode(rows)), 200);
}

class _MemoryPreferences implements PreferencesService {
  final Map<String, Object?> values = <String, Object?>{};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => values[key] as double?;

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

class _FakeAccount extends ChangeNotifier implements AccountRepository {
  _FakeAccount(this.studentId);

  String? studentId;
  bool graduate = false;

  @override
  bool get isLoggedIn => true;

  @override
  bool get isLoading => false;

  @override
  bool get isGraduateAccount => graduate;

  @override
  String? get lastLoginStudentId => studentId;

  void switchStudent(String? next, {bool? isGraduate}) {
    studentId = next;
    if (isGraduate != null) graduate = isGraduate;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeScores extends ChangeNotifier implements ScoresRepository {
  @override
  List<ScoreEntry> get scores => const [];

  @override
  bool get hasScoresCache => false;

  @override
  bool get isRefreshing => false;

  @override
  String? get lastError => null;

  @override
  Future<void> refresh({
    required bool isGraduateAccount,
    bool jitter = false,
    Duration? spacing,
    bool includeCet = true,
    bool waitForInFlight = false,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSession extends ChangeNotifier implements SessionActions {
  @override
  bool get running => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('选课汇总分类口径', () {
    late _MemoryPreferences preferences;
    late _FakeAccount account;
    late _FakeScores scores;
    late _FakeSession session;
    late CourseCategoryService service;
    late List<Uri> requested;

    setUp(() {
      preferences = _MemoryPreferences();
      account = _FakeAccount('925110800724');
      scores = _FakeScores();
      session = _FakeSession();
      requested = <Uri>[];
      service = CourseCategoryService(
        client: MockClient((request) async {
          requested.add(request.url);
          final is2022 = request.url.path.endsWith('/data/xxk_2022.json');
          return _response([
            {
              'course_code': '00000364',
              'course_name': '漫画艺术赏析与创作',
              'category': is2022 ? '人文素养类' : '艺术审美类',
            },
          ]);
        }),
      );
    });

    test('默认按学号选 2022 版，可手动切到 2026 版并落盘', () async {
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(viewModel.catalog!.categoryOf(courseCode: '00000364'), '人文素养类');
      expect(requested.last.path, endsWith('/data/xxk_2022.json'));

      await viewModel.setManualVersion(CourseCategoryVersion.v2026);
      await pumpEventQueue();

      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);
      expect(viewModel.catalog!.categoryOf(courseCode: '00000364'), '艺术审美类');
      expect(preferences.values[accountScopedKey(account.studentId!)], '2026');

      await viewModel.setManualVersion(null);
      await pumpEventQueue();

      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(preferences.values[accountScopedKey(account.studentId!)], isNull);
    });

    test('换账号后自动按新学号识别，手动选择按账号分档', () async {
      preferences.values['course_category_version::925110800724'] = '2026';
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);

      account.switchStudent('926110800724');
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);
      expect(viewModel.manualVersion, isNull);

      account.switchStudent('925110800724');
      await pumpEventQueue();
      expect(viewModel.manualVersion, CourseCategoryVersion.v2026);
    });

    test('26 级自动选 2026 版', () async {
      account.switchStudent('926110800724');
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);
      expect(viewModel.manualVersion, isNull);
      expect(requested.last.path, endsWith('/data/xxk.json'));
    });

    test('23 级自动模式固定显示 2022 版，不受旧账号标记影响', () async {
      account.switchStudent('923110800724', isGraduate: true);
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      expect(viewModel.enrollmentYear, 2023);
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(viewModel.manualVersion, isNull);
      expect(requested.last.path, endsWith('/data/xxk_2022.json'));
    });

    test('923 学号手动选择 2026 后仍可覆盖，切回自动恢复 2022', () async {
      account.switchStudent('923110800724');
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      await viewModel.setManualVersion(CourseCategoryVersion.v2026);
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);
      expect(viewModel.manualVersion, CourseCategoryVersion.v2026);

      await viewModel.setManualVersion(null);
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(viewModel.manualVersion, isNull);
      expect(
        preferences.values['course_category_version::923110800724'],
        isNull,
      );
    });

    test('学号不变但自动存储被清掉时，进入页面恢复自动模式', () async {
      account.switchStudent('923110800724');
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      await viewModel.setManualVersion(CourseCategoryVersion.v2026);
      await pumpEventQueue();
      expect(viewModel.manualVersion, CourseCategoryVersion.v2026);

      // 模拟外部清理或旧版本迁移后只剩自动：再次进入必须回到自动 2022。
      preferences.values.remove('course_category_version::923110800724');
      viewModel.ensureReady();
      await pumpEventQueue();
      expect(viewModel.manualVersion, isNull);
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
    });

    test('23 级自动选 2022 版，不被滞后的账号类型标记带偏', () async {
      account.switchStudent('923110800724', isGraduate: true);
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      expect(viewModel.enrollmentYear, 2023);
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(requested.last.path, endsWith('/data/xxk_2022.json'));
    });

    test('再次进入页面会重新读取当前学号，即使没收到账号通知', () async {
      account.switchStudent(null);
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2026);

      // 模拟账号仓库已经换号，但页面没收到通知；下一次进入页面仍应同步。
      account.studentId = '923110800724';
      viewModel.ensureReady();
      await pumpEventQueue();

      expect(viewModel.enrollmentYear, 2023);
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(requested.last.path, endsWith('/data/xxk_2022.json'));
    });
    test('学号为空初始化后再切回自动，仍按恢复的 923 选 2022', () async {
      account.switchStudent(null);
      final viewModel = CourseSelectionViewModel(
        account,
        scores,
        session,
        service,
        preferences,
      );
      viewModel.ensureReady();
      await pumpEventQueue();

      // 账号仓库随后恢复出真实学号，但没有走页面重新进入。
      account.studentId = '923110800724';
      await viewModel.setManualVersion(CourseCategoryVersion.v2022);
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);

      await viewModel.setManualVersion(null);
      await pumpEventQueue();
      expect(viewModel.effectiveVersion, CourseCategoryVersion.v2022);
      expect(viewModel.manualVersion, isNull);
    });
  });
}

String accountScopedKey(String studentId) =>
    'course_category_version::$studentId';
