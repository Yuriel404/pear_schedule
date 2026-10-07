import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import 'diagnostic_log.dart';

/// 系统通知：考试安排与成绩出分各发一条。
///
/// ## 为什么要它
/// 弹窗只在 App 打开时看得见；学生更常遇到的场景是"上课时成绩突然出了"，
/// 这时候一条系统通知比下次打开 App 再弹窗有用得多。
///
/// ## 失败即静默
/// 通知是**锦上添花**：权限被拒、平台不支持（桌面端没有系统通知）、插件
/// 初始化失败，都不影响弹窗本身，也不打扰用户——只落一条诊断日志。因此这里
/// 的每个入口都返回 bool，调用方拿它决定要不要记日志，不拿它挡流程。
class AppNotificationService {
  AppNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    DiagnosticLog? diagnostics,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _diagnostics = diagnostics;

  final FlutterLocalNotificationsPlugin _plugin;
  final DiagnosticLog? _diagnostics;

  bool _initialized = false;

  /// 本平台能不能发通知；初始化失败后置为 false，之后不再重试。
  bool _available = true;
  bool get available => _available;

  /// 考试通知与成绩通知各占一个 id：同类型的新通知覆盖旧通知，
  /// 不会在通知栏里堆成一串。
  static const int examNotificationId = 3701;
  static const int scoreNotificationId = 3702;

  static const _examChannel = (
    id: 'exam_alerts',
    name: '考试安排提醒',
    description: '教务系统出现新的考试安排时提醒',
  );
  static const _scoreChannel = (
    id: 'score_alerts',
    name: '成绩通知',
    description: '当前学期有新成绩公布时提醒',
  );

  /// 发一条「新的考试安排」通知。
  Future<bool> notifyExams(List<ExamEntry> exams) async {
    if (exams.isEmpty) {
      return false;
    }
    final first = exams.first;
    final title = exams.length == 1
        ? '梨课程-考试通知'
        : '梨课程-考试通知（${exams.length} 门）';
    final body = exams.length == 1
        ? _joinParts([
            first.title,
            first.examTime,
            _roomOf(first),
          ])
        : '${first.title} 等 ${exams.length} 门课程已安排考试'
              '（${first.examTime}）';
    return _show(
      id: examNotificationId,
      channel: _examChannel,
      title: title,
      body: body,
      step: '发送考试通知',
    );
  }

  /// 发一条「成绩出了」通知。
  Future<bool> notifyScores(List<ScoreEntry> scores, {String? semester}) async {
    if (scores.isEmpty) {
      return false;
    }
    final first = scores.first;
    final title = scores.length == 1
        ? '梨课程-成绩通知'
        : '梨课程-成绩通知（${scores.length} 门）';
    final body = scores.length == 1
        ? _joinParts([
            first.title,
            '${first.score} 分',
            if (first.credit.isNotEmpty) '${first.credit} 学分',
          ])
        : '${first.title} 等 ${scores.length} 门课程已出分';
    return _show(
      id: scoreNotificationId,
      channel: _scoreChannel,
      title: title,
      body: semester == null || semester.isEmpty
          ? body
          : '$body（$semester）',
      step: '发送成绩通知',
    );
  }

  String _roomOf(ExamEntry exam) => exam.examRoom.isEmpty ? '' : exam.examRoom;

  String _joinParts(List<String> parts) =>
      parts.where((part) => part.trim().isNotEmpty).join(' · ');

  Future<bool> _show({
    required int id,
    required ({String id, String name, String description}) channel,
    required String title,
    required String body,
    required String step,
  }) async {
    if (!await _ensureReady()) {
      return false;
    }
    if (!await _requestPermission()) {
      _diagnostics?.addAction(step, detail: '权限未授予，已跳过', isError: false);
      return false;
    }
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
      );
      _diagnostics?.addAction(step, detail: title);
      return true;
    } catch (error) {
      // 通知失败不阻断弹窗：只留痕，方便后面排查是哪个平台发不出来。
      _diagnostics?.addAction('$step · 失败', detail: '$error', isError: true);
      return false;
    }
  }

  /// 首次使用前才初始化：启动时没必要为通知付这个代价。
  Future<bool> _ensureReady() async {
    if (!_available) {
      return false;
    }
    if (_initialized) {
      return true;
    }
    try {
      final result = await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // 权限留到 _requestPermission 里按需申请：初始化就弹权限框，
          // 用户还没看到任何通知，会莫名其妙。
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
          macOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
          linux: LinuxInitializationSettings(defaultActionName: '打开'),
          windows: WindowsInitializationSettings(
            appName: '梨课程',
            appUserModelId: 'com.njustschedule.njust_schedule',
            guid: '6f1a0f2e-9c1b-4d2a-8f7e-3b5c8d9e0a11',
          ),
        ),
      );
      _initialized = true;
      if (result == false) {
        _available = false;
      }
    } catch (error) {
      _available = false;
      _diagnostics?.addAction(
        '初始化通知 · 失败',
        detail: '$error',
        isError: true,
      );
    }
    return _available;
  }

  /// 申请发通知的权限；不需要申请 / 已在别的平台时返回 true。
  Future<bool> _requestPermission() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        // Android 13+ 的 POST_NOTIFICATIONS；更老的版本是 no-op。
        return await android.requestNotificationsPermission() ?? true;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              sound: true,
              badge: true,
            ) ??
            true;
      }
      final macos = _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >();
      if (macos != null) {
        return await macos.requestPermissions(
              alert: true,
              sound: true,
              badge: true,
            ) ??
            true;
      }
      // Linux / Windows / Web：系统自己决定能不能显示，插件无需申请。
      return true;
    } catch (error) {
      _diagnostics?.addAction(
        '申请通知权限 · 失败',
        detail: '$error',
        isError: true,
      );
      return false;
    }
  }
}
