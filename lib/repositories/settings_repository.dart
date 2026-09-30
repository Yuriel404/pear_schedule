import 'repository.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../services/preferences_service.dart';
import '../services/image_picker_service.dart';

abstract class SettingsRepository extends Repository {
  DateTime? get semesterStartDate;
  double get scheduleBackgroundOpacity;
  Uint8List? get scheduleBackgroundBytes;
  bool get hasAcceptedUserAgreement;

  /// 主题模式：`light` 浅色 / `dark` 暗色 / `system` 跟随系统。
  ///
  /// 「跟随系统」由 MaterialApp 的 themeMode 原生支持，系统切换深浅色时
  /// 全局即时生效；当前生效的是哪一侧由界面层结合 Theme 亮度判断。
  String get themeMode;
  Future<void> setThemeMode(String value);

  /// 底部提示条（SnackBar）是否使用「浮动小黑条」样式（floating）。
  ///
  /// false 为贴底条状（fixed）：撑满宽度、贴在底部边缘。两种样式都在
  /// 主题里全局生效，切换入口在设置 → 主题。
  bool get floatingSnackBar;
  Future<void> setFloatingSnackBar(bool value);

  bool get hasScheduleBackground;
  bool get hasSemesterStartDate;

  /// 课表时间轴是否显示每个小节的开始时间。
  bool get showSectionStartTime;

  /// 课表时间轴是否显示每个小节的结束时间。
  bool get showSectionEndTime;

  /// 课表卡片底部是否显示节次行（如「1-2节」）。
  ///
  /// 关掉后卡片不再为这一行预留高度，多出来的空间全部让给课程名与教室，
  /// 适合「只关心上什么课、不关心第几节」的用法。
  bool get showCardSectionRange;

  /// 课表网格的竖向分隔线是否显示。
  bool get showGridVerticalLines;
  Future<void> setShowGridVerticalLines(bool value);

  /// 课表网格的横向分隔线是否显示。
  bool get showGridHorizontalLines;
  Future<void> setShowGridHorizontalLines(bool value);

  /// 时间重叠的课程是否自动错位显示，避免互相完全遮挡。
  bool get overlapOffsetEnabled;

  /// 课表「今天」列上是否显示当前时间指示线。
  bool get showNowIndicator;

  /// 「今天」列是否铺全列底色（紫色高亮）。
  bool get todayColumnTint;
  Future<void> setTodayColumnTint(bool value);

  /// 进度区域底色（从顶部到当前时间，线下裸色）：`none`=无 / `solid`=纯色 /
  /// `gradient`=渐变。与横线、全列底色相互独立，可自由组合。
  String get progressFillStyle;
  Future<void> setProgressFillStyle(String value);

  /// 今天列两侧的紫色描边：`on`=全高显示 / `off`=隐藏 /
  /// `follow`=跟随进度（只在顶部到当前时刻之间，向进度线方向渐显）。
  String get todayColumnEdge;
  Future<void> setTodayColumnEdge(String value);

  /// 有备注的课程是否在卡片右上角显示星标提示。
  bool get showNoteStar;

  /// 课表卡片上是否移除地点里冗余的「江阴」（详情页仍保留原文）。
  bool get hideJiangyinInSchedule;

  /// 详情页地点含 I/II/III/IV（或罗马数字）时，是否补注「（南京 第X教学楼）」。
  bool get showBuildingHintInDetail;

  /// 课表卡片上的全角括号「（）」是否显示成半角「()」。
  ///
  /// 教务的课程名与地点里大量使用全角括号，两个字宽换成半个字宽能给
  /// 狭窄的课表格子省出可观的行宽。只影响课表卡片显示：详情页、编辑器、
  /// 日历导出看到的仍是存档里的原文。
  bool get halfWidthBracketsInSchedule;
  Future<void> restore();
  Future<void> acceptUserAgreement();
  Future<void> pickScheduleBackground();
  Future<void> toggleTheme();
  Future<void> clearScheduleBackground();
  Future<void> setScheduleBackgroundOpacity(double value);
  Future<void> setSemesterStartDate(DateTime date);
  Future<void> clearSemesterStartDate();

