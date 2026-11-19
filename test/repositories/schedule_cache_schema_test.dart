import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 课表缓存存的是**解析结果**（每块课的起止节次），解析规则一变，旧结果就
/// 不再正确。默认策略又是「本地已有课表就不自动同步」，没有版本标记的话，
/// 用户升级后会一直看到老算法的节次——v1.2.1 的「人工智能与大数据本该
/// 08:50 却显示 08:00」就是这么来的：缓存是 v1.2.0 按大节撑满算的。
///
/// 这里钉住版本判定的边界：缺省/旧版本要求重算、当前版本不重算、且**旧缓存
/// 仍保留展示**（升级瞬间教务不可用时不至于白屏）。
void main() {
  CourseBlockData course({
    int startSection = 0,
    int sectionCount = 3,
    List<int> weeks = const [10, 11, 12],
  }) {
    return CourseBlockData(
      id: '',
      source: CourseDataSource.remote,
      title: '人工智能与大数据',
      location: 'Ⅳ-A409',
      teacher: '周文瀚',
      courseCode: '',
      dayIndex: 3,
      startSection: startSection,
      sectionCount: sectionCount,
      color: const Color(0xFF9A8AE6),
      activeWeeks: weeks,
    );
  }

  late _MemoryStorage storage;
  late LocalScheduleRepository repository;

  setUp(() {
    storage = _MemoryStorage();
    repository = LocalScheduleRepository(NjustJwcService(), storage);
  });

  group('课表缓存规则版本', () {
    test('旧版本没写过版本号：视作 1，需要重算', () async {
      storage.values['online_courses'] = jsonEncode([
        course(startSection: 0, sectionCount: 3).toJson(),
      ]);

      await repository.restore();

      expect(repository.scheduleCacheNeedsResync, isTrue);
      // 旧缓存继续展示，升级瞬间不白屏。
      expect(repository.onlineCourses, hasLength(1));
      expect(repository.onlineCourses.single.startSection, 0);
    });

    test('版本号明确写成 1：同样需要重算', () async {
      storage.values['online_courses'] = jsonEncode([course().toJson()]);
      storage.values['online_courses_schema'] = '1';

      await repository.restore();

      expect(repository.scheduleCacheNeedsResync, isTrue);
    });

    test('当前版本：不重算', () async {
      storage.values['online_courses'] = jsonEncode([
        course(startSection: 1, sectionCount: 2).toJson(),
      ]);
      storage.values['online_courses_schema'] =
          '${LocalScheduleRepository.kScheduleCacheSchemaVersion}';

      await repository.restore();

      expect(repository.scheduleCacheNeedsResync, isFalse);
      expect(repository.onlineCourses.single.startSection, 1);
    });

    test('没有课表缓存：不标记重算（走「无缓存 → 首次同步」）', () async {
      await repository.restore();

      expect(repository.hasScheduleCache, isFalse);
      expect(repository.scheduleCacheNeedsResync, isFalse);
    });

    test('落盘时写入当前版本号', () async {
      storage.values['online_courses'] = jsonEncode([course().toJson()]);

      await repository.restore();
      expect(repository.scheduleCacheNeedsResync, isTrue);

      // clearRemoteState 会走同一条落盘路径（_persistOnlineState）。
      await repository.clearRemoteState();

      expect(
        storage.values['online_courses_schema'],
        '${LocalScheduleRepository.kScheduleCacheSchemaVersion}',
      );
      expect(repository.scheduleCacheNeedsResync, isFalse);
    });
  });
}

/// 内存版存档，与 `test/repositories/schedule_identity_migration_test.dart` 同款。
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
