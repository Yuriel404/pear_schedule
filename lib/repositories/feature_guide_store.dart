import '../services/preferences_service.dart';

/// 每个功能首次引导的“已展示”状态。
///
/// 用字符串集合存进偏好设置：`feature_guide_seen_<feature>` 为 true 表示该功能
/// 的引导只展示一次；设置页可按功能重置为未展示。
class FeatureGuideStore {
  FeatureGuideStore(this._storage);

  final PreferencesService _storage;

  static const String _prefix = 'feature_guide_seen_';

  static const String appsLongPress = 'apps_long_press_edit';
  static const String scheduleAgendaButton = 'schedule_agenda_button_drag';
  static const String agendaDayRange = 'agenda_day_range_select';
  static const String scheduleNavDoubleTap = 'schedule_nav_double_tap_today';

  static const List<MapEntry<String, String>> features = [
    MapEntry(appsLongPress, '应用中心：长按卡片进入编辑'),
    MapEntry(scheduleAgendaButton, '课表：长按拖动待办按钮'),
    MapEntry(scheduleNavDoubleTap, '课表：双击底部「课表」回到本周'),
    MapEntry(agendaDayRange, '日程：长按拖动选择时间段'),
  ];

  String _key(String feature) => '$_prefix$feature';

  Future<bool> hasSeen(String feature) async {
    final prefs = await _storage.open();
    return prefs.getBool(_key(feature)) ?? false;
  }

  Future<void> markSeen(String feature) async {
    final prefs = await _storage.open();
    await prefs.setBool(_key(feature), true);
  }

  Future<void> reset(String feature) async {
    final prefs = await _storage.open();
    await prefs.remove(_key(feature));
  }

  Future<void> resetAll() async {
    final prefs = await _storage.open();
    for (final feature in features) {
      await prefs.remove(_key(feature.key));
    }
  }
}