  /// 「如何确定开学日期」规则提示是否已在 [term] 学期确认过。
  ///
  /// 持久化、按学期记录：时间长了人会忘记，因此每个新学期恢复提醒一次，
  /// 同一学期内确认过就不再弹。
  Future<bool> hasStartRuleAck(String term);

  /// 记下 [term] 学期已确认过规则提示。
  Future<void> ackStartRule(String term);
  Future<void> setShowSectionStartTime(bool value);
  Future<void> setShowSectionEndTime(bool value);
  Future<void> setShowCardSectionRange(bool value);
  Future<void> setOverlapOffsetEnabled(bool value);
  Future<void> setShowNowIndicator(bool value);
  Future<void> setShowNoteStar(bool value);
  Future<void> setHideJiangyinInSchedule(bool value);
  Future<void> setShowBuildingHintInDetail(bool value);
  Future<void> setHalfWidthBracketsInSchedule(bool value);

  /// 空闲教室查询：用户上次查询选择的校区与教学楼，用于下次回显。
  String? get lastFreeClassroomCampus;
  String? get lastFreeClassroomBuilding;
  Future<void> saveLastFreeClassroomSelection({
    required String campus,
    required String building,
  });
}

class LocalSettingsRepository extends SettingsRepository {
  @override
  DateTime? get semesterStartDate => _semesterStartDate;

  @override
  double get scheduleBackgroundOpacity => _scheduleBackgroundOpacity;

  @override
  Uint8List? get scheduleBackgroundBytes => _scheduleBackgroundBytes;

  @override
  bool get hasAcceptedUserAgreement => _hasAcceptedUserAgreement;

  @override
  String get themeMode => _themeMode;

  @override
  bool get floatingSnackBar => _floatingSnackBar;

  @override
  bool get showSectionStartTime => _showSectionStartTime;

  @override
  bool get showSectionEndTime => _showSectionEndTime;

  @override
  bool get showCardSectionRange => _showCardSectionRange;

  @override
  bool get showGridVerticalLines => _showGridVerticalLines;

  @override
  bool get showGridHorizontalLines => _showGridHorizontalLines;

  @override
  bool get overlapOffsetEnabled => _overlapOffsetEnabled;

  @override
  bool get showNowIndicator => _showNowIndicator;

  @override
  bool get todayColumnTint => _todayColumnTint;

  @override
  String get progressFillStyle => _progressFillStyle;

  @override
  String get todayColumnEdge => _todayColumnEdge;

  @override
  bool get showNoteStar => _showNoteStar;

  @override
  bool get hideJiangyinInSchedule => _hideJiangyinInSchedule;

  @override
  bool get showBuildingHintInDetail => _showBuildingHintInDetail;

  @override
  bool get halfWidthBracketsInSchedule => _halfWidthBracketsInSchedule;

  LocalSettingsRepository(this._storage, this._images);
  final PreferencesService _storage;
  final ImagePickerService _images;
  String _themeMode = 'system';
  bool _floatingSnackBar = true;
  bool _hasAcceptedUserAgreement = false;
  Uint8List? _scheduleBackgroundBytes;
  double _scheduleBackgroundOpacity = 0.32;
  DateTime? _semesterStartDate;
  bool _showSectionStartTime = true;
  bool _showSectionEndTime = true;
  bool _showCardSectionRange = true;
  bool _showGridVerticalLines = true;
  bool _showGridHorizontalLines = true;
  bool _overlapOffsetEnabled = true;
  bool _showNowIndicator = true;
  bool _todayColumnTint = true;
  String _progressFillStyle = 'none';
  String _todayColumnEdge = 'on';

  /// 合法的进度底色值。
  static const _progressFillStyleValues = {'none', 'solid', 'gradient'};

