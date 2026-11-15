import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/course_color_palette.dart';
import 'package:njust_schedule/models/background_image_transform.dart';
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
  test('背景图位置、缩放与旋转参数可持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    await settings.acceptCurrentPolicy(dataCollection: false);
    await settings.setScheduleBackgroundBytes(Uint8List.fromList([1, 2, 3]));
    await settings.setScheduleBackgroundTransform(
      const BackgroundImageTransform(
        scale: 1.8,
        offsetX: 0.12,
        offsetY: -0.2,
        rotationDegrees: 35,
      ),
    );
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();

    expect(reopened.scheduleBackgroundBytes, [1, 2, 3]);
    expect(reopened.scheduleBackgroundTransform.scale, 1.8);
    expect(reopened.scheduleBackgroundTransform.offsetX, 0.12);
    expect(reopened.scheduleBackgroundTransform.offsetY, -0.2);
    expect(reopened.scheduleBackgroundTransform.rotationDegrees, 35);
  });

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
    expect(
      settings.acceptedPolicyVersion,
      SettingsRepository.currentPolicyVersion,
    );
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

  test('课程配色方案持久化，未知存档回落到默认方案', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.courseColorScheme, CourseColorScheme.fresh);

    await settings.setCourseColorScheme(CourseColorScheme.ocean);
    await settings.setCourseColorOverride('code:A001', 0xFF8FD3C7);
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.courseColorScheme, CourseColorScheme.ocean);
    expect(reopened.courseColorOverrides['code:A001'], 0xFF8FD3C7);

    await reopened.setCourseColorOverride('code:A001', null);
    final reset = LocalSettingsRepository(storage, ImagePickerService());
    await reset.restore();
    expect(reset.courseColorOverrides, isEmpty);

    storage.values['course_color_scheme'] = 'unknown';
    final fallback = LocalSettingsRepository(storage, ImagePickerService());
    await fallback.restore();
    expect(fallback.courseColorScheme, CourseColorScheme.fresh);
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

  test('同步完成提示：默认开启；关闭后持久化，重新开启后恢复', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    // 新装用户默认看得到「已读取课表和开学日期」提示。
    expect(settings.showSyncReadyNotice, isTrue);

    // 提示条上点「不再提醒」= 写 false；重启（重新 restore）后依然关闭。
    await settings.setShowSyncReadyNotice(false);
    // 键名显式断言：它是用户已存偏好的锚点，改名会让老用户重新被打扰。
    expect(storage.values['sync_ready_notice_enabled'], false);
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.showSyncReadyNotice, isFalse);

    // 设置页开关重新打开：立即生效，之后再次重启也保持开启。
    await reopened.setShowSyncReadyNotice(true);
    expect(reopened.showSyncReadyNotice, isTrue);
    final again = LocalSettingsRepository(storage, ImagePickerService());
    await again.restore();
    expect(again.showSyncReadyNotice, isTrue);
  });

  test('课程实时通知默认关闭，用户开启后持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.courseNotificationEnabled, isFalse);
    await settings.setCourseNotificationEnabled(true);
    expect(storage.values['course_live_notification_enabled'], true);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.courseNotificationEnabled, isTrue);
  });

  test('课程提醒提前量默认 25 分钟，并限制在 10–60 分钟', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.courseReminderLeadMinutes, 25);
    expect(settings.courseNearEndNotificationEnabled, isFalse);

    await settings.setCourseReminderLeadMinutes(35);
    await settings.setCourseNearEndNotificationEnabled(true);
    expect(storage.values['course_reminder_lead_minutes'], '35');
    expect(storage.values['course_near_end_notification_enabled'], true);

    await settings.setCourseReminderLeadMinutes(5);
    expect(settings.courseReminderLeadMinutes, 10);
    await settings.setCourseReminderLeadMinutes(90);
    expect(settings.courseReminderLeadMinutes, 60);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.courseReminderLeadMinutes, 60);
    expect(reopened.courseNearEndNotificationEnabled, isTrue);
  });

  group('设备时间异常的提示频次', () {
    test('同一天最多一次，跨天重新允许，重启后仍然记得', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();

      final first = DateTime(2026, 10, 15, 8, 30);
      expect(settings.shouldPromptClockSkew(first), isTrue);

      await settings.markClockSkewPrompted(first);
      // 键名与取值都显式断言：这是"今天别再烦我"的锚点，改名或改格式都会让
      // 老用户在同一天里被重复打扰。
      expect(storage.values['clock_skew_prompted_on'], '2026-10-15');

      // 当天晚些时候再启动：不再弹。
      expect(
        settings.shouldPromptClockSkew(DateTime(2026, 10, 15, 21)),
        isFalse,
      );

      // 重启（重新 restore）后仍然记得今天弹过。
      final reopened = LocalSettingsRepository(storage, ImagePickerService());
      await reopened.restore();
      expect(
        reopened.shouldPromptClockSkew(DateTime(2026, 10, 15, 23, 59)),
        isFalse,
      );

      // 跨天：重新允许提示。
      expect(
        reopened.shouldPromptClockSkew(DateTime(2026, 10, 16, 0, 1)),
        isTrue,
      );
    });

    test('记录损坏时按"没弹过"处理：最多多弹一次，不会崩', () async {
      final storage = _MemoryStorage()..values['clock_skew_prompted_on'] = '乱码';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      expect(settings.shouldPromptClockSkew(DateTime(2026, 10, 15, 9)), isTrue);
    });
  });

  group('重叠课程的上下顺序存档', () {
    test('保存后持久化：重启能读回同一个组合的顺序', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.saveCourseOverlapOrder('组合A', const ['id:b', 'id:a']);
      expect(settings.courseOverlapOrders['组合A'], ['id:b', 'id:a']);

      final reopened = LocalSettingsRepository(storage, ImagePickerService());
      await reopened.restore();
      expect(reopened.courseOverlapOrders['组合A'], ['id:b', 'id:a']);
    });

    test('同一组合再次拖动整体覆盖，其它组合不受影响', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.saveCourseOverlapOrder('组合A', const ['id:a', 'id:b']);
      await settings.saveCourseOverlapOrder('组合B', const ['id:c', 'id:d']);
      await settings.saveCourseOverlapOrder('组合A', const ['id:b', 'id:a']);

      expect(settings.courseOverlapOrders['组合A'], ['id:b', 'id:a']);
      expect(settings.courseOverlapOrders['组合B'], ['id:c', 'id:d']);
    });

    test('空组合键 / 空顺序不写档：不给存档留无意义的空壳', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();

      await settings.saveCourseOverlapOrder('', const ['id:a']);
      await settings.saveCourseOverlapOrder('组合A', const []);

      expect(settings.courseOverlapOrders, isEmpty);
      expect(
        storage.values[LocalSettingsRepository.courseOverlapOrdersKey],
        isNull,
      );
    });

    test('存档损坏时当作没排过顺序（回到默认序），不影响其它设置', () async {
      final storage = _MemoryStorage()
        ..values[LocalSettingsRepository.courseOverlapOrdersKey] = '{不是 JSON';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      expect(settings.courseOverlapOrders, isEmpty);
    });

    test('形状不对的条目被丢弃，正常的条目保留', () async {
      final storage = _MemoryStorage()
        ..values[LocalSettingsRepository.courseOverlapOrdersKey] =
            '{"组合A":["id:b","id:a"],"组合B":"不是列表","组合C":[],'
            '"组合D":[1,""]}';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      expect(settings.courseOverlapOrders['组合A'], ['id:b', 'id:a']);
      expect(settings.courseOverlapOrders.containsKey('组合B'), isFalse);
      expect(settings.courseOverlapOrders.containsKey('组合C'), isFalse);
      // 非字符串元素转为字符串保留，空串丢弃。
      expect(settings.courseOverlapOrders['组合D'], ['1']);
    });

    test('顺序存档与背景图一样在同意协议之后才恢复', () async {
      // 存档里已经有内容，但本机从未同意协议：不把用户内容读进内存。
      final storage = _MemoryStorage()
        ..values[LocalSettingsRepository.courseOverlapOrdersKey] =
            '{"组合A":["id:b","id:a"]}';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      expect(settings.courseOverlapOrders, isEmpty);
    });
  });
}
