import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/viewmodels/custom_courses_view_model.dart';

/// 教务会把同一门课在同一星期、同一大节拆成多个周次段（前后半学期、单周调课）。
/// 这些段的课程标识相同，只有周次与教师不同。
///
/// 这里钉住三件事：
/// 1. 编辑其中一段，其他段的周次与内容必须保持原样（曾因整块覆盖导致课程消失）；
/// 2. 修改记录只保存可编辑字段，课程号、学分、班级不会被编辑界面抹掉；
/// 3. 撤回按段生效，且旧版存档能自动迁移。
void main() {
  CourseBlockData block({
    required String teacher,
    required List<int> weeks,
    String location = 'Ⅳ-C101',
  }) {
    return CourseBlockData(
      source: CourseDataSource.remote,
      title: '高分子物理',
      groupName: '',
      location: location,
      teacher: teacher,
      courseCode: '21420102',
      credit: '3',
      dayIndex: 0,
      startSection: 1,
      sectionCount: 2,
      color: const Color(0xFF9A8AE6),
      activeWeeks: weeks,
    );
  }

  late _MemoryStorage storage;
  late LocalScheduleRepository repository;
  late CustomCoursesViewModel viewModel;

  setUp(() async {
    storage = _MemoryStorage();
    storage.values['online_courses'] = jsonEncode([
      block(teacher: '王老师', weeks: const [1, 2, 3, 4]).toJson(),
      block(
        teacher: '李老师',
        weeks: const [9, 10, 11, 12],
        location: 'Ⅳ-C102',
      ).toJson(),
    ]);
    repository = LocalScheduleRepository(NjustJwcService(), storage);
    await repository.restore();
    viewModel = CustomCoursesViewModel(repository);
  });

  /// 模拟编辑器输出：只带界面上的字段，不带课程号、学分等教务字段。
  CourseBlockData editTeacher(CourseBlockData target, String teacher) {
    return viewModel.buildCourse(
      id: target.id,
      title: target.title,
      weeks: viewModel.weeksToInput(target.activeWeeks),
      note: target.note,
      weekNotes: target.weekNotes,
      location: target.location,
      teacher: teacher,
      dayIndex: target.dayIndex,
      startSection: target.startSection,
      sectionCount: target.sectionCount,
      color: target.color,
    );
  }

  test('编辑一段的教师，另一段的周次与教师保持不变', () async {
    final target = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师',
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（改）'),
      base: target,
    );

    final after = repository.scheduleCourses;
    expect(after, hasLength(2));
    final edited = after.firstWhere(
      (course) => course.teacher == '王老师（改）',
    );
    final untouched = after.firstWhere((course) => course.teacher == '李老师');
    expect(edited.activeWeeks, const [1, 2, 3, 4]);
    expect(untouched.activeWeeks, const [9, 10, 11, 12]);
    expect(untouched.location, 'Ⅳ-C102');
  });

  test('编辑只改教师时，课程号、学分、班级保持教务原值', () async {
    final target = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师',
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（改）'),
      base: target,
    );

    final edited = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师（改）',
    );
    expect(edited.courseCode, '21420102');
    expect(edited.credit, '3');
    expect(edited.source, CourseDataSource.remote);
  });

  test('同一段重复编辑只更新一条记录', () async {
    final target = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师',
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（改）'),
      base: target,
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（再改）'),
      base: target,
    );

    expect(repository.courseOverrideEntries, hasLength(1));
    expect(
      repository.scheduleCourses
          .firstWhere((course) => course.activeWeeks.contains(1))
          .teacher,
      '王老师（再改）',
    );
  });

  test('撤回按段生效，另一段不受影响', () async {
    final target = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师',
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（改）'),
      base: target,
    );

    final edited = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师（改）',
    );
    await repository.removeCourseOverride(edited);

    expect(repository.courseOverrideEntries, isEmpty);
    final after = repository.scheduleCourses;
    expect(
      after.firstWhere((course) => course.activeWeeks.contains(1)).teacher,
      '王老师',
    );
    expect(
      after.firstWhere((course) => course.activeWeeks.contains(9)).teacher,
      '李老师',
    );
  });

  test('管理页数据带改动摘要，可按记录键撤回', () async {
    final target = repository.scheduleCourses.firstWhere(
      (course) => course.teacher == '王老师',
    );
    await repository.upsertCourseOverride(
      editTeacher(target, '王老师（改）'),
      base: target,
    );

    final entries = repository.courseOverrideEntries;
    expect(entries, hasLength(1));
    expect(entries.single.applied, isTrue);
    expect(entries.single.title, '高分子物理');
    expect(entries.single.changes.join('\n'), contains('上课教师'));
    final teacherChange = entries.single.changes.singleWhere(
      (change) => change.label == '上课教师',
    );
    expect(teacherChange.original, '王老师');
    expect(teacherChange.edited, '王老师（改）');

    await repository.removeCourseOverrideByKey(entries.single.override.key);
    expect(repository.courseOverrideEntries, isEmpty);
    expect(
      repository.scheduleCourses
          .firstWhere((course) => course.activeWeeks.contains(1))
          .teacher,
      '王老师',
    );
  });

  test('旧版整体覆盖迁移后只作用于原来那一段', () async {
    final legacyStorage = _MemoryStorage();
    final first = block(teacher: '王老师', weeks: const [1, 2, 3, 4]);
    final second = block(
      teacher: '李老师',
      weeks: const [9, 10, 11, 12],
      location: 'Ⅳ-C102',
    );
    legacyStorage.values['online_courses'] = jsonEncode([
      first.toJson(),
      second.toJson(),
    ]);
    // 旧版：一门课一条完整快照，键是当时的课程标识。
    legacyStorage.values['course_overrides'] = jsonEncode({
      'code:21420102|d0|b0': first
          .copyWith(teacher: '王老师（旧）')
          .toJson(),
    });

    final legacyRepository = LocalScheduleRepository(
      NjustJwcService(),
      legacyStorage,
    );
    await legacyRepository.restore();

    final after = legacyRepository.scheduleCourses;
    expect(after, hasLength(2));
    expect(
      after.firstWhere((course) => course.activeWeeks.contains(1)).teacher,
      '王老师（旧）',
    );
    expect(
      after.firstWhere((course) => course.activeWeeks.contains(9)).teacher,
      '李老师',
    );
    // 迁移落盘到新版键；旧键保留，供回退版本读取。
    expect(legacyStorage.values.containsKey('course_overrides_v2'), isTrue);
    expect(legacyStorage.values.containsKey('course_overrides'), isTrue);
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
