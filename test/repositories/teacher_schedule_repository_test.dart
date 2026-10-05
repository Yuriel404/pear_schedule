import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/department_ref.dart';
import 'package:njust_schedule/models/teacher_directory.dart';
import 'package:njust_schedule/models/teacher_ref.dart';
import 'package:njust_schedule/repositories/teacher_schedule_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/teacher_directory_store_types.dart';


/// 全内存的名单缓存替身，用于离线验证读写与失效处理。
class _MemoryTeacherDirectoryStore implements TeacherDirectoryStore {
  String? document;
  int writeCount = 0;

  @override
  Future<String?> readDocument() async => document;

  @override
  Future<void> writeDocument(String content) async {
    document = content;
    writeCount++;
  }

  @override
  Future<void> clear() async {
    document = null;
  }
}

const _teachers = [
  TeacherRef(id: '30047', name: '宗士增'),
  TeacherRef(id: '30048', name: '谌瑞宇'),
  TeacherRef(id: 'wj0001', name: '王小明'),
];

/// 院系表：编号取自选项文本里的 `[001]`，与 value 未必相同。
const _departments = [
  DepartmentRef(code: '000', name: '教务处'),
  DepartmentRef(code: '001', name: '机械工程学院'),
];

final _directory = TeacherDirectory(
  teachers: _teachers,
  departments: _departments,
);

