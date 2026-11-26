import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 备注 / 课程覆盖的键必须**稳定**：教务侧任何一项更新都不该让用户写过的字
/// 失联。这里钉住两件事：
///
/// 1. [LocalScheduleRepository.noteKeyOf] 只依赖课程号（或课名主体）+ 星期 +
///    大节——分班后缀、节次精确化、周次变化都不影响；
/// 2. 旧版「8 字段快照」键能通过迁移搬到新键上，找不到时如实保留。
void main() {
  CourseBlockData course({
    String title = '高等数学（Ⅰ）',
    String groupName = '',
    String courseCode = '21420102',
    String teacher = '王海侠',
    String location = 'Ⅳ-C101',
    int dayIndex = 0,
    int startSection = 0,
    int sectionCount = 3,
    List<int> weeks = const [1, 2, 3],
    String note = '',
    String id = '',
  }) {
    return CourseBlockData(
      id: id,
      source: CourseDataSource.remote,
      title: title,
      groupName: groupName,
      note: note,
      location: location,
      teacher: teacher,
      courseCode: courseCode,
      dayIndex: dayIndex,
      startSection: startSection,
      sectionCount: sectionCount,
      color: const Color(0xFF9A8AE6),
      activeWeeks: weeks,
    );
  }

  /// 旧版的键：8 字段快照。
  String legacyKey(CourseBlockData course) => jsonEncode([
    course.title,
    course.location,
    course.teacher,
    course.dayIndex,
    course.startSection,
    course.sectionCount,
    course.activeWeeks,
    course.source.name,
  ]);

  group('noteKeyOf 的稳定性', () {
    test('加了分班后缀仍是同一个键', () {
      final plain = LocalScheduleRepository.noteKeyOf(course());
      final grouped = LocalScheduleRepository.noteKeyOf(
        course(title: '高等数学（Ⅰ）-B', groupName: 'B'),
      );
      expect(grouped, plain);
      expect(plain, 'code:21420102|d0|b0');
    });

    test('节次从大节起点精确到 2-3 节，同一个键', () {
      // 08:00 的块（第 1 节起）与 08:50 的块（第 2 节起）同属第一大节。
      final early = LocalScheduleRepository.noteKeyOf(
        course(startSection: 0, sectionCount: 3),
      );
      final precise = LocalScheduleRepository.noteKeyOf(
        course(startSection: 1, sectionCount: 2),
      );
      expect(precise, early);
    });

    test('周次变化不影响键', () {
      final sparse = LocalScheduleRepository.noteKeyOf(
        course(weeks: const [1, 3, 5]),
      );
      final dense = LocalScheduleRepository.noteKeyOf(
        course(weeks: const [2, 4, 6, 8]),
      );
      expect(dense, sparse);
    });

    test('地点与教师变化不影响键（教务改教室、换老师）', () {
      final before = LocalScheduleRepository.noteKeyOf(course());
      final after = LocalScheduleRepository.noteKeyOf(
        course(location: 'Ⅳ-C206', teacher: '李老师'),
      );
      expect(after, before);
    });

    test('不同天 / 不同大节是不同键', () {
      final key = LocalScheduleRepository.noteKeyOf(course());
      expect(
        LocalScheduleRepository.noteKeyOf(course(dayIndex: 1)),
        isNot(key),
      );
      // 第 4 节起属于第二大节。
      expect(
        LocalScheduleRepository.noteKeyOf(course(startSection: 3)),
        isNot(key),
      );
    });

    test('没有课程号时退回课名主体，分班后缀同样不算进去', () {
      final plain = LocalScheduleRepository.noteKeyOf(
        course(title: '体育（Ⅲ）', courseCode: ''),
      );
      final grouped = LocalScheduleRepository.noteKeyOf(
        course(title: '体育（Ⅲ）-橄榄球', groupName: '橄榄球', courseCode: ''),
      );
      expect(plain, 'name:体育（Ⅲ）|d0|b0');
      expect(grouped, plain);
    });
  });

  group('旧键迁移', () {
    late _MemoryStorage storage;
    late LocalScheduleRepository repository;
    final oldCourse = course();

    setUp(() {
      storage = _MemoryStorage();
      repository = LocalScheduleRepository(NjustJwcService(), storage);
    });

    test('旧键备注搬到新键，课程上立刻能读到', () async {
      final fresh = course(
        title: '高等数学（Ⅰ）-B',
        groupName: 'B',
        startSection: 1,
        sectionCount: 2,
      );
      storage.values['online_courses'] = jsonEncode([fresh.toJson()]);
      storage.values['course_notes'] = jsonEncode({
        legacyKey(oldCourse): {
          'note': '周三带作业本',
          'weekNotes': {'3': '小测'},
        },
      });

      await repository.restore();

      final restored = repository.onlineCourses.single;
      expect(restored.note, '周三带作业本');
      expect(restored.weekNotes[3], '小测');
      // 存档里的键也换成了稳定键，旧键不再残留。
      final notes =
          jsonDecode(storage.values['course_notes'] as String)
              as Map<String, dynamic>;
      expect(notes.keys, ['code:21420102|d0|b0']);
    });

    test('课程覆盖（手改过的标题/教室）跟着搬，不退回教务原值', () async {
      final fresh = course(
        title: '高等数学（Ⅰ）-B',
        groupName: 'B',
        startSection: 1,
        sectionCount: 2,
      );
      final renamed = fresh.copyWith(title: '高数（自定义）', location: '线上');
      storage.values['online_courses'] = jsonEncode([fresh.toJson()]);
      storage.values['course_overrides'] = jsonEncode({
        legacyKey(oldCourse): renamed.toJson(),
      });

      await repository.restore();

      expect(repository.scheduleCourses.single.title, '高数（自定义）');
      // 新版存档写在独立键上、按稳定键分组；旧键保留不删，回退旧版本仍可读。
      final overrides =
          jsonDecode(storage.values['course_overrides_v2'] as String)
              as Map<String, dynamic>;
      expect(overrides.keys, ['code:21420102|d0|b0']);
      expect(
        (overrides['code:21420102|d0|b0'] as List).single['title'],
        '高数（自定义）',
      );
      expect(storage.values.containsKey('course_overrides'), isTrue);
    });

    test('新课表里找不到对应课程：旧键原样保留，不删用户写的字', () async {
      // 新课表里这门课换了时间（第三大节），旧键的大节对不上。
      final moved = course(startSection: 5, sectionCount: 2);
      storage.values['online_courses'] = jsonEncode([moved.toJson()]);
      storage.values['course_notes'] = jsonEncode({
        legacyKey(oldCourse): {'note': '周三带作业本'},
      });

      await repository.restore();

      final notes =
          jsonDecode(storage.values['course_notes'] as String)
              as Map<String, dynamic>;
      expect(notes.keys, [legacyKey(oldCourse)]);
      expect(notes.values.single['note'], '周三带作业本');
    });

    test('新键已经有备注时不覆盖，旧键也不删', () async {
      final fresh = course(
        title: '高等数学（Ⅰ）-B',
        groupName: 'B',
        startSection: 1,
        sectionCount: 2,
      );
      final newKey = LocalScheduleRepository.noteKeyOf(fresh);
      storage.values['online_courses'] = jsonEncode([fresh.toJson()]);
      storage.values['course_notes'] = jsonEncode({
        legacyKey(oldCourse): {'note': '旧版本写的'},
        newKey: {'note': '新版本写的'},
      });

      await repository.restore();

      final notes =
          jsonDecode(storage.values['course_notes'] as String)
              as Map<String, dynamic>;
      expect(notes[newKey]['note'], '新版本写的');
      expect(notes[legacyKey(oldCourse)]['note'], '旧版本写的');
    });

    test('同一天同一大节多门课本时按周次交集挑最像的', () async {
      // 两门课都排在星期一第一大节，旧备注的周次是 1-3。
      final first = course(
        title: '高等数学（Ⅰ）',
        courseCode: 'A1',
        weeks: [1, 2, 3],
      );
      final second = course(
        title: '高等数学（Ⅰ）',
        courseCode: 'A2',
        weeks: [10, 11, 12],
      );
      storage.values['online_courses'] = jsonEncode([
        second.toJson(),
        first.toJson(),
      ]);
      storage.values['course_notes'] = jsonEncode({
        legacyKey(first): {'note': '前八周的课'},
      });

      await repository.restore();

      final target = repository.onlineCourses.firstWhere(
        (item) => item.courseCode == 'A1',
      );
      expect(target.note, '前八周的课');
      expect(
        repository.onlineCourses
            .firstWhere((item) => item.courseCode == 'A2')
            .note,
        '',
      );
    });
  });
}

/// 内存版存档，与 `test/repositories/settings_repository_test.dart` 里的同款。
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