  /// 合法的列描边模式值。
  static const _todayColumnEdgeValues = {'on', 'off', 'follow'};
  bool _showNoteStar = true;
  bool _hideJiangyinInSchedule = false;
  bool _showBuildingHintInDetail = true;
  bool _halfWidthBracketsInSchedule = false;
  @override
  bool get hasScheduleBackground => _scheduleBackgroundBytes != null;
  @override
  bool get hasSemesterStartDate => _semesterStartDate != null;
  @override
  Future<void> restore() async {
    final prefs = await _storage.open();
    // 主题模式：新键为三态字符串，默认「跟随系统」。老存档只有
    // is_dark_theme 布尔（getBool 返回 null = 从未设置过主题），有值时
    // 一次性映射进来（true → 暗色，false → 浅色），尊重老用户的选择。
    final legacyDark = prefs.getBool(_themeModeKey);
    _themeMode = prefs.getString(_themeModeValueKey) ??
        (legacyDark == null ? 'system' : legacyDark ? 'dark' : 'light');
    _floatingSnackBar = prefs.getBool(_floatingSnackBarKey) ?? true;
    _hasAcceptedUserAgreement =
        prefs.getBool(_userAgreementAcceptedKey) ?? false;
    _lastFreeClassroomCampus = prefs.getString(_freeClassroomCampusKey);
    _lastFreeClassroomBuilding = prefs.getString(_freeClassroomBuildingKey);
    // 课表显示偏好与主题一样，未同意协议时也照常恢复。
    _showSectionStartTime = prefs.getBool(_showSectionStartTimeKey) ?? true;
    _showSectionEndTime = prefs.getBool(_showSectionEndTimeKey) ?? true;
    _showCardSectionRange =
        prefs.getBool(_showCardSectionRangeKey) ?? true;
    _showGridVerticalLines =
        prefs.getBool(_showGridVerticalLinesKey) ?? true;
    _showGridHorizontalLines =
        prefs.getBool(_showGridHorizontalLinesKey) ?? true;
    _overlapOffsetEnabled = prefs.getBool(_overlapOffsetEnabledKey) ?? true;
    _showNowIndicator = prefs.getBool(_showNowIndicatorKey) ?? true;
    // 迁移：旧「四选一方案」拆分为「全列底色开关 + 进度底色」两个正交选项。
    final legacyStyle = prefs.getString(_todayColumnStyleKey);
    _todayColumnTint =
        prefs.getBool(_todayColumnTintKey) ??
        (legacyStyle == null || legacyStyle == 'tint');
    final legacyFill = prefs.getBool(_nowIndicatorFillKey);
    _progressFillStyle =
        prefs.getString(_progressFillStyleKey) ??
        switch (legacyStyle) {
          'solid' => 'solid',
          'gradient' => 'gradient',
          _ => legacyFill == true ? 'gradient' : 'none',
        };
    _todayColumnEdge = prefs.getString(_todayColumnEdgeKey) ?? 'on';
    _showNoteStar = prefs.getBool(_showNoteStarKey) ?? true;
    _hideJiangyinInSchedule =
        prefs.getBool(_hideJiangyinInScheduleKey) ?? false;
    _showBuildingHintInDetail =
        prefs.getBool(_showBuildingHintInDetailKey) ?? true;
    _halfWidthBracketsInSchedule =
        prefs.getBool(_halfWidthBracketsInScheduleKey) ?? false;
    // Respect agreement before restoring personal settings.
    if (_hasAcceptedUserAgreement) {
      final raw = prefs.getString(_scheduleBackgroundKey);
      try {
        _scheduleBackgroundBytes = raw == null ? null : base64Decode(raw);
      } catch (_) {
        _scheduleBackgroundBytes = null;
      }
      _scheduleBackgroundOpacity =
          (prefs.getDouble(_scheduleBackgroundOpacityKey) ?? 0.32).clamp(
            0.0,
            1.0,
          );
      _semesterStartDate = _decodeDate(prefs.getString(_semesterStartDateKey));
    }
    notifyListeners();
  }

  @override
  String? get lastFreeClassroomCampus => _lastFreeClassroomCampus;

  @override
  String? get lastFreeClassroomBuilding => _lastFreeClassroomBuilding;