void main() {
  late _MemoryTeacherDirectoryStore store;

  /// 构造一个「未经 restore」的仓库；[fetch] 为空时走注入的替身。
  LocalTeacherScheduleRepository build({
    required Future<TeacherDirectory> Function() fetch,
  }) {
    return LocalTeacherScheduleRepository(
      NjustJwcService(),
      store,
      fetchDirectory: fetch,
    );
  }

  String documentFor(List<TeacherRef> teachers) => jsonEncode({
    'syncedAt': '2026-09-30T10:00:00.000Z',
    'teachers': [for (final teacher in teachers) teacher.toJson()],
  });

  setUp(() {
    store = _MemoryTeacherDirectoryStore();
  });

  group('缓存恢复', () {
    test('已有缓存：直接进内存，不发任何请求', () async {
      store.document = documentFor(_teachers);
      var fetchCalls = 0;
      final repository = build(
        fetch: () async {
          fetchCalls++;
          return _directory;
        },
      );

      await repository.restore();

      expect(repository.isReady, isTrue);
      expect(repository.hasCache, isTrue);
      expect(repository.teachers.length, 3);
      expect(repository.syncedAt, DateTime.utc(2026, 9, 30, 10));
      expect(fetchCalls, 0);
    });

    test('损坏的存档按没有缓存处理并清掉，不留脏数据', () async {
      store.document = '{这不是 JSON';
      final repository = build(fetch: () async => _directory);

      await repository.restore();

      expect(repository.hasCache, isFalse);
      expect(store.document, isNull);
    });

    test('空名单的存档同样视为没有缓存', () async {
      store.document = jsonEncode({'syncedAt': null, 'teachers': []});
      final repository = build(fetch: () async => _directory);

      await repository.restore();

      expect(repository.hasCache, isFalse);
    });
  });

  group('同步策略', () {
    test('无缓存时自动补一次；有缓存时不再打扰服务器', () async {
      var fetchCalls = 0;
      final repository = build(
        fetch: () async {
          fetchCalls++;
          return _directory;
        },
      );

      await repository.syncIfMissing();
      expect(fetchCalls, 1);
      expect(repository.hasCache, isTrue);
      expect(store.writeCount, 1);

      await repository.syncIfMissing();
      expect(fetchCalls, 1, reason: '已有缓存就不要再拉第二次');
    });

    test('自动同步失败：静默（不产生回显文案）', () async {
      final repository = build(
        fetch: () async => throw SessionExpiredException('会话已失效'),
      );

      await repository.syncIfMissing();

      expect(repository.hasCache, isFalse);
      expect(repository.lastSyncSucceeded, isFalse);
      expect(repository.syncFeedback, isNull, reason: '自动路径不该打扰用户');
    });

    test('手动同步成功：回显条数', () async {
      final repository = build(fetch: () async => _directory);

      final result = await repository.syncDirectory();

      expect(result.succeeded, isTrue);
      expect(result.count, 3);
      expect(result.message, '已同步 3 名教师');
      expect(repository.syncFeedback, '已同步 3 名教师');
      expect(repository.lastSyncSucceeded, isTrue);
      expect(store.writeCount, 1);
    });

    test('手动同步失败：回显人话（会话失效专门翻译）', () async {
      final repository = build(
        fetch: () async => throw Exception('Exception: 会话已失效，请重新登录'),
      );

      final result = await repository.syncDirectory();

      expect(result.succeeded, isFalse);
      expect(result.message, '会话已失效，请重新登录教务系统');
      expect(repository.syncFeedback, '会话已失效，请重新登录教务系统');
      expect(repository.lastSyncSucceeded, isFalse);
    });

    test('名单为空视为失败：没有名单等于功能不可用', () async {
      final repository = build(fetch: () async => const TeacherDirectory());

      final result = await repository.syncDirectory();

      expect(result.succeeded, isFalse);
      expect(result.count, 0);
      expect(repository.hasCache, isFalse);
      expect(store.writeCount, 0, reason: '空名单不落盘，否则会覆盖好数据');
    });

    test('同步中重复点击：返回正在同步，不并发两次请求', () async {
      final completer = Completer<TeacherDirectory>();
      final repository = build(fetch: () => completer.future);

      final pending = repository.syncDirectory();
      // 同步要先读一次本地存档才真正进入请求，这里让出几轮事件循环。
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(repository.isSyncing, isTrue);

      final duplicate = await repository.syncDirectory();
      expect(duplicate.succeeded, isFalse);
      expect(duplicate.message, '正在同步教师名单，请稍候');

      completer.complete(_directory);
      await pending;
      expect(repository.isSyncing, isFalse);
      expect(repository.teachers.length, 3);
    });

    test('同步成功后写盘的文档能被下一次 restore 读回', () async {
      final repository = build(fetch: () async => _directory);
      await repository.syncDirectory();

      final reloaded = build(fetch: () async => throw StateError('不应再次请求'));
      await reloaded.restore();

      expect(reloaded.teachers, _teachers);
      expect(reloaded.syncedAt, isNotNull);
    });
  });

  group('本地检索', () {
    test('按姓名匹配；内部编号不参与短关键词匹配', () async {
      final repository = build(fetch: () async => _directory);
      await repository.syncDirectory();

      expect(repository.searchTeachers('宗'), [
        const TeacherRef(id: '30047', name: '宗士增'),
      ]);
      expect(repository.searchTeachers('王'), [
        const TeacherRef(id: 'wj0001', name: '王小明'),
      ]);
      // 教务下拉里只有「姓名 + 内部编号」（32 位 GUID 之类），**没有工号**：
      // 短关键词不再拿编号兜底，否则输入工号数字会在 GUID 片段上误命中一片人。
      expect(repository.searchTeachers('wj'), isEmpty);
      expect(repository.searchTeachers('30'), isEmpty);
      // 空关键词不发也不返回任何东西。
      expect(repository.searchTeachers(''), isEmpty);
      expect(repository.searchTeachers('不存在的老师'), isEmpty);
    });

    test('足够长的编号片段仍可反查（≥ 8 位）', () async {
      final repository = build(
        fetch: () async => const TeacherDirectory(
          teachers: [
            TeacherRef(
              id: '4328BDEA112C4D418CBDF59B59408BF5',
              name: '成灵妍',
            ),
          ],
        ),
      );
      await repository.syncDirectory();

      expect(repository.searchTeachers('4328BDEA').single.name, '成灵妍');
      // 短于 8 位就不当编号处理：真人不会这么搜，误命中的代价却很大。
      expect(repository.searchTeachers('4328'), isEmpty);
    });

    test('结果条数受 limit 约束，避免一次渲染上千条', () async {
      final many = [
        for (var index = 0; index < 500; index++)
          TeacherRef(id: 'N$index', name: '王$index'),
      ];
      final repository = build(
        fetch: () async => TeacherDirectory(teachers: many),
      );
      await repository.syncDirectory();

      expect(repository.searchTeachers('王').length, 60);
      expect(repository.searchTeachers('王', limit: 5).length, 5);
    });

    test('没有缓存时检索返回空，不抛异常', () async {
      final repository = build(fetch: () async => _directory);
      await repository.restore();

      expect(repository.searchTeachers('宗'), isEmpty);
    });
  });
}
