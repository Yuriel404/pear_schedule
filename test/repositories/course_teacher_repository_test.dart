import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/schedule_result.dart';
import 'package:njust_schedule/repositories/course_teacher_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 课程教师对照的补齐规则。
///
/// 三条底线：
///   1. 已有对照的学期不再抓（每次抓课表都会改教务的「当前学期」）；
///   2. 抓完必须切回用户当前学期，否则后续请求会落到老学期上；
///   3. 用户主动同步时补齐立刻让路，两边不能同时切学期。
void main() {
  late _MemoryStorage storage;

  setUp(() {
    storage = _MemoryStorage();
  });

  ScheduleResult resultFor(String? semester, {Map<String, String>? teachers}) {
    return ScheduleResult(
      studentName: '张三',
      semesterName: semester ?? '2026-2027-1',
      courses: const [],
      semesterNames: const ['2026-2027-1'],
      courseTeachers: teachers ?? {'36700002': '刘琳'},
    );
  }

  test('只补缺失学期，按传入顺序抓，最后切回当前学期', () async {
    final service = _FakeJwc((semester) async {
      return resultFor(
        semester,
        teachers: {'36700002': '刘琳@$semester'},
      );
    });
    final repository = LocalCourseTeacherRepository(service, storage);
    await repository.rememberSemester(
      semester: '2025-2026-2',
      teachers: const {'10000001': '已有教师'},
    );

    final filled = await repository.backfill(
      semesters: const ['2023-2024-1', '2025-2026-2', '2024-2025-1'],
      currentSemester: '2026-2027-1',
      interval: Duration.zero,
    );

    expect(filled, 2, reason: '只有两个学期是缺的');
    expect(service.requests, [
      '2023-2024-1',
      '2024-2025-1',
      '2026-2027-1',
    ], reason: '缺的按顺序抓，最后切回当前学期');
    expect(repository.teacherOf('2024-2025-1', '36700002'), '刘琳@2024-2025-1');
    expect(repository.teacherOf('2025-2026-2', '10000001'), '已有教师');
  });

  test('空映射默认不重抓，retryEmpty 时只重抓一次', () async {
    final service = _FakeJwc((semester) async {
      return resultFor(semester, teachers: const {});
    });
    final repository = LocalCourseTeacherRepository(service, storage);

    await repository.backfill(
      semesters: const ['2024-2025-1'],
      currentSemester: '',
      interval: Duration.zero,
    );
    expect(service.requests, ['2024-2025-1']);

    await repository.backfill(
      semesters: const ['2024-2025-1'],
      currentSemester: '',
      interval: Duration.zero,
    );
    expect(service.requests, ['2024-2025-1'], reason: '空结果视为已看过，不再抓');

    await repository.backfill(
      semesters: const ['2024-2025-1'],
      currentSemester: '',
      interval: Duration.zero,
      retryEmpty: true,
    );
    expect(service.requests, ['2024-2025-1', '2024-2025-1']);

    await repository.backfill(
      semesters: const ['2024-2025-1'],
      currentSemester: '',
      interval: Duration.zero,
      retryEmpty: true,
    );
    expect(
      service.requests,
      ['2024-2025-1', '2024-2025-1'],
      reason: '同一运行内每学期只重试一次',
    );
  });

  test('用户主动同步当前学期时，补齐立刻让路', () async {
    late LocalCourseTeacherRepository repository;
    final service = _FakeJwc((semester) async {
      if (semester == '2023-2024-1') {
        // 模拟用户在下拉刷新成绩页：正在抓老学期的补齐必须停下。
        await repository.refreshCurrentSemester();
      }
      return resultFor(semester);
    });
    repository = LocalCourseTeacherRepository(service, storage);

    await repository.backfill(
      semesters: const ['2023-2024-1', '2022-2023-1'],
      currentSemester: '2026-2027-1',
      interval: Duration.zero,
    );

    expect(
      service.requests,
      isNot(contains('2022-2023-1')),
      reason: '被用户操作打断后不应继续抓下一个学期',
    );
    expect(service.requests.last, '2026-2027-1', reason: '收尾仍要切回当前学期');
  });

  test('抓不到的学期本次运行内最多试两次', () async {
    final service = _FakeJwc((semester) async => throw Exception('切不过去'));
    final repository = LocalCourseTeacherRepository(service, storage);

    for (var round = 0; round < 3; round++) {
      await repository.backfill(
        semesters: const ['2019-2020-1'],
        currentSemester: '',
        interval: Duration.zero,
      );
    }

    expect(
      service.requests,
      ['2019-2020-1', '2019-2020-1'],
      reason: '失败不落缓存，但同一运行内不再反复重跑（否则每进一次成绩页都白等）',
    );
    expect(repository.teacherOf('2019-2020-1', '36700002'), isNull);
  });

  test('被打断后再次补齐可以从头继续', () async {
    late LocalCourseTeacherRepository repository;
    var interrupt = true;
    final service = _FakeJwc((semester) async {
      if (interrupt) {
        interrupt = false;
        await repository.refreshCurrentSemester();
      }
      return resultFor(semester, teachers: {'36700002': '刘琳@$semester'});
    });
    repository = LocalCourseTeacherRepository(service, storage);

    await repository.backfill(
      semesters: const ['2023-2024-1', '2022-2023-1'],
      currentSemester: '2026-2027-1',
      interval: Duration.zero,
    );
    await repository.backfill(
      semesters: const ['2023-2024-1', '2022-2023-1'],
      currentSemester: '2026-2027-1',
      interval: Duration.zero,
    );

    expect(repository.teacherOf('2022-2023-1', '36700002'), '刘琳@2022-2023-1');
  });
}

/// 只替换 [NjustJwcService.fetchSchedule]：其余请求路径与真实实现一致，
/// 但测试不会联网。
class _FakeJwc extends NjustJwcService {
  _FakeJwc(this.onFetch);

  final Future<ScheduleResult> Function(String? semester) onFetch;
  final List<String?> requests = [];

  @override
  Future<ScheduleResult> fetchSchedule({
    String? semesterName,
    bool jitter = false,
  }) {
    requests.add(semesterName);
    return onFetch(semesterName);
  }
}

class _MemoryStorage implements PreferencesService {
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
