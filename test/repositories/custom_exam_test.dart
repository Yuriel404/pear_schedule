import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 用户自建考试（补考、竞赛、证书）的增删改与隔离。
///
/// 三条底线：
///   1. 同步只替换教务来的那批，**自建的一条都不能丢**；
///   2. 换账号后看不到别人的自建考试（共享设备）；
///   3. 编辑走同一个 id，不会变成两条。
void main() {
  late _MemoryStorage storage;
  late String account;

  LocalExamsRepository repo() => LocalExamsRepository(
        NjustJwcService(),
        storage,
        accountKeyProvider: () => account,
      );

  ExamEntry exam({
    String id = '',
    String name = '高等数学补考',
    String time = '2026-12-28 14:00~16:00',
    String room = 'Ⅳ-C102',
    String seat = '12',
    String owner = '',
  }) =>
      ExamEntry(
        semester: '',
        courseCode: '',
        courseName: name,
        examTime: time,
        examRoom: room,
        seatNumber: seat,
        id: id,
        isCustom: true,
        ownerKey: owner,
      );

  setUp(() {
    storage = _MemoryStorage();
    account = '922110800724';
  });

  test('新增：生成 id、进列表、落盘', () async {
    final r = repo();
    await r.restore();
    final saved = await r.saveCustomExam(exam());

    expect(saved.id, isNotEmpty);
    expect(saved.isCustom, isTrue);
    expect(saved.ownerKey, '922110800724');
    expect(r.exams, hasLength(1));
    expect(r.exams.single.courseName, '高等数学补考');

    // 落盘：重开一个仓库还能读到
    final r2 = repo();
    await r2.restore();
    expect(r2.exams, hasLength(1));
    expect(r2.exams.single.id, saved.id);
  });

  test('编辑：同一个 id，内容更新，不会多出一条', () async {
    final r = repo();
    await r.restore();
    final saved = await r.saveCustomExam(exam());

    await r.saveCustomExam(saved.copyWith(examRoom: 'Ⅱ-201', seatNumber: '7'));
    expect(r.exams, hasLength(1));
    expect(r.exams.single.id, saved.id);
    expect(r.exams.single.examRoom, 'Ⅱ-201');
    expect(r.exams.single.seatNumber, '7');
  });

  test('删除：只删指定那一条', () async {
    final r = repo();
    await r.restore();
    final a = await r.saveCustomExam(exam(name: 'A'));
    final b = await r.saveCustomExam(exam(name: 'B'));

    await r.deleteCustomExam(a.id);
    expect(r.exams.map((e) => e.courseName), ['B']);
    expect(r.exams.single.id, b.id);
  });

  test('账号隔离：换号看不到别人的自建考试', () async {
    final r = repo();
    await r.restore();
    await r.saveCustomExam(exam(name: '甲的补考'));

    account = '922110800725';
    expect(r.exams, isEmpty, reason: '换号后不该看到甲的考试');

    await r.saveCustomExam(exam(name: '乙的竞赛'));
    expect(r.exams.map((e) => e.courseName), ['乙的竞赛']);

    // 换回去还能看到自己的
    account = '922110800724';
    expect(r.exams.map((e) => e.courseName), ['甲的补考']);
  });

  test('同步失败不影响自建考试', () async {
    final r = repo();
    await r.restore();
    await r.saveCustomExam(exam());

    // 没有登录态，同步必然失败；失败只写 lastError，不该动自建数据。
    await r.refresh(semesterName: '2026-2027-1', isGraduateAccount: false);
    expect(r.exams, hasLength(1));
    expect(r.lastError, isNotNull);
  });

  test('退出登录只清教务来的，自建保留', () async {
    final r = repo();
    await r.restore();
    await r.saveCustomExam(exam());

    await r.clearRemoteState();
    expect(r.exams, hasLength(1));
  });

  test('名称为空拒绝保存', () async {
    final r = repo();
    await r.restore();
    await expectLater(
      r.saveCustomExam(exam(name: '   ')),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('存档里同时存在多账号条目，但只暴露当前账号的', () async {
    final r = repo();
    await r.restore();
    await r.saveCustomExam(exam(name: '甲'));
    account = '922110800725';
    await r.saveCustomExam(exam(name: '乙'));

    // 存档里两条都在（换回来还能看到）
    final raw = jsonDecode(storage.values[LocalExamsRepository.customStorageKey]!
        as String) as List;
    expect(raw, hasLength(2));
  });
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
