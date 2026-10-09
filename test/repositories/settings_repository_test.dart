import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 内存版存档，与 `test/widgets/course_text_display_test.dart` 里的同款。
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

void main() {
  test('全新安装：数据收集默认关闭，且需要展示政策弹窗', () async {
    final settings = LocalSettingsRepository(
      _MemoryStorage(),
      ImagePickerService(),
    );
    await settings.restore();

    // 默认必须是关闭：不是「默认开启、可关闭」，而是必须用户明确同意。
    expect(settings.dataCollectionEnabled, isFalse);
    expect(settings.acceptedPolicyVersion, 0);
    expect(settings.needsPolicyConsent, isTrue);
  });

  test('同意协议并允许收集：写入版本号，重启后仍然有效', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    await settings.acceptCurrentPolicy(dataCollection: true);

    expect(settings.hasAcceptedUserAgreement, isTrue);
    expect(settings.dataCollectionEnabled, isTrue);
    expect(settings.acceptedPolicyVersion, SettingsRepository.currentPolicyVersion);
    expect(settings.needsPolicyConsent, isFalse);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.dataCollectionEnabled, isTrue);
    expect(reopened.needsPolicyConsent, isFalse);
  });

  test('同意协议但拒绝收集：协议通过、收集保持关闭，且不再重复弹窗', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    await settings.acceptCurrentPolicy(dataCollection: false);

    // 关键：同意协议 ≠ 同意收集（两者不绑定）。
    expect(settings.hasAcceptedUserAgreement, isTrue);
    expect(settings.dataCollectionEnabled, isFalse);
    expect(settings.needsPolicyConsent, isFalse);
    expect(
      storage.values[LocalSettingsRepository.dataCollectionEnabledKey],
      false,
    );
  });

  test('老用户（已同意旧版协议、没有版本号）也会再看到一次新版政策', () async {
    final storage = _MemoryStorage();
    // 模拟上一版留下的存档：只有「已同意协议」布尔，没有政策版本号。
    storage.values['user_agreement_accepted'] = true;
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.hasAcceptedUserAgreement, isTrue);
    expect(settings.acceptedPolicyVersion, 0);
    // 这正是本次改版的目的：改过政策之后，已安装用户也要重新看一遍、重新选一次。
    expect(settings.needsPolicyConsent, isTrue);
  });

  test('设置页开关单独改动授权：立即生效并持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    await settings.acceptCurrentPolicy(dataCollection: false);

    await settings.setDataCollectionEnabled(true);
    expect(settings.dataCollectionEnabled, isTrue);

    await settings.setDataCollectionEnabled(false);
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.dataCollectionEnabled, isFalse);
  });

  test('后台检查：默认双关；老存档的「总开关 + 子开关」迁移成两个独立开关', () async {
    // 1) 全新安装：考试与成绩的后台检查都是关的（各自 opt-in）。
    final fresh = LocalSettingsRepository(
      _MemoryStorage(),
      ImagePickerService(),
    );
    await fresh.restore();
    expect(fresh.backgroundExamCheckEnabled, isFalse);
    expect(fresh.backgroundScoreCheckEnabled, isFalse);

    // 2) 老存档：总开关开着、成绩子项被关掉 → 迁移后考试开、成绩关。
    final legacy = _MemoryStorage();
    legacy.values['background_sync_enabled'] = true;
    legacy.values[LocalSettingsRepository.backgroundScoreCheckEnabledKey] =
        false;
    final migrated = LocalSettingsRepository(legacy, ImagePickerService());
    await migrated.restore();
    expect(migrated.backgroundExamCheckEnabled, isTrue);
    expect(migrated.backgroundScoreCheckEnabled, isFalse);
    // 总开关键被删掉：否则下次启动还会当成老存档再迁移一遍。
    expect(legacy.values['background_sync_enabled'], isNull);
    expect(
      legacy.values[LocalSettingsRepository.backgroundExamCheckEnabledKey],
      true,
    );

    // 3) 老存档：总开关关着 → 两项都不查，与旧行为一致。
    final legacyOff = _MemoryStorage();
    legacyOff.values['background_sync_enabled'] = false;
    final off = LocalSettingsRepository(legacyOff, ImagePickerService());
    await off.restore();
    expect(off.backgroundExamCheckEnabled, isFalse);
    expect(off.backgroundScoreCheckEnabled, isFalse);
  });

  test('提醒开关：默认四项全开；老存档的两个全局开关会被继承', () async {
    // 新装用户：四个提醒开关都开。
    final fresh = LocalSettingsRepository(
      _MemoryStorage(),
      ImagePickerService(),
    );
    await fresh.restore();
    expect(fresh.examAlertPopupEnabled, isTrue);
    expect(fresh.examAlertNotificationEnabled, isTrue);
    expect(fresh.scoreAlertPopupEnabled, isTrue);
    expect(fresh.scoreAlertNotificationEnabled, isTrue);

    // 老存档：用户关掉了「发送系统通知」→ 考试与成绩的通知都关，弹窗不受影响。
    final legacy = _MemoryStorage();
    legacy.values['alert_notification_enabled'] = false;
    final migrated = LocalSettingsRepository(legacy, ImagePickerService());
    await migrated.restore();
    expect(migrated.examAlertNotificationEnabled, isFalse);
    expect(migrated.scoreAlertNotificationEnabled, isFalse);
    expect(migrated.examAlertPopupEnabled, isTrue);
    expect(migrated.scoreAlertPopupEnabled, isTrue);

    // 新键一旦写入就独立持久化：只改成绩通知，考试通知保持关闭。
    await migrated.setScoreAlertNotificationEnabled(true);
    final reopened = LocalSettingsRepository(legacy, ImagePickerService());
    await reopened.restore();
    expect(reopened.scoreAlertNotificationEnabled, isTrue);
    expect(reopened.examAlertNotificationEnabled, isFalse);
  });
}
