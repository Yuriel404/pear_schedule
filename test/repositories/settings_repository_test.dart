import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/course_color_sets.dart';
import 'package:njust_schedule/models/app_center_layout.dart';
import 'package:njust_schedule/models/background_image_transform.dart';
import 'package:njust_schedule/models/course_color_override.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/models/dorm_energy_slots.dart';
import 'package:njust_schedule/repositories/settings_repository.dart';
import 'package:njust_schedule/services/demo_session.dart';
import 'package:njust_schedule/services/image_picker_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/webvpn_channel.dart';

/// 内存版存档，与 `test/widgets/course_text_display_test.dart` 里的同款。
class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  /// 读这个键时抛异常：用来模拟 `restore()` 中途失败（例如背景视频文件检查
  /// 或某个键读到坏数据）。
  String? throwOnKey;

  /// false 表示存储整体不可用：`open()` 直接失败，写也写不进去。
  bool writable = true;

  void _guard(String? key) {
    if (!writable) throw StateError('storage unavailable');
    if (key != null && key == throwOnKey) throw StateError('bad value: $key');
  }

  @override
  Future<PreferencesService> open() async {
    _guard(null);
    return this;
  }

  @override
  String? getString(String key) {
    _guard(key);
    return values[key] as String?;
  }

  @override
  bool? getBool(String key) {
    _guard(key);
    return values[key] as bool?;
  }

  @override
  double? getDouble(String key) {
    _guard(key);
    return (values[key] as num?)?.toDouble();
  }

  @override
  Future<bool> setString(String key, String value) async {
    _guard(key);
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _guard(key);
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _guard(key);
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _guard(key);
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

  test('课表页姓名学号默认显示，关闭后可持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.showStudentNameInSchedule, isTrue);
    await settings.setShowStudentNameInSchedule(false);
    expect(settings.showStudentNameInSchedule, isFalse);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.showStudentNameInSchedule, isFalse);
    expect(storage.values['show_student_name_in_schedule'], isFalse);
  });

  test('极简课表抬头默认关闭，开启后可持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.scheduleMinimalHeaderEnabled, isFalse);
    await settings.setScheduleMinimalHeaderEnabled(true);
    expect(settings.scheduleMinimalHeaderEnabled, isTrue);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.scheduleMinimalHeaderEnabled, isTrue);
    expect(storage.values['schedule_minimal_header_enabled'], isTrue);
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

  test('半写存档（版本号是当前版、同意布尔却是 false）仍要重新弹政策', () async {
    final storage = _MemoryStorage();
    // 写入只成功了一半：版本号落盘了，同意布尔没有。
    storage.values['user_agreement_accepted'] = false;
    storage.values['user_agreement_version'] = '2';
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    // 只按版本号判断会认为「不用再问」，界面却因为布尔为 false 进不去——
    // 用户既看不到弹窗，也永远出不了「未同意无法使用」那句提示。
    expect(settings.hasAcceptedUserAgreement, isFalse);
    expect(settings.needsPolicyConsent, isTrue);
  });

  test('同意后即使恢复设置抛异常，也按已同意放行', () async {
    // 让 restore() 在中途（读完同意状态之后）抛异常，模拟背景视频检查 /
    // 某个键读到坏数据这类失败。
    final storage = _MemoryStorage()..throwOnKey = 'background_sync_enabled';
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    var notified = 0;
    settings.addListener(() => notified++);

    await settings.acceptCurrentPolicy(dataCollection: false);

    expect(settings.hasAcceptedUserAgreement, isTrue);
    expect(settings.needsPolicyConsent, isFalse);
    // 界面必须收到通知，否则会停在「未同意」页面上不动。
    expect(notified, greaterThan(0));
    // 写盘本身是成功的：下次启动照样读得回来。
    expect(
      storage.values[LocalSettingsRepository.userAgreementAcceptedKey],
      isTrue,
    );
  });

  test('存储完全不可写时，本次会话仍按已同意放行', () async {
    final storage = _MemoryStorage()..writable = false;
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    // 存储不可用时启动阶段的 restore() 本来就会失败。
    try {
      await settings.restore();
    } catch (_) {}

    await settings.acceptCurrentPolicy(dataCollection: true);

    // 存不进去是存储的问题，不该让用户看到「点了同意还是未同意」；
    // 下次启动会重新问一次（那才与存档一致）。
    expect(settings.hasAcceptedUserAgreement, isTrue);
    expect(settings.dataCollectionEnabled, isTrue);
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

  test('配色集选择持久化，未知存档回落到默认配色', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.courseColorSetId, defaultCourseColorSetId);
    expect(settings.activeCourseColorSet.id, defaultCourseColorSetId);

    await settings.setCourseColorSetId('ocean');
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.courseColorSetId, 'ocean');
    expect(reopened.activeCourseColorSet.id, 'ocean');

    // 指向不存在的集合时不写入，避免存档里出现悬空引用。
    await reopened.setCourseColorSetId('nope');
    expect(reopened.courseColorSetId, 'ocean');

    // 存档里被人为写成未知值时，读取侧要能自己回落到默认集合。
    storage.values['course_color_scheme'] = 'unknown';
    final fallback = LocalSettingsRepository(storage, ImagePickerService());
    await fallback.restore();
    expect(fallback.activeCourseColorSet.id, defaultCourseColorSetId);
  });

  test('课程颜色覆盖支持三级作用域，旧存档按「这门课」迁移', () async {
    final storage = _MemoryStorage();
    // 旧版存档：键是裸身份键，值是色值。
    storage.values['course_color_overrides'] = '{"code:A001":4289356863}';
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(
      settings.courseColorOverrides[courseColorOverrideKey(
        identity: 'code:A001',
        scope: CourseColorScope.course,
      )],
      4289356863,
    );

    // 这一周覆盖优先级高于「这门课」，但只在指定周生效。
    await settings.setCourseColorOverrideAt(
      identity: 'code:A001',
      scope: CourseColorScope.week,
      week: 5,
      colorValue: 0xFFF6C177,
    );
    expect(
      resolveCourseColorOverrideValue(
        settings.courseColorOverrides,
        'code:A001',
        week: 5,
      ),
      0xFFF6C177,
    );
    expect(
      resolveCourseColorOverrideValue(
        settings.courseColorOverrides,
        'code:A001',
        week: 6,
      ),
      4289356863,
    );

    // 「这一次」再高一级，且只对这一节的实例生效。
    await settings.setCourseColorOverrideAt(
      identity: 'code:A001',
      scope: CourseColorScope.instance,
      week: 5,
      dayIndex: 1,
      startSection: 2,
      colorValue: 0xFF8DB6F7,
    );
    expect(
      resolveCourseColorOverrideValue(
        settings.courseColorOverrides,
        'code:A001',
        week: 5,
        dayIndex: 1,
        startSection: 2,
      ),
      0xFF8DB6F7,
    );
    expect(
      resolveCourseColorOverrideValue(
        settings.courseColorOverrides,
        'code:A001',
        week: 5,
        dayIndex: 2,
        startSection: 2,
      ),
      0xFFF6C177,
    );

    // 清除「这门课」不能顺手把周级/实例级记录一起清掉。
    await settings.setCourseColorOverride('code:A001', null);
    expect(
      settings.courseColorOverrides[courseColorOverrideKey(
        identity: 'code:A001',
        scope: CourseColorScope.course,
      )],
      isNull,
    );
    expect(
      settings.courseColorOverrides[courseColorOverrideKey(
        identity: 'code:A001',
        scope: CourseColorScope.week,
        week: 5,
      )],
      0xFFF6C177,
    );

    await settings.clearCourseColorOverrides('code:A001');
    expect(settings.courseColorOverrides, isEmpty);
  });

  test('自建配色集可保存、可删除，删掉当前集合时回落到默认', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    const custom = CourseColorSet(
      id: 'user:1',
      label: '我的配色',
      colors: [Color(0xFF8FD3C7), Color(0xFFF6C177), Color(0xFF8DB6F7)],
    );
    await settings.saveCustomCourseColorSet(custom);
    expect(settings.customCourseColorSets.length, 1);
    expect(settings.courseColorSets.length, builtInCourseColorSets.length + 1);

    await settings.setCourseColorSetId('user:1');
    expect(settings.activeCourseColorSet.label, '我的配色');

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.customCourseColorSets.single.label, '我的配色');
    expect(reopened.activeCourseColorSet.id, 'user:1');

    await reopened.deleteCustomCourseColorSet('user:1');
    expect(reopened.customCourseColorSets, isEmpty);
    expect(reopened.activeCourseColorSet.id, defaultCourseColorSetId);

    // 内置集合不能被当成自建集合覆盖或删除。
    await reopened.saveCustomCourseColorSet(
      const CourseColorSet(
        id: 'ocean',
        label: '假的',
        colors: [Color(0xFF000000)],
        builtIn: true,
      ),
    );
    expect(reopened.customCourseColorSets, isEmpty);
  });

  test('课表协作提示与叠加对象可持久化', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();

    expect(settings.collaborationNoticeDismissed, isFalse);
    expect(settings.visiblePeerIds, isEmpty);

    await settings.setCollaborationNoticeDismissed(true);
    await settings.setVisiblePeerIds(['peer-a', ' peer-b ', 'peer-a', '']);

    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.collaborationNoticeDismissed, isTrue);
    expect(reopened.visiblePeerIds, ['peer-a', 'peer-b']);

    await reopened.setVisiblePeerIds(const []);
    expect(storage.values.containsKey('visible_peer_ids'), isFalse);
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

  test('课程实时通知默认关闭，开启后持久化', () async {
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

  group('应用中心布局与常用', () {
    test('默认是两列卡片，改过之后重启仍然保留', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      // 不给老用户改默认观感：没存过就是卡片。
      expect(settings.appCenterLayout, AppCenterLayout.card);

      await settings.setAppCenterLayout(AppCenterLayout.grid);

      final reopened = LocalSettingsRepository(storage, ImagePickerService());
      await reopened.restore();
      expect(reopened.appCenterLayout, AppCenterLayout.grid);
    });

    test('未知的布局存档回落到卡片，不抛异常', () async {
      final storage = _MemoryStorage()
        ..values['app_center_layout'] = 'some-future-layout';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      expect(settings.appCenterLayout, AppCenterLayout.card);
    });

    test('常用列表去重、去空并截到上限', () async {
      final settings = LocalSettingsRepository(
        _MemoryStorage(),
        ImagePickerService(),
      );
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.setAppCenterFavorites([
        'scores',
        '  scores  ',
        '',
        'library',
        for (var i = 0; i < 10; i++) 'extra-$i',
      ]);

      final favorites = settings.appCenterFavorites;
      expect(favorites.first, 'scores');
      expect(favorites[1], 'library');
      expect(favorites.length, SettingsRepository.maxAppCenterFavorites);
      // 顺序保留：后加入的排在后面。
      expect(favorites[2], 'extra-0');
    });

    test('常用列表存成 JSON 字符串，坏数据只当作没有收藏', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.setAppCenterFavorites(['scores', 'exams']);

      final raw = storage.values['app_center_favorites'];
      expect(raw, isA<String>());
      expect(raw, contains('scores'));

      final broken = _MemoryStorage()
        ..values['app_center_favorites'] = '{"not":"a list"}';
      final reopened = LocalSettingsRepository(broken, ImagePickerService());
      await reopened.restore();
      await reopened.acceptCurrentPolicy(dataCollection: false);
      expect(reopened.appCenterFavorites, isEmpty);
    });

    test('侧栏应用列表去重、去空并截到上限，顺序保留', () async {
      final settings = LocalSettingsRepository(
        _MemoryStorage(),
        ImagePickerService(),
      );
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.setDesktopSidebarAppIds([
        'scores',
        '  scores  ',
        '',
        'library',
        for (var i = 0; i < 10; i++) 'extra-$i',
      ]);

      final pinned = settings.desktopSidebarAppIds;
      expect(pinned.first, 'scores');
      expect(pinned[1], 'library');
      expect(pinned.length, SettingsRepository.maxDesktopSidebarApps);
      expect(pinned[2], 'extra-0');
    });

    test('侧栏应用存成 JSON 字符串，坏数据当作空列表', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      await settings.acceptCurrentPolicy(dataCollection: false);

      await settings.setDesktopSidebarAppIds(['exams', 'library']);

      final raw = storage.values['desktop_sidebar_app_ids'];
      expect(raw, isA<String>());
      expect(raw, contains('exams'));

      final broken = _MemoryStorage()
        ..values['desktop_sidebar_app_ids'] = '{"not":"a list"}';
      final reopened = LocalSettingsRepository(broken, ImagePickerService());
      await reopened.restore();
      await reopened.acceptCurrentPolicy(dataCollection: false);
      expect(reopened.desktopSidebarAppIds, isEmpty);
    });
  });

  group('网络连接方式', () {
    test('默认直连，改动后持久化', () async {
      final storage = _MemoryStorage();
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      expect(settings.networkChannel, NetworkChannel.direct);

      await settings.setNetworkChannel(NetworkChannel.webvpn);

      // 存档值是固定字符串：改了会让旧版本读不到。
      expect(storage.values['network_channel'], 'webvpn');
      final reopened = LocalSettingsRepository(storage, ImagePickerService());
      await reopened.restore();
      expect(reopened.networkChannel, NetworkChannel.webvpn);
      expect(reopened.networkChannel.storageValue, 'webvpn');
      expect(reopened.networkChannel.label, '仅 WebVPN');
    });

    test('存档损坏或未知取值时回落到直连', () async {
      final storage = _MemoryStorage()..values['network_channel'] = 'sangfor';
      final settings = LocalSettingsRepository(storage, ImagePickerService());
      await settings.restore();
      expect(settings.networkChannel, NetworkChannel.direct);
    });

    test('切换后通知监听者，便于网络层同步', () async {
      final settings = LocalSettingsRepository(
        _MemoryStorage(),
        ImagePickerService(),
      );
      await settings.restore();
      var notified = 0;
      settings.addListener(() => notified += 1);

      await settings.setNetworkChannel(NetworkChannel.automatic);

      expect(notified, 1);
    });
  });

  test('宿舍摘要列表可持久化且同一间去重，清空后恢复为未添加', () async {
    final storage = _MemoryStorage();
    final first = LocalSettingsRepository(storage, ImagePickerService());
    await first.restore();
    const nanjing = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307-C',
      balance: 447.12,
      key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
    );
    const living = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307客厅',
      balance: 40.54,
      key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅',
    );
    const jiangyin = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '10舍103',
      balance: 80.91,
      key: '10103',
    );
    await first.upsertDormEnergyMemo(nanjing);
    await first.upsertDormEnergyMemo(living);
    await first.upsertDormEnergyMemo(jiangyin);

    final restored = LocalSettingsRepository(storage, ImagePickerService());
    await restored.restore();
    expect(restored.dormEnergyMemos.length, 3);
    expect(restored.dormEnergyMemos[0].roomLabel, '27舍1307-C');
    expect(restored.dormEnergyMemos[1].roomLabel, '27舍1307客厅');
    expect(restored.dormEnergyMemos[2].roomLabel, '10舍103');

    await restored.upsertDormEnergyMemo(
      const DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307-C',
        balance: 500,
        key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
      ),
    );
    expect(restored.dormEnergyMemos.length, 3);
    expect(restored.dormEnergyMemos[0].balance, 500);

    await restored.removeDormEnergyMemo(living.storageIdentity);
    expect(restored.dormEnergyMemos.map((m) => m.roomLabel), ['27舍1307-C', '10舍103']);

    await restored.setDormEnergyMemos(const []);
    final cleared = LocalSettingsRepository(storage, ImagePickerService());
    await cleared.restore();
    expect(cleared.dormEnergyMemos, isEmpty);
  });

  test('旧版单条摘要存档自动迁移为列表', () async {
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.dormEnergyMemoStorageKey,
      '{"campus":"jiangyin","room":"10舍103","balance":80.91}',
    );
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.dormEnergyMemos.length, 1);
    expect(settings.dormEnergyMemos.first.roomLabel, '10舍103');

    await settings.upsertDormEnergyMemo(
      const DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '10舍104',
        balance: 10,
        key: '10104',
      ),
    );
    expect(settings.dormEnergyMemos.length, 2);
    expect(storage.getString(SettingsRepository.dormEnergyMemoStorageKey), isNull);
  });

  test('后台改写摘要后前台可以重读内存', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    await settings.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307-C',
        balance: 447.12,
      ),
    ]);
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      '[{"campus":"nanjing","room":"27舍1307-C","balance":500}]',
    );
    await settings.reloadDormEnergyMemo();
    expect(settings.dormEnergyMemos.single.balance, 500);
  });

  test('个人页显示选择：最多两间、去重，持久化并随移除清理', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.dormEnergyPersonalPicks, isEmpty);

    await settings.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '06舍601',
        balance: 285.0,
        key: '06601',
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '06舍602',
        balance: 65.28,
        key: '06602',
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '06舍603',
        balance: 81.76,
        key: '06603',
      ),
    ]);
    await settings.setDormEnergyPersonalPicks(const [
      'jiangyin:06601',
      'jiangyin:06601',
      'jiangyin:06602',
      'jiangyin:06603',
    ]);
    expect(settings.dormEnergyPersonalPicks,
        ['jiangyin:06601', 'jiangyin:06602']);

    final restored = LocalSettingsRepository(storage, ImagePickerService());
    await restored.restore();
    expect(restored.dormEnergyPersonalPicks.length, 2);

    await restored.removeDormEnergyMemo('jiangyin:06601');
    expect(restored.dormEnergyPersonalPicks, ['jiangyin:06602']);
  });

  test('picks 显式清空后保持为空（与从没设置区分）', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.dormEnergyPersonalPicksSet, isFalse);
    await settings.setDormEnergyPersonalPicks(const []);
    expect(settings.dormEnergyPersonalPicksSet, isTrue);
    expect(settings.dormEnergyPersonalPicks, isEmpty);
    final restored = LocalSettingsRepository(storage, ImagePickerService());
    await restored.restore();
    expect(restored.dormEnergyPersonalPicksSet, isTrue);
    expect(restored.dormEnergyPersonalPicks, isEmpty);
  });

  test('电费页槽位可持久化、可清空', () async {
    final storage = _MemoryStorage();
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.dormEnergySlots.isEmpty, isTrue);

    await settings.setDormEnergySlots(
      const DormEnergySlots(
        nanjing: DormEnergyCampusSlots(slot1: 'nanjing:key1'),
        jiangyin: DormEnergyCampusSlots(
          slot1: 'jiangyin:06601',
          slot2: 'jiangyin:06602',
        ),
      ),
    );
    final restored = LocalSettingsRepository(storage, ImagePickerService());
    await restored.restore();
    expect(restored.dormEnergySlots.nanjing.slot1, 'nanjing:key1');
    expect(restored.dormEnergySlots.jiangyin.slot2, 'jiangyin:06602');

    await restored.setDormEnergySlots(const DormEnergySlots());
    expect(restored.dormEnergySlots.isEmpty, isTrue);
  });

  test('南京宿舍成功查询标记可持久化与清除', () async {
    final storage = _MemoryStorage();
    final first = LocalSettingsRepository(storage, ImagePickerService());
    await first.restore();
    expect(first.nanjingDormKnown, isFalse);

    await first.setNanjingDormKnown(true);
    final restored = LocalSettingsRepository(storage, ImagePickerService());
    await restored.restore();
    expect(restored.nanjingDormKnown, isTrue);

    await restored.setNanjingDormKnown(false);
    final cleared = LocalSettingsRepository(storage, ImagePickerService());
    await cleared.restore();
    expect(cleared.nanjingDormKnown, isFalse);
  });

  test('宿舍电费绑定按学号分档：首次归属迁移全局键，换号互不可见', () async {
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      '[{"campus":"jiangyin","room":"10舍103","balance":80.91}]',
    );
    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    expect(settings.dormEnergyAccountId, isEmpty);
    expect(settings.dormEnergyMemos.length, 1);

    // 首次归属：把全局键迁移到该学号下并删除全局键。
    await settings.useDormEnergyAccount('2026000001');
    expect(settings.dormEnergyAccountId, '2026000001');
    expect(settings.dormEnergyMemos.length, 1);
    expect(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
      isNull,
    );
    expect(
      storage.getString('dorm_energy_memos_2026000001'),
      isNotNull,
    );

    // 换到另一个学号：只看到它自己的（此处为空）绑定。
    await settings.useDormEnergyAccount('2026000002');
    expect(settings.dormEnergyAccountId, '2026000002');
    expect(settings.dormEnergyMemos, isEmpty);

    // 再切回第一个学号：读到它自己的分档。
    await settings.useDormEnergyAccount('2026000001');
    expect(settings.dormEnergyMemos.length, 1);
    expect(settings.dormEnergyMemos.single.roomLabel, '10舍103');

    // 重新打开仓库后归属学号仍然保留。
    final reopened = LocalSettingsRepository(storage, ImagePickerService());
    await reopened.restore();
    expect(reopened.dormEnergyAccountId, '2026000001');
    expect(reopened.dormEnergyMemos.length, 1);
  });

  test('首次归属迁移全部电费键（含布尔标记），每个学号只读自己的分档', () async {
    const sidA = '2026000001';
    const sidB = '2026000002';
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.jiangyinDormRoomStorageKey,
      '10103',
    );
    await storage.setString(
      SettingsRepository.dormEnergyMemosStorageKey,
      '[{"campus":"jiangyin","room":"10舍103","balance":80.91,"key":"10103"}]',
    );
    await storage.setString(
      SettingsRepository.dormEnergyPersonalPicksStorageKey,
      '["jiangyin:10103"]',
    );
    await storage.setString(
      SettingsRepository.dormEnergySlotsStorageKey,
      '{"jiangyin":{"slot1":"jiangyin:10103"}}',
    );
    await storage.setBool(SettingsRepository.nanjingDormKnownStorageKey, true);

    // B 已经有自己的分档，A 的首次归属不能把它覆盖。
    await storage.setString(
      SettingsRepository.dormEnergyAccountKey(
        SettingsRepository.dormEnergyMemosStorageKey,
        sidB,
      ),
      '[{"campus":"nanjing","room":"27舍1307-C","balance":45.67,"key":"nju"}]',
    );

    final settings = LocalSettingsRepository(storage, ImagePickerService());
    await settings.restore();
    await settings.useDormEnergyAccount(sidA);

    expect(settings.jiangyinDormRoom, '10103');
    expect(settings.dormEnergyMemos.single.roomLabel, '10舍103');
    expect(settings.dormEnergyPersonalPicks, ['jiangyin:10103']);
    expect(settings.dormEnergyPersonalPicksSet, isTrue);
    expect(settings.dormEnergySlots.jiangyin.slot1, 'jiangyin:10103');
    expect(settings.nanjingDormKnown, isTrue);

    // 旧全局键（含布尔键）已迁走。
    expect(
      storage.getString(SettingsRepository.jiangyinDormRoomStorageKey),
      isNull,
    );
    expect(
      storage.getString(SettingsRepository.dormEnergyMemosStorageKey),
      isNull,
    );
    expect(
      storage.getString(SettingsRepository.dormEnergyPersonalPicksStorageKey),
      isNull,
    );
    expect(
      storage.getString(SettingsRepository.dormEnergySlotsStorageKey),
      isNull,
    );
    expect(
      storage.getBool(SettingsRepository.nanjingDormKnownStorageKey),
      isNull,
    );

    // 切到 B：只看到 B 自己的绑定，A 的键不受影响。
    await settings.useDormEnergyAccount(sidB);
    expect(settings.jiangyinDormRoom, isNull);
    expect(settings.dormEnergyMemos.single.roomLabel, '27舍1307-C');
    expect(settings.dormEnergyPersonalPicksSet, isFalse);
    expect(settings.dormEnergySlots.isEmpty, isTrue);
    expect(settings.nanjingDormKnown, isFalse);
    expect(
      storage.getString(
        SettingsRepository.dormEnergyAccountKey(
          SettingsRepository.dormEnergyMemosStorageKey,
          sidA,
        ),
      ),
      contains('10舍103'),
    );
  });

  test('演示态电费使用独立分档，不读取或改动真实账号的绑定', () async {
    const sidA = '2026000001';
    final storage = _MemoryStorage();
    await storage.setString(
      SettingsRepository.dormEnergyAccountIdStorageKey,
      sidA,
    );
    final realKey = SettingsRepository.dormEnergyAccountKey(
      SettingsRepository.dormEnergyMemosStorageKey,
      sidA,
    );
    await storage.setString(
      realKey,
      '[{"campus":"jiangyin","room":"10舍103","balance":80.91,"key":"10103"}]',
    );
    final demo = DemoSession()..activate();
    final settings = LocalSettingsRepository(
      storage,
      ImagePickerService(),
      demoSession: demo,
    );
    await settings.restore();
    await settings.useDormEnergyAccount(DemoSession.studentId);
    expect(settings.dormEnergyMemos, isEmpty);
    expect(settings.dormEnergyAccountId, sidA);

    // 演示态里添加宿舍只写 demo 分档，不碰真实账号。
    await settings.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '演示宿舍',
        balance: 1.0,
        key: 'demo-room',
      ),
    ]);
    expect(
      storage.getString(
        SettingsRepository.dormEnergyAccountKey(
          SettingsRepository.dormEnergyMemosStorageKey,
          DemoSession.studentId,
        ),
      ),
      contains('演示宿舍'),
    );
    expect(storage.getString(realKey), contains('10舍103'));
    expect(
      storage.getString(SettingsRepository.dormEnergyAccountIdStorageKey),
      sidA,
    );

    // 退出演示后重新按真实学号载入，仍是原来的绑定。
    demo.deactivate();
    await settings.useDormEnergyAccount(sidA);
    expect(settings.dormEnergyMemos.single.roomLabel, '10舍103');
  });
}
