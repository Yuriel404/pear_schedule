import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/models/department_ref.dart';
import 'package:njust_schedule/models/teacher_directory.dart';
import 'package:njust_schedule/models/teacher_ref.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/repositories/teacher_schedule_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/teacher_directory_store_types.dart';
import 'package:njust_schedule/viewmodels/teacher_schedule_view_model.dart';

class _ControllableTeacherDirectoryStore implements TeacherDirectoryStore {
  final Completer<String?> _read = Completer<String?>();
  String? written;

  void completeRead(String? document) => _read.complete(document);

  @override
  Future<String?> readDocument() => _read.future;

  @override
  Future<void> writeDocument(String content) async {
    written = content;
  }

  @override
  Future<void> clear() async {
    written = null;
  }
}

class _FakeAccount extends ChangeNotifier implements AccountRepository {
  @override
  bool get isLoggedIn => true;

  @override
  bool get isGraduateAccount => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSchedule extends ChangeNotifier implements ScheduleRepository {
  @override
  String? get semesterName => '2026-2027-1';

  @override
  List<CourseBlockData> get scheduleCourses => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettings extends ChangeNotifier implements SettingsRepository {
  @override
  DateTime? get semesterStartDate => DateTime(2026, 9, 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _teachers = [
  TeacherRef(id: '30047', name: '宗士增'),
  TeacherRef(id: '30048', name: '谌瑞宇'),
];

const _departments = [DepartmentRef(code: '001', name: '机械工程学院')];

const _directory = TeacherDirectory(
  teachers: _teachers,
  departments: _departments,
);

String _cachedDocument() => jsonEncode({
  'syncedAt': '2026-09-30T10:00:00.000Z',
  'teachers': [for (final teacher in _teachers) teacher.toJson()],
  'departments': [for (final department in _departments) department.toJson()],
});

void main() {
  group('教师名单恢复与同步的界面状态', () {
    late _ControllableTeacherDirectoryStore store;

    setUp(() {
      store = _ControllableTeacherDirectoryStore();
    });

    LocalTeacherScheduleRepository buildRepository({
      required Future<TeacherDirectory> Function() fetch,
    }) {
      return LocalTeacherScheduleRepository(
        NjustJwcService(),
        store,
        fetchDirectory: fetch,
      );
    }

    TeacherScheduleViewModel buildViewModel(
      LocalTeacherScheduleRepository repository,
    ) {
      return TeacherScheduleViewModel(
        _FakeAccount(),
        _FakeSchedule(),
        _FakeSettings(),
        repository,
      );
    }

    test('本地缓存恢复完成后自动刷新状态，不必等待用户输入', () async {
      var fetchCalls = 0;
      final repository = buildRepository(
        fetch: () async {
          fetchCalls++;
          return _directory;
        },
      );
      final viewModel = buildViewModel(repository);
      addTearDown(() {
        viewModel.dispose();
        repository.dispose();
      });
      var notifications = 0;
      viewModel.addListener(() => notifications++);

      viewModel.prepare();

      expect(viewModel.hasDirectoryCache, isFalse);
      expect(
        viewModel.directoryHint,
        isNull,
        reason: '尚未读完本地缓存时处于准备中，不能提前报未同步',
      );

      store.completeRead(_cachedDocument());
      await pumpEventQueue();

      expect(viewModel.hasDirectoryCache, isTrue);
      expect(viewModel.totalTeacherCount, 2);
      expect(viewModel.directoryHint, isNull);
      expect(viewModel.teacherResults, isEmpty, reason: '空关键词不展示结果');
      expect(notifications, greaterThan(0));
      expect(fetchCalls, 0, reason: '本地缓存完整时不需要再请求教务');
    });

    test('无缓存自动同步完成后自动刷新状态，不必等待用户输入', () async {
      final fetched = Completer<TeacherDirectory>();
      var fetchCalls = 0;
      final repository = buildRepository(
        fetch: () {
          fetchCalls++;
          return fetched.future;
        },
      );
      final viewModel = buildViewModel(repository);
      addTearDown(() {
        viewModel.dispose();
        repository.dispose();
      });
      var notifications = 0;
      viewModel.addListener(() => notifications++);

      store.completeRead(null);
      viewModel.prepare();
      await pumpEventQueue();

      expect(fetchCalls, 1);
      expect(viewModel.hasDirectoryCache, isFalse);
      expect(viewModel.isSyncingDirectory, isTrue);
      expect(viewModel.directoryHint, isNull, reason: '同步中显示准备态，不报失败');

      fetched.complete(_directory);
      await pumpEventQueue();

      expect(viewModel.hasDirectoryCache, isTrue);
      expect(viewModel.totalTeacherCount, 2);
      expect(viewModel.isSyncingDirectory, isFalse);
      expect(viewModel.directoryHint, isNull);
      expect(notifications, greaterThan(0));
    });
  });
}
