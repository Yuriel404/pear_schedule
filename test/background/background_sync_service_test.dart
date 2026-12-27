import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/background/background_sync_run_log.dart';
import 'package:njust_schedule/background/background_sync_service.dart';
import 'package:njust_schedule/background/background_sync_state.dart';
import 'package:njust_schedule/background/dorm_energy_background_refresher.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/repositories/course_teacher_repository.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/services/exam_score_alerts.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/notification_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStorage storage;
  late _FakeApi api;
  late _FakeAccount account;
  late ExamScoreAlertService alerts;
  late _FakeNotifications notifications;
  late BackgroundSyncStateStore state;
  late BackgroundSyncRunLog runLog;

  const semester = '2026-2027-1';
  const future = '2030-01-12 09:00~11:00';

  ExamEntry exam({
    String code = 'A001',
    String name = '高等数学',
    String time = future,
    String room = 'A101',
  }) => ExamEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    examTime: time,
    examRoom: room,
    seatNumber: '1',
  );

  ScoreEntry score({
    String code = 'B001',
    String name = '大学英语',
    String value = '87',
  }) => ScoreEntry(
    semester: semester,
    courseCode: code,
    courseName: name,
    score: value,
    scoreFlag: '初修',
    credit: '3',
    totalHours: '48',
    assessmentMethod: '考试',
    courseAttribute: '必修',
    courseNature: '通识',
  );

  BackgroundSyncService build({
    bool devBuild = false,
    DormEnergyBackgroundRefresher? dormEnergy,
  }) {
    return BackgroundSyncService(
      devBuildProbe: () async => devBuild,
      storage: storage,
      api: api,
      account: account,
      alerts: alerts,
      notifications: notifications,
      state: state,
      runLog: runLog,
      requestSpacing: Duration.zero,
      dormEnergy: dormEnergy,
    );
  }

  setUp(() async {
    storage = _FakeStorage();
    await storage.open();
    api = _FakeApi();
    account = _FakeAccount(api, storage);
    alerts = ExamScoreAlertService(storage);
    notifications = _FakeNotifications();
    state = BackgroundSyncStateStore(storage);
    runLog = BackgroundSyncRunLog(storage);
    // 默认：用户打开了「检查考试安排」与「检查成绩」、同意过协议、本地有学期名。
    await storage.setBool(
      LocalSettingsRepository.backgroundExamCheckEnabledKey,
      true,
    );
    await storage.setBool(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
      true,
    );
    await storage.setBool(
      LocalSettingsRepository.userAgreementAcceptedKey,
      true,
    );
    await storage.setString(
      LocalScheduleRepository.semesterStorageKey,
      semester,
    );
  });

  test('用户从未打开过后台检查 → 一个请求都不发', () async {
    // 「检查考试安排 / 检查成绩」默认都是关的：没在界面上明确打开就不算同意。
    await storage.remove(LocalSettingsRepository.backgroundExamCheckEnabledKey);
    await storage.remove(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
    );
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.disabled);
    expect(api.loginCalls, 0);
    expect(api.examCalls, 0);
    expect(api.scoreCalls, 0);
  });

  test('退出登录（本地无凭据）时静默结束', () async {
    account.credentials = false;
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.signedOut);
    expect(outcome.shouldRetry, isFalse);
    expect(api.examCalls, 0);
  });

  test('需要验证码时按"无法静默恢复登录"结束，不重试', () async {
    api.loginResult = false;
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.sessionUnavailable);
    expect(outcome.shouldRetry, isFalse);
    expect(api.examCalls, 0);
  });

  test('本地没有学期信息时跳过本次同步', () async {
    await storage.setString(LocalScheduleRepository.semesterStorageKey, '');
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.missingSemester);
    expect(api.examCalls, 0);
  });

  test('新考试出现 → 通知一次；再跑一次不再通知', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];

    final service = build();
    final first = await service.run();
    expect(first.succeeded, isTrue);
    expect(notifications.examCalls, hasLength(1));
    expect(notifications.examUpdatedFlags, [false]);
    expect(first.newExams, 1);

    // 第二次：教务返回完全相同的一场考试 → 不得再通知。
    final second = build();
    final outcome = await second.run();
    expect(outcome.succeeded, isTrue);
    expect(notifications.examCalls, hasLength(1));
    expect(outcome.newExams, 0);
  });

  test('后台已通知过 → 不再通知，但进 App 仍会弹窗提醒', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    await build().run();
    expect(notifications.examCalls, hasLength(1));

    // 「已通知」与「已弹窗」是两套状态：通知发过了，但用户还没打开 App，
    // 所以弹窗判定必须仍然认为这是"没提示过"。
    final forDialog = await alerts.pendingExams(api.exams);
    expect(forDialog, hasLength(1));
    final forNotification = await alerts.pendingExamNotifications(api.exams);
    expect(forNotification, isEmpty);
  });

  test('关掉成绩子开关 → 只查考试，不查成绩', () async {
    await storage.setBool(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
      false,
    );
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    api.scores = [score()];

    final outcome = await build().run();
    expect(outcome.succeeded, isTrue);
    expect(api.examCalls, 1);
    expect(api.scoreCalls, 0);
    expect(notifications.scoreCalls, isEmpty);
  });

  test('两个子开关都关 → 一个请求都不发', () async {
    await storage.setBool(
      LocalSettingsRepository.backgroundExamCheckEnabledKey,
      false,
    );
    await storage.setBool(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
      false,
    );
    final outcome = await build().run();
    expect(outcome.failure, BackgroundSyncFailure.disabled);
    expect(api.loginCalls, 0);
    expect(api.examCalls, 0);
    expect(api.scoreCalls, 0);
  });

  test('关闭考试通知开关 → 考试照常同步，但不发通知', () async {
    await storage.setBool(
      LocalSettingsRepository.examAlertNotificationEnabledKey,
      false,
    );
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];

    final outcome = await build().run();
    expect(outcome.succeeded, isTrue);
    expect(notifications.examCalls, isEmpty);
    // 数据仍然写回本地，进 App 就能看到。
    final prefs = await storage.open();
    expect(prefs.getString(LocalExamsRepository.storageKey), isNotEmpty);
  });

  test('正式包不发「后台同步记录」通知', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    await build(devBuild: false).run();
    expect(notifications.traceCalls, isEmpty);
  });

  test('开发包每次运行都发一条记录通知（无论有没有新增）', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    api.scores = [score()];
    await build(devBuild: true).run();
    // 第二次：抓到的是同一批数据 → 没有新增，但记录通知照发。
    await build(devBuild: true).run();
    expect(notifications.traceCalls, hasLength(2));
    // 记录里要能看出"抓到了什么"，而不只是"有没有新增"。
    expect(notifications.traceCalls.first, contains('抓到 考试 1 / 成绩 1'));
    expect(notifications.traceCalls.last, contains('抓到 考试 1 / 成绩 1'));
    expect(notifications.traceCalls.last, contains('无新增'));
  });

  test('开发包同步失败时也留一条记录通知', () async {
    api.examError = const SocketException('failed host lookup');
    await build(devBuild: true).run();
    expect(notifications.traceCalls, hasLength(1));
    expect(notifications.traceCalls.first, contains('network'));
  });

  test('每次运行都留下一条可查的运行记录', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    await build().run();

    final records = await runLog.read();
    expect(records, hasLength(1));
    expect(records.first.succeeded, isTrue);
    expect(records.first.newExams, 1);
    expect(records.first.examChecked, isTrue);
  });

  test('后台考试通知带上课表里的任课教师', () async {
    await alerts.seedBaseline(exams: const []);
    await storage.setString(
      CourseTeacherRepository.storageKey,
      jsonEncode({
        semester: {'A001': '张三'},
      }),
    );
    api.exams = [exam()];

    await build().run();
    expect(notifications.examTeachers, ['张三']);
  });

  test('考试时间被调整 → 按"调整"通知，不说成新考试', () async {
    await alerts.seedBaseline(exams: [exam(time: '2030-01-12 09:00~11:00')]);
    // 本地存档里是"调整前"的那条记录：这是判定为"调整"的依据。
    await _writeExams(storage, [exam(time: '2030-01-12 09:00~11:00')]);
    api.exams = [exam(time: '2030-01-12 14:00~16:00')];

    final service = build();
    final outcome = await service.run();
    expect(outcome.newExams, 1);
    expect(notifications.examUpdatedFlags, [true]);
  });

  test('课名写法变了、课程号没变 → 不重复提醒，也不说成新考试', () async {
    await alerts.seedBaseline(exams: const []);
    // 本地存档是教务上一版写法（Unicode 罗马数字序号）。
    await _writeExams(storage, [exam(name: '高等数学（Ⅰ）')]);
    // 教务换了个写法（拉丁字母），课程号一个字符都没动 —— 还是同一场考试。
    // 身份串里若拼上课名，这里会被判成"新增"，重新弹一次提醒。
    api.exams = [exam(name: '高等数学(I)')];

    await build().run();
    expect(notifications.examCalls, isEmpty);
  });

  test('没有课程号的考试退回课名认人：课名一变仍算新考试', () async {
    // 少部分课程不给课程号，此时只能用课名。宁可判得粗一点，也不能漏提醒。
    await alerts.seedBaseline(exams: const []);
    await _writeExams(storage, [exam(code: '', name: '高等数学（Ⅰ）')]);
    api.exams = [exam(code: '', name: '高等数学(I)')];

    await build().run();
    expect(notifications.examCalls, hasLength(1));
    expect(notifications.examUpdatedFlags, [false]);
  });

  test('首次运行只建立成绩基线，不通知；之后新增与改分都通知', () async {
    // 第一次：教务还没有成绩，本次运行把空表登记为基线。
    await build().run();
    expect(notifications.scoreCalls, isEmpty);

    // 出分：表里多了一条 → 通知一次。
    api.scores = [score()];
    final first = await build().run();
    expect(first.newScores, 1);
    expect(notifications.scoreCalls, hasLength(1));

    // 改分：同一条记录的值变了 → 仍然算变动，再通知一次。
    api.scores = [score(value: '92')];
    final second = await build().run();
    expect(second.newScores, 1);
    expect(notifications.scoreCalls, hasLength(2));
  });

  test('教务返回空列表时保留本地数据，不当作"没有考试"', () async {
    await _writeExams(storage, [exam()]);
    await alerts.seedBaseline(exams: [exam()]);
    api.exams = const [];

    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.server);
    // 本地存档没被清掉。
    final prefs = await storage.open();
    expect(prefs.getString(LocalExamsRepository.storageKey), isNotEmpty);
    expect(notifications.examCalls, isEmpty);
  });

  test('教务不再返回已考完的考试时仍保留本地记录', () async {
    final past = exam(
      code: 'P001',
      name: '已考完的课',
      time: '2020-01-12 09:00~11:00',
    );
    await _writeExams(storage, [past]);
    await alerts.seedBaseline(exams: [past]);
    api.exams = [exam()];

    final outcome = await build().run();
    expect(outcome.succeeded, isTrue);

    final prefs = await storage.open();
    final decoded =
        jsonDecode(prefs.getString(LocalExamsRepository.storageKey)!)
            as List<dynamic>;
    final codes = [
      for (final item in decoded) (item as Map<String, dynamic>)['courseCode'],
    ];
    expect(codes, containsAll(['A001', 'P001']));
  });

  test('网络失败 → 允许 WorkManager 退避重试', () async {
    api.examError = const SocketException('failed host lookup');
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.network);
    expect(outcome.shouldRetry, isTrue);
  });

  test('会话失效且无法静默恢复 → 不重试、不发错误通知', () async {
    api.examError = SessionExpiredException('会话已失效');
    final service = build();
    final outcome = await service.run();
    expect(outcome.failure, BackgroundSyncFailure.sessionUnavailable);
    expect(outcome.shouldRetry, isFalse);
    expect(notifications.examCalls, isEmpty);
  });

  test('每次运行只查一次考试与一次成绩', () async {
    await alerts.seedBaseline(exams: const []);
    api.exams = [exam()];
    api.scores = [score()];
    final service = build();
    await service.run();
    expect(api.examCalls, 1);
    expect(api.scoreCalls, 1);
  });

  test('同步状态会落盘（含最近同步时间与结果）', () async {
    await alerts.seedBaseline(exams: const []);
    final service = build();
    final outcome = await service.run();
    final snapshot = await state.read();
    expect(snapshot.succeeded, isTrue);
    expect(snapshot.lastRunAt, outcome.ranAt);
    expect(snapshot.studentId, '923000000');
  });

  test('只记住宿舍、考试与成绩都关 → 只刷新电费，不登录教务', () async {
    await storage.remove(LocalSettingsRepository.backgroundExamCheckEnabledKey);
    await storage.remove(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
    );
    final dorm = _FakeDormRefresher(
      DormEnergyCampus.jiangyin,
      const DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '10舍103',
        balance: 80.91,
      ),
    );
    final outcome = await build(dormEnergy: dorm).run();
    expect(outcome.succeeded, isTrue);
    expect(outcome.dormStatus, DormEnergyBackgroundStatus.updated);
    expect(api.loginCalls, 0);
    expect(api.examCalls, 0);
    expect(api.scoreCalls, 0);
    expect(dorm.refreshCalls, 1);
  });

  test('只记住江阴宿舍：刷新写回归属学号的分档，不碰全局旧键', () async {
    await storage.remove(LocalSettingsRepository.backgroundExamCheckEnabledKey);
    await storage.remove(
      LocalSettingsRepository.backgroundScoreCheckEnabledKey,
    );
    const sid = '923000000';
    await storage.setString(
      SettingsRepository.dormEnergyAccountIdStorageKey,
      sid,
    );
    final scopedKey = SettingsRepository.dormEnergyAccountKey(
      SettingsRepository.dormEnergyMemosStorageKey,
      sid,
    );
    await storage.setString(
      scopedKey,
      DormEnergyMemo.encodeList(const [
        DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 80.91,
          key: '10103',
        ),
      ]),
    );
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      DormEnergyMemo.encodeList(const [
        DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 1.0,
          key: '10103',
        ),
      ]),
    );
    final rooms = <String>[];
    final dorm = DormEnergyBackgroundRefresher(
      storage: storage,
      sessionPersistence: _FakeSessionPersistence(),
      now: () => DateTime(2026, 12, 14, 7),
      refreshJiangyin: (roomNo) async {
        rooms.add(roomNo);
        return const DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '10舍103',
          balance: 90.0,
        );
      },
    );

    final outcome = await build(dormEnergy: dorm).run();
    expect(outcome.succeeded, isTrue);
    expect(outcome.dormStatus, DormEnergyBackgroundStatus.updated);
    expect(api.loginCalls, 0);
    expect(rooms, ['10103']);
    final stored = DormEnergyMemo.listFromJsonString(
      storage.getString(scopedKey),
    )!;
    expect(stored.single.balance, 90.0);
    final legacy = DormEnergyMemo.listFromJsonString(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
    )!;
    expect(legacy.single.balance, 1.0);
  });
}

