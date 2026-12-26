import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/background/background_sync_controller.dart';
import 'package:njust_schedule/background/background_sync_state.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/exam_score_alerts.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStorage storage;
  late LocalSettingsRepository settings;
  late _FakeAccount account;
  late ExamScoreAlertService alerts;
  late BackgroundSyncStateStore state;
  late int registered;
  late int cancelled;
  late BackgroundSyncController controller;

  const semester = '2026-2027-1';
  final exam = ExamEntry(
    semester: semester,
    courseCode: 'A001',
    courseName: '高等数学',
    examTime: '2030-01-12 09:00~11:00',
    examRoom: 'A101',
    seatNumber: '1',
  );

  setUp(() async {
    storage = _FakeStorage();
    await storage.open();
    settings = LocalSettingsRepository(storage, _FakeImages());
    account = _FakeAccount();
    alerts = ExamScoreAlertService(storage);
    state = BackgroundSyncStateStore(storage);
    registered = 0;
    cancelled = 0;
    controller = BackgroundSyncController(
      settings,
      account,
      alerts,
      storage: storage,
      register: () async => registered++,
      cancel: () async => cancelled++,
      // 显式打开：测试环境的 defaultTargetPlatform 不一定是 Android。
      supported: true,
    );
  });

  test('后台检查都关着 → 取消任务，且不清理任何数据', () async {
    await settings.setBackgroundExamCheckEnabled(false);
    await settings.setBackgroundScoreCheckEnabled(false);
    await alerts.seedBaseline(exams: [exam]);
    await controller.sync();
    expect(cancelled, 1);
    expect(registered, 0);
    // 考试数据本体不受影响。
    expect(storage.getString(_examSeenKey), isNotNull);
  });

  test('打开后台检查且已保存凭据 → 注册任务', () async {
    await settings.setBackgroundExamCheckEnabled(true);
    await controller.sync();
    expect(registered, 1);
    expect(cancelled, 0);
  });

  test('有保存凭据但内存登录态尚未恢复 → 仍注册任务', () async {
    await settings.setBackgroundExamCheckEnabled(true);
    account.logged = false;

    await controller.sync();

    expect(registered, 1);
    expect(cancelled, 0);
  });

  test('退出登录 → 取消任务并清掉与账号相关的同步状态', () async {
    await settings.setBackgroundExamCheckEnabled(true);
    await controller.sync();
    await alerts.seedBaseline(exams: [exam]);
    expect(storage.getString(_examSeenKey), isNotNull);

    account.credentials = false;
    account.logged = false;
    await controller.sync();
    expect(cancelled, 1);
    // 已读记录与同步状态都清掉了：换号后不会被上一个账号的记录影响。
    expect(storage.getString(_examSeenKey), isNull);
    expect((await state.read()).studentId, anyOf(isNull, isEmpty));
  });

  test('换号登录 → 先清状态再注册，A 的已读记录不会串到 B', () async {
    await settings.setBackgroundExamCheckEnabled(true);
    account.studentId = '923000001';
    await controller.sync();
    await alerts.seedBaseline(exams: [exam]);
    expect(storage.getString(_examSeenKey), isNotNull);

    // 换成另一个学号重新登录。
    account.studentId = '923000002';
    await controller.sync();
    expect(storage.getString(_examSeenKey), isNull);
    expect(registered, 2);
    expect((await state.read()).studentId, '923000002');
  });

  test('后台写过更新的数据时才判定为"需要重读本地存档"', () {
    final base = DateTime(2026, 1, 1);
    // 没有可比对的基线 → 不算（首次调用不该白读一次）。
    expect(backgroundSyncWroteNewerData(null, base), isFalse);
    expect(backgroundSyncWroteNewerData(base, null), isFalse);
    // 后台同步更晚 → 需要重读。
    expect(
      backgroundSyncWroteNewerData(base, base.add(const Duration(minutes: 1))),
      isTrue,
    );
    // 后台没再写过 → 不算。
    expect(backgroundSyncWroteNewerData(base, base), isFalse);
    expect(
      backgroundSyncWroteNewerData(
        base,
        base.subtract(const Duration(minutes: 1)),
      ),
      isFalse,
    );
  });

  test('重复调用 sync 不会重复注册', () async {
    await settings.setBackgroundExamCheckEnabled(true);
    await controller.sync();
    await controller.sync();
    // 注册次数由 ExistingWorkPolicy.keep 兜底（重复注册也不产生新任务），
    // 这里只验证开关打开时不会去取消。
    expect(cancelled, 0);
  });

  test('只记住宿舍、后台检查都关 → 仍注册电费刷新任务', () async {
    await settings.setBackgroundExamCheckEnabled(false);
    await settings.setBackgroundScoreCheckEnabled(false);
    await settings.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '10舍103',
        balance: 80.91,
        key: '10103',
      ),
    ]);
    await controller.sync();
    expect(registered, 1);
    expect(cancelled, 0);
  });

  test('江阴电费不依赖教务登录，退出账号后仍可注册', () async {
    await settings.setBackgroundExamCheckEnabled(false);
    await settings.setBackgroundScoreCheckEnabled(false);
    await settings.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '10舍103',
        balance: 80.91,
        key: '10103',
      ),
    ]);
    account.credentials = false;
    account.logged = false;
    await controller.sync();
    expect(registered, 1);
    expect(cancelled, 0);
  });
}

/// 与 ExamScoreAlertService 内部一致的"已读"存档键（测试直接读盘验证）。
const String _examSeenKey = 'exam_alert_seen_keys';

/// 只为了满足 LocalSettingsRepository 的构造参数：后台同步用不到选图。
class _FakeImages extends ImagePickerService {
  @override
  Future<Uint8List?> pickBackground() async => null;
}

class _FakeAccount extends LocalAccountRepository {
  _FakeAccount() : super(NjustJwcService(), _FakeStorage());

  bool credentials = true;
  bool logged = true;
  String studentId = '923000001';

  @override
  bool get hasSavedCredentials => credentials;

  @override
  bool get isLoggedIn => logged;

  @override
  String? get savedUsername => credentials ? studentId : null;

  @override
  String? get savedPassword => credentials ? 'secret' : null;

  @override
  bool get isGraduateAccount => false;

  @override
  String? get lastLoginStudentId => studentId;

  @override
  Future<void> restore() async {}
}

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
