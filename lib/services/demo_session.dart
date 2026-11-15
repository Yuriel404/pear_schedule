import 'package:flutter/foundation.dart';

/// 本地演示会话。
///
/// 它只存在于当前进程内，绝不写入账号凭据、会话 Cookie 或真实教务缓存。
/// 所有学校相关服务都通过这个对象判断是否返回演示数据。
class DemoSession extends ChangeNotifier {
  DemoSession({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const username = 'demo';
  static const password = 'demo';
  static const studentId = 'demo';
  static const studentName = '演示同学';

  final DateTime Function() _now;

  bool _active = false;
  DateTime? _semesterStartDateOverride;

  bool get active => _active;

  DateTime get now => _now();

  String get semesterName {
    final date = now;
    final academicYearStart = date.month >= 8 ? date.year : date.year - 1;
    final term = date.month >= 8 ? 1 : 2;
    return '$academicYearStart-${academicYearStart + 1}-$term';
  }

  /// 让当前日期落在教学周中段，课表、周次和提醒都有内容可看。
  DateTime get semesterStartDate {
    final override = _semesterStartDateOverride;
    if (override != null) return override;
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    return monday.subtract(const Duration(days: 70));
  }

  void activate() {
    if (_active) return;
    _active = true;
    _semesterStartDateOverride = null;
    notifyListeners();
  }

  void deactivate() {
    if (!_active) return;
    _active = false;
    _semesterStartDateOverride = null;
    notifyListeners();
  }

  void setSemesterStartDate(DateTime value) {
    if (!_active) return;
    _semesterStartDateOverride = DateTime(value.year, value.month, value.day);
    notifyListeners();
  }

  void clearSemesterStartDate() {
    if (!_active || _semesterStartDateOverride == null) return;
    _semesterStartDateOverride = null;
    notifyListeners();
  }
}