Future<void> _writeExams(_FakeStorage storage, List<ExamEntry> exams) async {
  await storage.setString(
    LocalExamsRepository.storageKey,
    _encode(exams.map((entry) => entry.toJson()).toList()),
  );
}

String _encode(List<Map<String, dynamic>> entries) {
  final buffer = StringBuffer('[');
  for (var i = 0; i < entries.length; i++) {
    if (i > 0) buffer.write(',');
    buffer.write('{');
    var first = true;
    for (final entry in entries[i].entries) {
      if (!first) buffer.write(',');
      first = false;
      buffer.write('"${entry.key}":"${entry.value}"');
    }
    buffer.write('}');
  }
  buffer.write(']');
  return buffer.toString();
}

/// 内存版 PreferencesService：不碰平台通道，测试里随用随建。
class _FakeStorage implements PreferencesService {
  final Map<String, Object> _values = {};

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

/// 只覆盖后台用得到的三个入口：login / 查考试 / 查成绩。
class _FakeApi extends NjustJwcService {
  bool loginResult = true;
  List<ExamEntry> exams = const [];
  List<ScoreEntry> scores = const [];
  Object? examError;
  Object? scoreError;

  int loginCalls = 0;
  int examCalls = 0;
  int scoreCalls = 0;

  @override
  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
    bool forceFreshAuth = false,
  }) async {
    loginCalls++;
    return loginResult;
  }

  @override
  Future<List<ExamEntry>> fetchExams({
    required String semesterName,
    bool jitter = false,
  }) async {
    examCalls++;
    final error = examError;
    if (error != null) throw error;
    return exams;
  }

  @override
  Future<List<ScoreEntry>> fetchScores({bool jitter = false}) async {
    scoreCalls++;
    final error = scoreError;
    if (error != null) throw error;
    return scores;
  }
}

