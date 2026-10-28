import '../models/classroom_course_entry.dart';
import '../services/njust_jwc_service.dart';
import '../services/preferences_service.dart';

/// 教室课表的数据入口：整楼教学楼列表 + 整楼整周课表。
///
/// 教务只支持按教学楼查询，一次请求就是整楼一周的全量数据，因此这里按
/// `学期|校区|楼栋|周次` 做**内存在场缓存**：切日期、切节次、搜教室、看单间
/// 教室的整周课表都不再打教务；只有换楼、换周才重新请求。
///
/// 「上次选择的校区/教学楼」也放在这里——它只是这个页面的浏览位置，不属于
/// 全局设置，没必要污染 `SettingsRepository` 的接口。
class ClassroomScheduleRepository {
  ClassroomScheduleRepository(this._service, this._preferences);

  final NjustJwcService _service;
  final PreferencesService _preferences;

  static const _campusKey = 'classroom_schedule_campus';
  static const _buildingIdKey = 'classroom_schedule_building_id';
  static const _buildingNameKey = 'classroom_schedule_building_name';

  final Map<String, List<ClassroomBuilding>> _buildingCache = {};
  final Map<String, List<ClassroomCourseEntry>> _scheduleCache = {};

  Future<List<ClassroomBuilding>> fetchBuildings({
    required String campusCode,
    bool force = false,
  }) async {
    if (!force) {
      final cached = _buildingCache[campusCode];
      if (cached != null) return cached;
    }
    final buildings = await _service.fetchClassroomBuildings(
      campusCode: campusCode,
    );
    _buildingCache[campusCode] = buildings;
    return buildings;
  }

  Future<List<ClassroomCourseEntry>> fetchSchedule({
    required String semesterName,
    required String campusCode,
    required String buildingId,
    required int week,
    int? sectionStart,
    int? sectionEnd,
    bool force = false,
  }) async {
    final key = _scheduleKey(
      semesterName,
      campusCode,
      buildingId,
      week,
      sectionStart,
      sectionEnd,
    );
    if (!force) {
      final cached = _scheduleCache[key];
      if (cached != null) return cached;
    }
    final entries = await _service.fetchClassroomSchedule(
      semesterName: semesterName,
      campusCode: campusCode,
      buildingId: buildingId,
      week: week,
      sectionStart: sectionStart,
      sectionEnd: sectionEnd,
    );
    _scheduleCache[key] = entries;
    return entries;
  }

  Future<ClassroomScheduleSelection?> readLastSelection() async {
    final preferences = await _preferences.open();
    final campus = preferences.getString(_campusKey);
    final buildingId = preferences.getString(_buildingIdKey);
    final buildingName = preferences.getString(_buildingNameKey);
    if (campus == null || buildingId == null || buildingName == null) {
      return null;
    }
    return ClassroomScheduleSelection(
      campus: campus,
      buildingId: buildingId,
      buildingName: buildingName,
    );
  }

  Future<void> saveLastSelection(ClassroomScheduleSelection selection) async {
    final preferences = await _preferences.open();
    await preferences.setString(_campusKey, selection.campus);
    await preferences.setString(_buildingIdKey, selection.buildingId);
    await preferences.setString(_buildingNameKey, selection.buildingName);
  }

  /// 只清内存缓存（换学期、退出登录时用）。
  void clearCache() {
    _buildingCache.clear();
    _scheduleCache.clear();
  }

  /// 缓存键带上节次：节次是请求条件，不同范围拿到的是不同数据集，
  /// 不能共用一个键。
  static String _scheduleKey(
    String semesterName,
    String campusCode,
    String buildingId,
    int week,
    int? sectionStart,
    int? sectionEnd,
  ) {
    return '$semesterName|$campusCode|$buildingId|$week'
        '|${sectionStart ?? ''}-${sectionEnd ?? ''}';
  }
}

/// 上次浏览的校区与教学楼。
class ClassroomScheduleSelection {
  const ClassroomScheduleSelection({
    required this.campus,
    required this.buildingId,
    required this.buildingName,
  });

  final String campus;
  final String buildingId;
  final String buildingName;
}
