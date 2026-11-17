/// 「时钟 ↔ 分钟数」的纯函数工具。
///
/// 课表把节次存成下标，但考试这类时段不落在整节上，只能存真实钟点。
/// 这两层之间的换算要在解析层、服务层、界面层共用，所以单独放一层，
/// 不依赖 Flutter，也不掺任何布局信息。
library;

/// 把 `08:50` 解析成「距零点分钟数」，解析不出返回 null。
int? parseClockMinutes(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) {
    return null;
  }
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null || hour > 23 || minute > 59) {
    return null;
  }
  return hour * 60 + minute;
}

/// `810 → 13:30`。
String formatClockMinute(int minute) {
  final normalized = ((minute % (24 * 60)) + 24 * 60) % (24 * 60);
  final hour = normalized ~/ 60;
  final rest = normalized % 60;
  return '${hour.toString().padLeft(2, '0')}:'
      '${rest.toString().padLeft(2, '0')}';
}

/// `810, 930 → 13:30-15:30`。
String formatClockRange(int startMinute, int endMinute) =>
    '${formatClockMinute(startMinute)}-${formatClockMinute(endMinute)}';