class _FakeAccount extends LocalAccountRepository {
  // ignore: use_super_parameters
  _FakeAccount(NjustJwcService api, PreferencesService storage)
    : super(api, storage);

  bool credentials = true;
  bool logged = true;

  @override
  bool get hasSavedCredentials => credentials;

  // 这份假账号不模拟扫码登录：可续期判据与凭据保持一致。
  @override
  bool get canResumeSession => credentials;

  @override
  String? get resumableUsername => credentials ? '923000000' : null;

  @override
  bool get isLoggedIn => logged;

  @override
  String? get savedUsername => credentials ? '923000000' : null;

  @override
  String? get savedPassword => credentials ? 'secret' : null;

  @override
  bool get isGraduateAccount => false;

  @override
  String? get lastLoginStudentId => '923000000';

  @override
  Future<void> restore() async {}
}

class _FakeNotifications extends AppNotificationService {
  final List<List<ExamEntry>> examCalls = [];
  final List<String?> examTeachers = [];
  final List<List<ScoreChange>> scoreCalls = [];
  final List<bool> examUpdatedFlags = [];

  /// 开发包专用的「后台同步记录」通知。
  final List<String> traceCalls = [];

  /// 模拟"通知权限被拒"：此时同步照常，只是发不出通知。
  bool deliver = true;

