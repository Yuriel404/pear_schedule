import 'package:flutter/foundation.dart';

import 'diagnostic_log.dart';

/// 服务器时间校准：用 HTTP 响应头的 `Date` 修正设备时钟的偏差。
///
/// 公告的投放时间窗（`RemoteNotice.startAt` / `endAt`）由客户端判断，因此判断用的
/// "现在"不能只信设备时钟——用户关掉自动对时、时区改错、或干脆手动调过时间时，
/// 公告会提前出现或提前消失。这里把 CDN 响应的 `Date` 当作权威时间（客户端本来
/// 就要 GET `notice.json`，所以**不需要任何额外请求**），算出设备时钟与它的固定
/// 偏差，供调用方取 [now]。
///
/// 三条边界，都是刻意这么定的：
/// - **没校准过就等价于设备时间**（[offset] 为 0）：响应头缺失、格式不认识时，
///   行为与没有这个类完全一致——校准能力本身出问题，不该让公告跟着错乱；
/// - **一次坏响应不丢已有校准**：[observe] 解析失败时保持上一次的偏差，与
///   `NoticeViewModel.refreshAvailableUpdate` 里"拉取失败保持原值"同一原则；
/// - **不持久化**：偏差只活在内存里。用户改完系统时间后，留着上次算出的偏差
///   反而更错，而下一个响应立刻就能把偏差校正回来。
class ServerClock extends ChangeNotifier {
  ServerClock({DiagnosticLog? diagnostics, DateTime Function()? localNow})
    : _diagnostics = diagnostics,
      _localNow = localNow ?? DateTime.now;

  /// 偏差超过这个值就算"设备时间异常"。
  ///
  /// NTP 同步过的设备误差在毫秒级，网络往返与 `Date` 的秒级精度最多带来几秒
  /// 误差，5 分钟足够排除误报；再往下调只会在网络抖动时误报。
  static const abnormalThreshold = Duration(minutes: 5);

  final DiagnosticLog? _diagnostics;

  /// 设备时间来源；默认 [DateTime.now]，测试可注入假时钟。
  final DateTime Function() _localNow;

  /// 服务器时间 − 设备时间；null 表示还没校准过。
  Duration? _offset;

  /// 最近一次校准时的设备时间。
  DateTime? _syncedAt;

  /// 上一次对外播报过的"是否异常"，用于只在**状态翻转**时通知与记日志。
  bool _wasAbnormal = false;

  /// 是否成功校准过至少一次。
  bool get hasSynced => _offset != null;

  /// 当前偏差；从未校准过时为 [Duration.zero]（调用方无需再判 null）。
  Duration get offset => _offset ?? Duration.zero;

  /// 最近一次校准的设备时间；从未校准过时为 null（提示文案可以用来交代时机）。
  DateTime? get syncedAt => _syncedAt;

  /// 是否检测到设备时间异常（偏差超过 [abnormalThreshold]）。
  bool get isAbnormal => isAbnormalOffset(offset);

  /// 校准后的"现在"。
  ///
  /// 只在需要"哪一刻"的地方使用（当前是公告投放时间窗）；缓存 TTL、周次推算等
  /// 仍走设备时间——那些偏差几分钟无感，纳入校准只会扩大改动面。
  DateTime now() => _localNow().add(offset);

  /// 用一次 HTTP 响应的 `Date` / `Age` 头校准；返回是否采纳了本次结果。
  ///
  /// [date] 是响应头原文；[age] 是它已在共享缓存里存活的秒数。**必须补上 Age**：
  /// CDN 命中缓存时 `Date` 是那份响应的生成时刻（本项目 CDN 响应 `max-age=3600`，
  /// 最坏能差一小时），照搬会把正常的设备时间误判成异常，公告也会错点。
  bool observe({required String? date, String? age}) {
    final server = parseHttpDate(date);
    if (server == null) return false;
    final cachedFor = _readAge(age);
    // 服务器"现在" ≈ 响应生成时刻 + 它在缓存里躺了多久；没命中缓存时 Age 缺失。
    final origin = cachedFor == Duration.zero
        ? server
        : server.add(cachedFor);
    final local = _localNow();
    _offset = origin.difference(local);
    _syncedAt = local;
    _publishIfChanged();
    return true;
  }

  /// 偏差是否算"异常"。[threshold] 是双向阈值（快、慢各算一次）。
  static bool isAbnormalOffset(
    Duration offset, {
    Duration threshold = abnormalThreshold,
  }) => offset > threshold || offset < -threshold;

