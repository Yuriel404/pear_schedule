import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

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
    bool requestPermissionWhenNeeded = true,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _diagnostics = diagnostics,
       _requestPermissionWhenNeeded = requestPermissionWhenNeeded;

  final FlutterLocalNotificationsPlugin _plugin;
  final DiagnosticLog? _diagnostics;
  final bool _requestPermissionWhenNeeded;

  bool _initialized = false;

  /// 本平台能不能发通知；初始化失败后置为 false，之后不再重试。
  bool _available = true;
  bool get available => _available;

  /// 考试通知与成绩通知各占一个 id：同类型的新通知覆盖旧通知，
  /// 不会在通知栏里堆成一串。
  static const int examNotificationId = 3701;
  static const int scoreNotificationId = 3702;

  /// 「已排好的考试改了时间 / 地点」「已出分的课改了分数」各占一个 id：
  /// 与上面的"新增"分开，两条通知都能留在通知栏里，不会互相覆盖。
  static const int examUpdateNotificationId = 3703;
  static const int scoreUpdateNotificationId = 3704;

  /// 开发包专用的「后台同步记录」通知：只用于确认后台确实跑了、抓到了什么。
  ///
  /// 正式包永远不出现（见 `BackgroundSyncService._traceRunIfDevBuild`）。
  static const int backgroundSyncTraceNotificationId = 3705;

  /// 「下周课表变化」单独占一个 id：一周最多一条，关掉开关时能整条撤下。
  static const int weekChangeNotificationId = 3706;

  /// 番茄钟阶段结束的提醒。
  static const int pomodoroNotificationId = 3707;

  /// 点击通知时要去的页面：考试页 / 成绩页。
  ///
  /// 通知只在通知栏里说"有新的考试"，点进去应该直接落在对应页面上，
  /// 而不是让用户自己在应用里找。
  static const String examPayload = 'exams';
  static const String scorePayload = 'scores';

  /// 成绩通知里出现“成绩请评教”等字样时，点通知直接进入评教页。
  static const String evaluationPayload = 'evaluation';

  /// 选出一次成绩变动通知点击后的目标。
  static String payloadForScoreChanges(Iterable<ScoreChange> changes) {
    return scoreChangesHaveEvaluationPrompt(changes)
        ? evaluationPayload
        : scorePayload;
  }

  /// 点开「下周课表变化」通知要去的页面（周次变化提醒设置页，含完整清单）。
  static const String weekChangePayload = 'week_change';

  /// App 正在前台时点击通知的回调（payload 只会在前台 isolate 里收到）。
  ///
  /// 界面监听它并跳转；读完后由界面置空，避免同一次点击被处理两次。
  final ValueNotifier<String?> tapPayload = ValueNotifier<String?>(null);

  static const _examChannel = (
    id: 'exam_alerts',
    name: '考试安排提醒',
    description: '教务系统出现新的考试安排时提醒',
  );
  static const _scoreChannel = (
    id: 'score_alerts',
    name: '成绩通知',
    description: '教务成绩出现新增、改分或记录变更时提醒',
  );

  /// 日程提醒频道。用户在系统设置里可以单独关掉它而不影响考试与成绩。
  static const agendaChannel = (
    id: 'agenda_reminders',
    name: '日程提醒',
    description: '日程与待办到点前提醒',
  );

  /// 后台同步记录（**只有开发包会用到**）。
  ///
  /// 独立通道是为了让用户可以单独关掉它而不影响考试 / 成绩提醒——开发包天天
  /// 弹记录通知很吵，但那正是它存在的意义，所以给一个能单独关闭的通道。
  static const _backgroundSyncTraceChannel = (
    id: 'background_sync_trace',
    name: '后台同步记录（开发版）',
    description: '开发包记录后台每次同步的结果，正式包不会出现',
  );

  static const _weekChangeChannel = (
    id: 'week_change_alerts',
    name: '下周课表变化',
    description: '每周提醒下周新开课、结课与调课',
  );

  static const _pomodoroChannel = (
    id: 'pomodoro_alerts',
    name: '番茄钟提醒',
    description: '专注与休息阶段结束时提醒',
  );

  /// 发一条番茄钟的阶段结束提醒。
  ///
  /// 番茄钟页面在前台时由页面自己提示，不会调用这里；本方法只用于用户离开
  /// 页面后仍要提醒的场景。
  Future<bool> notifyPomodoro({
    required bool focusFinished,
    required int nextMinutes,
  }) {
    return _show(
      id: pomodoroNotificationId,
      channel: _pomodoroChannel,
      title: focusFinished ? '梨课程-专注结束' : '梨课程-休息结束',
      body: focusFinished ? '休息 $nextMinutes 分钟' : '开始下一个专注',
      step: '发送番茄钟提醒',
    );
  }

  /// 发一条「下周课表变化」通知。
  ///
  /// 文案（标题与正文）由 `course_week_change_copy.dart` 统一产出，这里只负责
  /// 投递——避免通知与卡片各长一套措辞。
  Future<bool> notifyWeekChange({required String title, required String body}) {
    if (title.trim().isEmpty || body.trim().isEmpty) {
      return Future.value(false);
    }
    return _show(
      id: weekChangeNotificationId,
      channel: _weekChangeChannel,
      title: title,
      body: body,
      payload: weekChangePayload,
      step: '发送周次变化通知',
    );
  }

  /// 撤下已经发出的「下周课表变化」通知。
  ///
  /// 开关的语义是「别再提醒我」，通知栏里留一条残影等于没关。
  Future<void> cancelWeekChange() async {
    if (!await _ensureReady()) return;
    try {
      await _plugin.cancel(id: weekChangeNotificationId);
    } catch (error) {
      _diagnostics?.addAction('撤下周次变化通知  失败', detail: '$error', isError: true);
    }
  }

  /// 发一条后台同步记录（开发包专用）。
  ///
  /// 它**不受**「系统通知」开关影响：那是给用户的功能开关，而这条是给
  /// 开发者的记录——但要受系统通知权限约束，权限没授予就发不出去（返回 false）。
  Future<bool> notifyBackgroundSyncTrace({
    required bool succeeded,
    required String detail,
  }) {
    return _show(
      id: backgroundSyncTraceNotificationId,
      channel: _backgroundSyncTraceChannel,
      title: succeeded ? '后台同步记录' : '后台同步记录（未成功）',
      body: detail,
      step: '发送后台同步记录',
    );
  }

  /// 发一条「考试安排」通知。
  ///
  /// [updated] 为 true 表示这不是新排的考试，而是**已有考试改了时间 / 地点**：
  /// 值得提醒，但不能说成"又多了一门考试"。
  Future<bool> notifyExams(
    List<ExamEntry> exams, {
    bool updated = false,
    String? Function(ExamEntry exam)? teacherOf,
  }) async {
    if (exams.isEmpty) {
      return false;
    }
    final first = exams.first;
    final label = updated ? '考试安排调整' : '考试通知';
    final title = exams.length == 1
        ? '梨课程-$label'
        : '梨课程-$label（${exams.length} 门）';
    final teacher = (teacherOf?.call(first) ?? '').trim();
    final time = _examTimeWithWeekday(first);
    final body = exams.length == 1
        ? _joinParts([
            first.title,
            time,
            _roomOf(first),
            if (teacher.isNotEmpty) '任课教师 $teacher',
          ])
        : updated
        ? '${first.title} 等 ${exams.length} 门课程的考试安排已调整'
        : '${first.title} 等 ${exams.length} 门课程已安排考试'
              '（$time）';
    return _show(
      id: updated ? examUpdateNotificationId : examNotificationId,
      channel: _examChannel,
      title: title,
      body: body,
      payload: examPayload,
      step: updated ? '发送考试调整通知' : '发送考试通知',
    );
  }

  /// 发一条「成绩变动」通知。
  ///
  /// 教务表里多出记录、少掉记录、或某条记录的分数变了，都算变动；不再区分
  /// “新出分”与“改分/补考/重修”，文案统一按变动写。
  Future<bool> notifyScoreChanges(List<ScoreChange> changes) async {
    if (changes.isEmpty) {
      return false;
    }
    final added = <ScoreEntry>[for (final change in changes) ...change.added];
    final removedCount = changes.fold<int>(
      0,
      (sum, change) => sum + change.removed.length,
    );
    final first = changes.first;
    final hasAdded = added.isNotEmpty;
    final label = hasAdded ? '成绩有变动' : '成绩记录变更';
    final title = changes.length == 1
        ? '梨课程-$label'
        : '梨课程-$label（${changes.length} 门）';
    var body = _scoreChangeBody(
      first: first,
      added: added,
      removedCount: removedCount,
      groupCount: changes.length,
    );
    if (scoreChangesHaveEvaluationPrompt(changes) && !body.contains('评教')) {
      body = '$body，请评教';
    }
    return _show(
      id: hasAdded ? scoreNotificationId : scoreUpdateNotificationId,
      channel: _scoreChannel,
      title: title,
      body: body,
      payload: payloadForScoreChanges(changes),
      step: '发送成绩变动通知',
    );
  }

  String _scoreChangeBody({
    required ScoreChange first,
    required List<ScoreEntry> added,
    required int removedCount,
    required int groupCount,
  }) {
    if (groupCount > 1) {
      final suffix = removedCount > 0 ? '（含 $removedCount 条记录移除）' : '';
      return '${first.title} 等 $groupCount 门课程的成绩有变动$suffix';
    }
    if (added.isEmpty) {
      return '${first.title}  $removedCount 条成绩记录已移除';
    }
    final firstScore = added.first.score.trim();
    final parts = <String>[
      first.title,
      if (firstScore.isNotEmpty)
        hasEvaluationMarker(firstScore) ? firstScore : '$firstScore 分',
    ];
    var body = _joinParts(parts);
    if (removedCount > 0) {
      body = '$body，另有 $removedCount 条记录移除';
    }
    return body;
  }

  String _roomOf(ExamEntry exam) => exam.examRoom.isEmpty ? '' : exam.examRoom;

  /// 考试时间附上星期，如「2027-01-04 15:50~17:50 周一」。
  ///
  /// 星期由 [ExamEntry.weekdayLabel] 按本地日期推算，解析不出时只保留时间。
  String _examTimeWithWeekday(ExamEntry exam) {
    final time = exam.examTime.trim();
    final weekday = exam.weekdayLabel;
    if (time.isEmpty) return weekday;
    if (weekday.isEmpty) return time;
    return '$time $weekday';
  }

  String _joinParts(List<String> parts) =>
      parts.where((part) => part.trim().isNotEmpty).join('  ');

  /// 时区是否已就绪。排程要用带时区的绝对时间，未初始化时算出来的时刻是错的。
  bool _timezoneReady = false;

  /// 初始化时区数据。失败时退回「设备当前偏移」的固定时区：
  /// 宁可少一次夏令时切换，也不要因为一个平台通道缺实现就整块提醒不可用。
  Future<bool> _ensureTimezone() async {
    if (_timezoneReady) return true;
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      _timezoneReady = true;
      return true;
    } catch (error) {
      try {
        final offset = DateTime.now().timeZoneOffset;
        tz.setLocalLocation(
          tz.Location('LocalOffset', [0], [0], [
            tz.TimeZone(offset, isDst: false, abbreviation: 'LOCAL'),
          ]),
        );
        _timezoneReady = true;
      } catch (_) {
        return false;
      }
      _diagnostics?.addAction(
        '读取设备时区  失败，改用固定偏移',
        detail: '$error',
        isError: true,
      );
      return true;
    }
  }

  /// 挂起一条定时通知。
  ///
  /// [exact] 为 false 时退回非精确闹钟：系统会在 Doze 窗口里合并唤醒，
  /// 最多可能延迟十几分钟，这是 Android 14 上未授予精确闹钟权限后的合法降级。
  Future<bool> scheduleNotification({
    required int id,
    required DateTime when,
    required String title,
    required String body,
    required String payload,
    required bool exact,
  }) async {
    if (!await _ensureReady()) return false;
    if (!await _ensureTimezone()) return false;
    try {
      final scheduled = tz.TZDateTime.from(when, tz.local);
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        payload: payload,
        scheduledDate: scheduled,
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            agendaChannel.id,
            agendaChannel.name,
            channelDescription: agendaChannel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
      );
      return true;
    } catch (error) {
      _diagnostics?.addAction('排程日程提醒  失败', detail: '$error', isError: true);
      return false;
    }
  }

  Future<void> cancelNotification(int id) async {
    if (!await _ensureReady()) return;
    try {
      await _plugin.cancel(id: id);
    } catch (error) {
      _diagnostics?.addAction('撤销通知  失败', detail: '$error', isError: true);
    }
  }

  /// 当前挂起的通知 id 集合。取不到时返回空集：调用方会当成「没有可撤销的」。
  Future<Set<int>> pendingNotificationIds() async {
    if (!await _ensureReady()) return const {};
    try {
      final pending = await _plugin.pendingNotificationRequests();
      return {for (final request in pending) request.id};
    } catch (error) {
      _diagnostics?.addAction('读取挂起通知  失败', detail: '$error', isError: true);
      return const {};
    }
  }

  /// Android 14+ 是否允许精确闹钟。其它平台恒为 true。
  Future<bool> exactAlarmsAllowed() async {
    if (!await _ensureReady()) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    try {
      return await android.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// 跳系统设置申请精确闹钟权限。非 Android 直接返回 true。
  Future<bool> requestExactAlarmsPermission() async {
    if (!await _ensureReady()) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    try {
      return await android.requestExactAlarmsPermission() ?? false;
    } catch (error) {
      _diagnostics?.addAction('申请精确闹钟  失败', detail: '$error', isError: true);
      return false;
    }
  }

  Future<bool> _show({
    required int id,
    required ({String id, String name, String description}) channel,
    required String title,
    required String body,
    required String step,
    String? payload,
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
        payload: payload,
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
      _diagnostics?.addAction('$step  失败', detail: '$error', isError: true);
      return false;
    }
  }

  /// 应用是不是被某条通知点击拉起的；是则返回那条通知的 payload。
  ///
  /// 与 [tapPayload] 的区别：这条问的是**系统**（通知的启动详情），
  /// 适用于"App 本来没在跑、用户点了通知把它拉起来"的场景——那时后台同步
  /// 所在的 isolate 早已结束，内存里的回调收不到任何东西。
  Future<String?> takeLaunchPayload() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      return details?.notificationResponse?.payload;
    } catch (_) {
      // 读不到就当用户是自己打开 App 的，不做任何跳转。
      return null;
    }
  }

  /// 原生层（考试提醒）转交点击目标的通道。
  ///
  /// 考试提醒由原生 AlarmManager 直接发通知，不经过 flutter_local_notifications，
  /// 因此拿不到 payload；MainActivity 用 intent extra 暂存目标，这里主动去取。
  /// 取值与 [examPayload] 相同，界面侧只需一套跳转逻辑。
  static const MethodChannel _routeChannel = MethodChannel(
    'njust_schedule/widget_route',
  );

  /// 取走原生暂存的点击目标（冷启动与运行中都可用）。
  Future<String?> takeNativeRoute() async {
    try {
      final raw = await _routeChannel.invokeMethod<Object?>('takeInitial');
      final route = raw?.toString().trim();
      return route == null || route.isEmpty ? null : route;
    } on MissingPluginException {
      // 非 Android：没有原生提醒。
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 监听"App 已在运行时点了原生通知"。
  void listenNativeRoutes(void Function(String route) onRoute) {
    try {
      _routeChannel.setMethodCallHandler((call) async {
        if (call.method != 'available') return;
        final route = await takeNativeRoute();
        if (route != null) onRoute(route);
      });
    } on MissingPluginException {
      // 同上：没有原生实现的平台直接忽略。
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
        // App 在前台时点通知：把 payload 交给界面跳转（见 [tapPayload]）。
        // App 是被通知拉起的情况走 [takeLaunchPayload]。
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) return;
          tapPayload.value = payload;
        },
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
      _diagnostics?.addAction('初始化通知  失败', detail: '$error', isError: true);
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
        final enabled = await android.areNotificationsEnabled();
        if (enabled ?? false) {
          return true;
        }
        // 后台 isolate 没有 Activity，调用 requestNotificationsPermission()
        // 会因拿不到 Context 抛 NPE。后台执行只检查系统开关；真正需要
        // 弹权限框时，由用户在前台使用 App 时申请。
        if (!_requestPermissionWhenNeeded) {
          _diagnostics?.addAction(
            '检查通知权限',
            detail: '系统未允许通知，后台不主动申请',
            isError: false,
          );
          return false;
        }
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
      _diagnostics?.addAction('申请通知权限  失败', detail: '$error', isError: true);
      return false;
    }
  }
}