  @override
  Future<void> saveLastFreeClassroomSelection({
    required String campus,
    required String building,
  }) async {
    _lastFreeClassroomCampus = campus;
    _lastFreeClassroomBuilding = building;
    final prefs = await _storage.open();
    await prefs.setString(_freeClassroomCampusKey, campus);
    await prefs.setString(_freeClassroomBuildingKey, building);
  }

  @override
  Future<void> acceptUserAgreement() async {
    final prefs = await _storage.open();
    await prefs.setBool(_userAgreementAcceptedKey, true);
    await restore();
  }

  @override
  Future<void> pickScheduleBackground() async {
    final bytes = await _images.pickBackground();
    if (bytes == null) return;
    final prefs = await _storage.open();
    await prefs.setString(_scheduleBackgroundKey, base64Encode(bytes));
    _scheduleBackgroundBytes = bytes;
    notifyListeners();
  }

  static const _themeModeKey = 'is_dark_theme';
  static const _themeModeValueKey = 'theme_mode';
  static const _floatingSnackBarKey = 'snackbar_floating';

  /// 合法的主题模式值。
  static const _themeModeValues = {'light', 'dark', 'system'};
  static const _userAgreementAcceptedKey = 'user_agreement_accepted';
  static const _scheduleBackgroundKey = 'schedule_background_base64';
  static const _scheduleBackgroundOpacityKey = 'schedule_background_opacity';
  static const _semesterStartDateKey = 'semester_start_date';
  static const _freeClassroomCampusKey = 'free_classrooms_campus';
  static const _freeClassroomBuildingKey = 'free_classrooms_building';
  static const _showSectionStartTimeKey = 'show_section_start_time';
  static const _showSectionEndTimeKey = 'show_section_end_time';
  static const _showCardSectionRangeKey = 'show_card_section_range';
  static const _showGridVerticalLinesKey = 'show_grid_vertical_lines';
  static const _showGridHorizontalLinesKey = 'show_grid_horizontal_lines';
  static const _overlapOffsetEnabledKey = 'overlap_offset_enabled';
  static const _showNowIndicatorKey = 'show_now_indicator';
  static const _nowIndicatorFillKey = 'now_indicator_fill';
  static const _todayColumnStyleKey = 'today_column_style';
  static const _todayColumnTintKey = 'today_column_tint';
  static const _progressFillStyleKey = 'progress_fill_style';
  static const _todayColumnEdgeKey = 'today_column_edge';
  static const _showNoteStarKey = 'show_note_star';
  static const _hideJiangyinInScheduleKey = 'hide_jiangyin_in_schedule';
  static const _showBuildingHintInDetailKey = 'show_building_hint_in_detail';
  static const _halfWidthBracketsInScheduleKey =
      'half_width_brackets_in_schedule';

  String? _lastFreeClassroomCampus;
  String? _lastFreeClassroomBuilding;
  @override
  Future<void> toggleTheme() async {
    // 登录页快捷按钮：在浅色 / 暗色间来回；「跟随系统」时视为当前浅色，
    // 点一下进入暗色。
    await setThemeMode(_themeMode == 'dark' ? 'light' : 'dark');
  }