  /// 偏差的中文描述，例如「设备时间比服务器慢 12 分钟」。
  ///
  /// 提示条与诊断日志共用同一句话，避免两处措辞分叉（差值精确到分钟即可：
  /// 用户要的是"该去对时了"，不是毫秒数）。
  ///
  /// 方向按 [offset]（服务器时间 − 设备时间）的符号判断：正值说明服务器在前，
  /// 也就是**设备走慢了**。
  static String describeOffset(Duration offset) {
    final totalSeconds = offset.inSeconds.abs();
    if (totalSeconds < 60) return '设备时间与服务器相差不足 1 分钟';
    final totalMinutes = (totalSeconds / 60).round();
    final direction = offset.isNegative ? '快' : '慢';
    final days = totalMinutes ~/ (24 * 60);
    final hours = totalMinutes % (24 * 60) ~/ 60;
    final minutes = totalMinutes % 60;
    final parts = [
      if (days > 0) '$days 天',
      if (hours > 0) '$hours 小时',
      if (minutes > 0) '$minutes 分钟',
    ];
    return '设备时间比服务器$direction ${parts.join(' ')}';
  }

  /// 解析 HTTP `Date` 头（RFC 9110 的 IMF-fixdate：`Sun, 06 Nov 1994 08:49:37 GMT`）。
  ///
  /// 也接受历史格式 `Sunday, 06-Nov-94 08:49:37 GMT`（个别老中间层还在发）。解析
  /// 不出返回 null，调用方据此**保持上一次的偏差**而不是退回设备时间。
  ///
  /// 不用 `dart:io` 的 `HttpDate`：Web 端拿不到它，而这个类要三端通用。
  static DateTime? parseHttpDate(String? raw) {
    final text = raw?.trim();
    if (text == null || text.isEmpty) return null;
    final match = _httpDatePattern.firstMatch(text);
    if (match == null) return null;
    final month = _months[match.group(2)!.toLowerCase()];
    if (month == null) return null;
    final yearText = match.group(3)!;
    final rawYear = int.tryParse(yearText);
    if (rawYear == null) return null;
    // 两位年份是 RFC 850 的写法：按 RFC 9110 的建议用"离现在更近"的世纪解释。
    final year = yearText.length == 2
        ? (rawYear < 70 ? 2000 + rawYear : 1900 + rawYear)
        : rawYear;
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);
    // 只挡明显越界的时刻；日期部分交给 DateTime.utc 自行归一化。
    if (hour > 23 || minute > 59 || second > 60) return null;
    return DateTime.utc(
      year,
      month,
      int.parse(match.group(1)!),
      hour,
      minute,
      second,
    );
  }

  /// `Age` 头：非负整数秒。缺失或写坏按 0 算——宁可少补一点，也不要把偏差
  /// 算得更大而误报。
  static Duration _readAge(String? raw) {
    final seconds = int.tryParse(raw?.trim() ?? '');
    if (seconds == null || seconds <= 0) return Duration.zero;
    return Duration(seconds: seconds);
  }

  /// 偏差的异常状态发生翻转时才通知界面 / 记日志。
  ///
  /// 每次响应都会调 [observe]，若每次 [notifyListeners] 会让设置页在浏览时
  /// 反复重建；日志同理（诊断日志默认关闭，但开着时不该被刷屏）。
  void _publishIfChanged() {
    final abnormal = isAbnormal;
    if (abnormal == _wasAbnormal) return;
    _wasAbnormal = abnormal;
    _diagnostics?.add(
      step: abnormal ? '设备时间异常' : '设备时间已恢复',
      detail: abnormal
          ? '${describeOffset(offset)}，公告的定时显示可能不准'
          : '${describeOffset(offset)}，回到阈值内',
      isError: abnormal,
    );
    notifyListeners();
  }

  /// `Sun, 06 Nov 1994 08:49:37 GMT` 与 `Sunday, 06-Nov-94 08:49:37 GMT` 两种写法。
  ///
  /// 大小写不敏感：规范要求全大写，但个别服务器/中间层会发 `gmt`。
  static final RegExp _httpDatePattern = RegExp(
    r'^[A-Za-z]{3,9},\s+(\d{1,2})[\s-]([A-Za-z]{3})[\s-](\d{2,4})'
    r'\s+(\d{2}):(\d{2}):(\d{2})\s+(?:GMT|UTC)$',
    caseSensitive: false,
  );

  static const Map<String, int> _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
}
