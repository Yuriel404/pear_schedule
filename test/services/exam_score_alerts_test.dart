import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/services/exam_score_alerts.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 内存版 PreferencesService：只实现提醒服务用到的几个读写。
class _FakePreferences implements PreferencesService {
  final Map<String, Object> _values = <String, Object>{};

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

ExamEntry _exam({
  String code = 'C001',
  String name = '高等数学',
  String time = '2026-01-10 09:00~11:00',
  String room = 'A101',
}) {
  return ExamEntry(
    semester: '2025-2026-1',
    courseCode: code,
    courseName: name,
    examTime: time,
    examRoom: room,
    seatNumber: '12',
  );
}

ScoreEntry _score({
  String semester = '2025-2026-1',
  String code = 'C001',
  String name = '高等数学',
  String score = '85',
  String flag = '',
  String hours = '64',
}) {
  return ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: score,
    scoreFlag: flag,
    credit: '4',
    totalHours: hours,
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '通识教育必修课',
  );
}

void main() {
  // 所有用例都站在 2026-01-01 这天看：下面的考试在这一天之后。
  final now = DateTime(2026, 1, 1);

  group('考试提醒', () {
    test('老用户：基线是本地缓存，缓存里的考试不提醒，只提醒新增', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      final pending = await service.pendingExams([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ]);
      expect(pending.length, 1);
      expect(pending.single.courseCode, 'C002');
    });

    test('新生：本地没有数据（基线为空），第一批考试全部提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: const []);
      final pending = await service.pendingExams([
        _exam(),
        _exam(code: 'C002', name: '线性代数'),
      ]);
      expect(pending.length, 2);
    });

    test('已经考完的不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      final pending = await service.pendingExams([
        _exam(code: 'C003', time: '2025-12-20 09:00~11:00'),
      ]);
      expect(pending, isEmpty);
    });

    test('当天开考的整场都算未来（结束时刻之前都提醒）', () async {
      final service = ExamScoreAlertService(
        _FakePreferences(),
        now: () => DateTime(2026, 1, 10, 10),
      );
      await service.seedBaseline(exams: [_exam()]);
      final pending = await service.pendingExams([
        _exam(code: 'C004', time: '2026-01-10 09:00~11:00'),
      ]);
      expect(pending.length, 1);
    });

    test('时间解析不出来时按「未来」处理，宁可多提醒也不漏', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      final pending = await service.pendingExams([
        _exam(code: 'C005', time: '待定'),
      ]);
      expect(pending.length, 1);
    });

    test('展示过之后不再提醒（markExamsShown）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      final fresh = await service.pendingExams([_exam(), _exam(code: 'C002')]);
      expect(fresh.length, 1);
      await service.markExamsShown(fresh);
      final again = await service.pendingExams([_exam(), _exam(code: 'C002')]);
      expect(again, isEmpty);
    });

    test('换考场会重新提醒（地点进了 key）', () async {
      final service = ExamScoreAlertService(_FakePreferences(), now: () => now);
      await service.seedBaseline(exams: [_exam()]);
      final pending = await service.pendingExams([_exam(room: 'B203')]);
      expect(pending.length, 1);
    });
  });

  group('成绩变动（不看学期，只看表的变化）', () {
    test('首次成功拉取只建立基线，不提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      final first = await service.pendingScoreChanges([_score()]);
      expect(first, isEmpty);
      // 第二次拿到同样的表：没有变动。
      expect(await service.pendingScoreChanges([_score()]), isEmpty);
    });

    test('多出一条没见过的记录 → 提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([_score(code: 'C001')]);
      final changes = await service.pendingScoreChanges([
        _score(code: 'C001'),
        _score(code: 'C002', name: '大学物理', score: '90'),
      ]);
      expect(changes.length, 1);
      expect(changes.single.courseCode, 'C002');
      expect(changes.single.added.length, 1);
      expect(changes.single.removed, isEmpty);
    });

    test('补考又考了同一个分数 → 靠计数识别为新增', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([_score(score: '48')]);
      final changes = await service.pendingScoreChanges([
        _score(score: '48'),
        _score(score: '48'),
      ]);
      expect(changes.length, 1);
      expect(changes.single.added.length, 1);
    });

    test('改分 → 同组里新增新分数、移除旧分数', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([_score(score: '48')]);
      final changes = await service.pendingScoreChanges([_score(score: '60')]);
      expect(changes.length, 1);
      expect(changes.single.added.single.score, '60');
      expect(changes.single.removed.single.score, '48');
    });

    test('记录消失 → 提醒', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([
        _score(score: '51'),
        _score(score: '48'),
      ]);
      final changes = await service.pendingScoreChanges([_score(score: '51')]);
      expect(changes.length, 1);
      expect(changes.single.removed.single.score, '48');
    });

    test('顺序变化不算变动', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([
        _score(score: '51'),
        _score(score: '48'),
      ]);
      final changes = await service.pendingScoreChanges([
        _score(score: '48'),
        _score(score: '51'),
      ]);
      expect(changes, isEmpty);
    });

    test('旧学期新增记录同样提醒（不按学期过滤）', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([
        _score(semester: '2024-2025-2', code: 'C001'),
      ]);
      final changes = await service.pendingScoreChanges([
        _score(semester: '2024-2025-2', code: 'C001'),
        _score(semester: '2024-2025-2', code: 'C009', name: '重修课'),
      ]);
      expect(changes.length, 1);
      expect(changes.single.semester, '2024-2025-2');
    });

    test('一次消失过多视为教务返回不全，不提醒也不覆盖基准', () async {
      final fake = _FakePreferences();
      final service = ExamScoreAlertService(fake);
      final many = [
        for (var index = 0; index < 10; index++)
          _score(
            code: 'C${index.toString().padLeft(3, '0')}',
            name: '课程$index',
          ),
      ];
      await service.pendingScoreChanges(many);
      // 只剩一条：消失 9 条，超过 5 条且超过旧记录数的 30%。
      expect(await service.pendingScoreChanges([many.first]), isEmpty);
      // 基准没被覆盖：完整的表回来时仍然没有变动。
      expect(await service.pendingScoreChanges(many), isEmpty);
    });

    test('弹窗与通知各有基准，一边处理不会吞掉另一边', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      // 两边都先建立基线。
      await service.pendingScoreChanges(const []);
      await service.pendingScoreChanges(
        const [],
        slot: ScoreAlertSlot.notification,
      );
      final scores = [_score()];
      expect(await service.pendingScoreChanges(scores), hasLength(1));
      await service.markScoreChangesHandled(scores);
      // 通知那一份还没处理过，仍然能看到同一次变动。
      expect(
        await service.pendingScoreChanges(
          scores,
          slot: ScoreAlertSlot.notification,
        ),
        hasLength(1),
      );
      await service.markScoreChangesHandled(
        scores,
        slot: ScoreAlertSlot.notification,
      );
      expect(
        await service.pendingScoreChanges(
          scores,
          slot: ScoreAlertSlot.notification,
        ),
        isEmpty,
      );
    });

    test('reset 后重新建立基线：下一批只提醒一次', () async {
      final service = ExamScoreAlertService(_FakePreferences());
      await service.pendingScoreChanges([_score()]);
      await service.reset();
      expect(await service.pendingScoreChanges([_score()]), isEmpty);
      expect(await service.pendingScoreChanges([_score()]), isEmpty);
      expect(
        (await service.pendingScoreChanges([
          _score(),
          _score(code: 'C002', name: '大学物理'),
        ])).length,
        1,
      );
    });
  });

  group('成绩快照按学号隔离', () {
    test('换到新学号只建立该学号自己的基线，不会把课程报成被移除', () async {
      final fake = _FakePreferences();
      var studentId = '20230001';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      await service.pendingScoreChanges([
        _score(code: 'C001', name: '高等数学'),
        _score(code: 'C002', name: '线性代数'),
      ]);
      expect(
        await service.pendingScoreChanges([
          _score(code: 'C001'),
          _score(code: 'C002'),
        ]),
        isEmpty,
      );

      studentId = '20230002';
      // B 的成绩表和 A 完全不同，但没有 B 的基线：本次只登记，不比较。
      expect(
        await service.pendingScoreChanges([
          _score(code: 'C003', name: '大学物理', score: '90'),
        ]),
        isEmpty,
      );
      // B 建立基线后，B 自己新增课程仍会正常提醒，旧学号的记录不会出现。
      final changes = await service.pendingScoreChanges([
        _score(code: 'C003', name: '大学物理', score: '90'),
        _score(code: 'C004', name: '程序设计', score: '88'),
      ]);
      expect(changes, hasLength(1));
      expect(changes.single.courseCode, 'C004');
      expect(changes.single.removed, isEmpty);
    });

    test('切回旧学号只和该学号自己的历史成绩比较', () async {
      final fake = _FakePreferences();
      var studentId = '20230001';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      await service.pendingScoreChanges([
        _score(code: 'C001'),
        _score(code: 'C002'),
      ]);

      studentId = '20230002';
      await service.pendingScoreChanges([_score(code: 'C001', score: '60')]);

      studentId = '20230001';
      final changes = await service.pendingScoreChanges([
        _score(code: 'C001'),
        _score(code: 'C002'),
        _score(code: 'C003', name: '新出分的课', score: '92'),
      ]);
      expect(changes, hasLength(1));
      expect(changes.single.courseCode, 'C003');
      expect(changes.single.added.single.score, '92');
      expect(changes.single.removed, isEmpty);
    });

    test('同一门课在不同学号下分数不同也不会互相报移除或新增', () async {
      final fake = _FakePreferences();
      var studentId = 'A';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      await service.pendingScoreChanges([_score(code: 'C001', score: '85')]);

      studentId = 'B';
      expect(
        await service.pendingScoreChanges([_score(code: 'C001', score: '60')]),
        isEmpty,
      );
      // B 的基线就是 60；再次拿到 60 不应出现 85 被移除。
      expect(
        await service.pendingScoreChanges([_score(code: 'C001', score: '60')]),
        isEmpty,
      );

      studentId = 'A';
      // A 的基线仍是 85，不被 B 的 60 覆盖。
      expect(
        await service.pendingScoreChanges([_score(code: 'C001', score: '85')]),
        isEmpty,
      );
    });

    test('显式指定学号时，异步处理不会写进切换后的学号分档', () async {
      final fake = _FakePreferences();
      var studentId = 'A';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      await service.pendingScoreChanges([
        _score(code: 'C001'),
        _score(code: 'C002'),
      ]);
      studentId = 'B';
      await service.pendingScoreChanges([_score(code: 'C003')]);

      // 处理 A 的变动（例如 A 的弹窗在切换后才收尾）时显式带上 A。
      final aChanges = await service.pendingScoreChanges([
        _score(code: 'C001'),
      ], studentId: 'A');
      expect(aChanges.single.removed.single.courseCode, 'C002');
      await service.markScoreChangesHandled([
        _score(code: 'C001'),
      ], studentId: 'A');

      // B 的分档未被 A 的结果覆盖。
      studentId = 'B';
      expect(
        await service.pendingScoreChanges([_score(code: 'C003')]),
        isEmpty,
      );
    });

    test('空列表只是中间态：不报成绩被移除，也不覆盖已建立的基线', () async {
      final fake = _FakePreferences();
      const studentId = 'A';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      final scores = [_score(code: 'C001'), _score(code: 'C002')];
      await service.pendingScoreChanges(scores);
      expect(await service.pendingScoreChanges(const []), isEmpty);
      expect(await service.pendingScoreChanges(scores), isEmpty);
      final changes = await service.pendingScoreChanges([
        ...scores,
        _score(code: 'C003', name: '新增课程'),
      ]);
      expect(changes.single.courseCode, 'C003');
      expect(changes.single.removed, isEmpty);
    });

    test('旧版无学号归属的快照升级后不参与比较，并在建立新基线时清理', () async {
      final fake = _FakePreferences();
      fake.setString(
        'score_alert_snapshot_v2_popup',
        '[{"semester":"2025-2026-1","courseCode":"C001","courseName":"高等数学","score":"85","scoreFlag":"","credit":"4","totalHours":"64","assessmentMethod":"考试","courseAttribute":"必修","courseNature":"通识教育必修课"}]',
      );
      fake.setBool('score_alert_baseline_v2_popup', true);
      const studentId = 'B';
      final service = ExamScoreAlertService(
        fake,
        studentIdProvider: () => studentId,
      );
      expect(
        await service.pendingScoreChanges([_score(code: 'C002', name: '大学物理')]),
        isEmpty,
      );
      expect(
        await service.pendingScoreChanges([_score(code: 'C002', name: '大学物理')]),
        isEmpty,
      );
      expect(fake.getString('score_alert_snapshot_v2_popup'), isNull);
      expect(fake.getBool('score_alert_baseline_v2_popup'), isNull);
    });
  });

  group('parseExamTimeRange', () {
    test('解析「日期 + 起止时刻」', () {
      final range = parseExamTimeRange('2026-01-10 09:00~11:00');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10, 9));
      expect(range.end, DateTime(2026, 1, 10, 11));
    });

    test('全角符号也能解析', () {
      final range = parseExamTimeRange('2026-01-10 09：00～11：00');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10, 9));
    });

    test('只有日期时结束时刻取当天末尾', () {
      final range = parseExamTimeRange('2026-01-10');
      expect(range, isNotNull);
      expect(range!.start, DateTime(2026, 1, 10));
      expect(range.end, DateTime(2026, 1, 10, 23, 59, 59));
    });

    test('对不上格式返回 null', () {
      expect(parseExamTimeRange(''), isNull);
      expect(parseExamTimeRange('待定'), isNull);
    });
  });
}