  @override
  Future<void> setThemeMode(String value) async {
    if (!_themeModeValues.contains(value)) return;
    if (_themeMode == value) return;
    _themeMode = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_themeModeValueKey, value);
  }

  @override
  Future<void> setFloatingSnackBar(bool value) async {
    if (_floatingSnackBar == value) return;
    _floatingSnackBar = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_floatingSnackBarKey, value);
  }

  @override
  Future<void> clearScheduleBackground() async {
    _scheduleBackgroundBytes = null;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.remove(_scheduleBackgroundKey);
  }

  @override
  Future<void> setScheduleBackgroundOpacity(double value) async {
    _scheduleBackgroundOpacity = value.clamp(0.0, 1.0).toDouble();
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setDouble(
      _scheduleBackgroundOpacityKey,
      _scheduleBackgroundOpacity,
    );
  }

  @override
  Future<void> setSemesterStartDate(DateTime date) async {
    _semesterStartDate = DateTime(date.year, date.month, date.day);
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(
      _semesterStartDateKey,
      _encodeDate(_semesterStartDate!),
    );
  }

  @override
  Future<void> clearSemesterStartDate() async {
    _semesterStartDate = null;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.remove(_semesterStartDateKey);
  }

  static const _startRuleAckKey = 'semester_start_rule_ack';

  @override
  Future<bool> hasStartRuleAck(String term) async {
    if (term.isEmpty) return false;
    final prefs = await _storage.open();
    final raw = prefs.getString(_startRuleAckKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded[term] == true;
    } catch (_) {
      // 存档损坏等价于没确认过：最坏结果只是多弹一次规则提示。
      return false;
    }
  }

  @override
  Future<void> ackStartRule(String term) async {
    if (term.isEmpty) return;
    final prefs = await _storage.open();
    final acks = <String, Object?>{};
    final raw = prefs.getString(_startRuleAckKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            acks[entry.key.toString()] = entry.value;
          }
        }
      } catch (_) {
        // 与读取同一条原则：坏了就从零开始记。
      }
    }
    acks[term] = true;
    await prefs.setString(_startRuleAckKey, jsonEncode(acks));
  }

  @override
  Future<void> setShowSectionStartTime(bool value) async {
    if (_showSectionStartTime == value) return;
    _showSectionStartTime = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSectionStartTimeKey, value);
  }

  @override
  Future<void> setShowSectionEndTime(bool value) async {
    if (_showSectionEndTime == value) return;
    _showSectionEndTime = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showSectionEndTimeKey, value);
  }

  @override
  Future<void> setShowCardSectionRange(bool value) async {
    if (_showCardSectionRange == value) return;
    _showCardSectionRange = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showCardSectionRangeKey, value);
  }

  @override
  Future<void> setShowGridVerticalLines(bool value) async {
    if (_showGridVerticalLines == value) return;
    _showGridVerticalLines = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showGridVerticalLinesKey, value);
  }

  @override
  Future<void> setShowGridHorizontalLines(bool value) async {
    if (_showGridHorizontalLines == value) return;
    _showGridHorizontalLines = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showGridHorizontalLinesKey, value);
  }

  @override
  Future<void> setOverlapOffsetEnabled(bool value) async {
    if (_overlapOffsetEnabled == value) return;
    _overlapOffsetEnabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_overlapOffsetEnabledKey, value);
  }

  @override
  Future<void> setShowNowIndicator(bool value) async {
    if (_showNowIndicator == value) return;
    _showNowIndicator = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showNowIndicatorKey, value);
  }

  @override
  Future<void> setTodayColumnTint(bool value) async {
    if (_todayColumnTint == value) return;
    _todayColumnTint = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_todayColumnTintKey, value);
  }

  @override
  Future<void> setProgressFillStyle(String value) async {
    if (!_progressFillStyleValues.contains(value)) return;
    if (_progressFillStyle == value) return;
    _progressFillStyle = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_progressFillStyleKey, value);
  }

  @override
  Future<void> setTodayColumnEdge(String value) async {
    if (!_todayColumnEdgeValues.contains(value)) return;
    if (_todayColumnEdge == value) return;
    _todayColumnEdge = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setString(_todayColumnEdgeKey, value);
  }

  @override
  Future<void> setShowNoteStar(bool value) async {
    if (_showNoteStar == value) return;
    _showNoteStar = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showNoteStarKey, value);
  }

  @override
  Future<void> setHideJiangyinInSchedule(bool value) async {
    if (_hideJiangyinInSchedule == value) return;
    _hideJiangyinInSchedule = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_hideJiangyinInScheduleKey, value);
  }

  @override
  Future<void> setShowBuildingHintInDetail(bool value) async {
    if (_showBuildingHintInDetail == value) return;
    _showBuildingHintInDetail = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_showBuildingHintInDetailKey, value);
  }

  @override
  Future<void> setHalfWidthBracketsInSchedule(bool value) async {
    if (_halfWidthBracketsInSchedule == value) return;
    _halfWidthBracketsInSchedule = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_halfWidthBracketsInScheduleKey, value);
  }

  DateTime? _decodeDate(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
    if (match == null) {
      return null;
    }
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) {
      return null;
    }
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  String _encodeDate(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }
}