  @override
  Future<bool> notifyExams(
    List<ExamEntry> exams, {
    bool updated = false,
    String? Function(ExamEntry exam)? teacherOf,
  }) async {
    if (exams.isEmpty) return false;
    examCalls.add(exams);
    examTeachers.add(teacherOf?.call(exams.first));
    examUpdatedFlags.add(updated);
    return deliver;
  }

  @override
  Future<bool> notifyBackgroundSyncTrace({
    required bool succeeded,
    required String detail,
  }) async {
    traceCalls.add(detail);
    return deliver;
  }

  @override
  Future<bool> notifyScoreChanges(List<ScoreChange> changes) async {
    if (changes.isEmpty) return false;
    scoreCalls.add(changes);
    return deliver;
  }
}

class _FakeDormRefresher extends DormEnergyBackgroundRefresher {
  _FakeDormRefresher(this.campus, this.memo)
    : super(
        storage: _FakeStorage(),
        sessionPersistence: _FakeSessionPersistence(),
      );

  final DormEnergyCampus campus;
  final DormEnergyMemo memo;
  int refreshCalls = 0;

  @override
  Future<List<DormEnergyMemo>> readMemos() async => [memo];

  @override
  Future<DormEnergyBackgroundOutcome> refreshIfDue() async {
    refreshCalls++;
    return DormEnergyBackgroundOutcome(
      status: DormEnergyBackgroundStatus.updated,
      memos: [memo],
    );
  }
}

class _FakeSessionPersistence implements SessionPersistence {
  @override
  Future<PersistedSession?> read() async => null;
  @override
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  }) async {}
  @override
  Future<void> clear() async {}
}
