import '../repositories/exams_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/schedule_repository.dart';
import '../models/exam_entry.dart';
import '../models/score_entry.dart';
import '../models/course_block_data.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';
import '../repositories/settings_repository.dart';
import '../models/app_center_layout.dart';
import '../models/dorm_energy_memo.dart';

class AppsViewModel extends ViewModel {
  final ExamsRepository _exams;
  final ScoresRepository _scores;
  final ScheduleRepository _schedule;
  AppsViewModel(
    this._account,
    this._schedule,
    this._scores,
    this._exams,
    this._settings,
  ) : super([_account, _schedule, _scores, _exams, _settings]);
  final AccountRepository _account;
  final SettingsRepository _settings;
  List<CourseBlockData> get customCourses => _schedule.customCourses;
  List<ExamEntry> get exams => _exams.exams;
  bool get hasExamsCache => _exams.hasExamsCache;
  bool get hasScheduleBackground => _settings.hasScheduleBackground;

  /// 江阴电费绑定的宿舍号；null 表示尚未绑定。
  ///
  /// 应用中心只拿它拼副标题，不发请求：这里显示的是「上次绑定过什么」，
  /// 余额仍以进入页面后的接口结果为准。
  String? get jiangyinDormRoom => _settings.jiangyinDormRoom;

  /// 已添加到个人页的宿舍电费摘要列表；空表示未添加。
  List<DormEnergyMemo> get dormEnergyMemos => _settings.dormEnergyMemos;

  /// 南京校区是否有可直达的宿舍：记过成功查询，或列表里已有南京宿舍。
  bool get hasNanjingDormEnergy =>
      _settings.nanjingDormKnown ||
      _settings.dormEnergyMemos.any(
        (memo) => memo.campus == DormEnergyCampus.nanjing,
      );

  /// 点击「宿舍电费」默认打开的校区；两个校区都有或都没有时为 null。
  DormEnergyCampus? get defaultDormEnergyCampus =>
      resolveDefaultDormEnergyCampus(
        nanjingKnown: hasNanjingDormEnergy,
        jiangyinBound: _settings.jiangyinDormRoom != null,
      );

  String get dormEnergyCardDescription {
    final picks = _settings.dormEnergyPersonalPicksSet
        ? DormEnergyMemo.selectedForPersonal(
            _settings.dormEnergyMemos,
            _settings.dormEnergyPersonalPicks,
            maxPicks: SettingsRepository.maxDormEnergyPersonalPicks,
          )
        : DormEnergyMemo.effectiveForPersonal(
            _settings.dormEnergyMemos,
            _settings.dormEnergyPersonalPicks,
            maxPicks: SettingsRepository.maxDormEnergyPersonalPicks,
          );
    if (picks.isEmpty) return '查询和充值宿舍电费';
    return picks.map((memo) => memo.roomLabel).join('、');
  }

  bool get hasScoresCache => _scores.hasScoresCache;
  bool get hasSemesterStartDate => _settings.hasSemesterStartDate;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get isLoggedIn => _account.isLoggedIn;
  List<ScoreEntry> get scores => _scores.scores;

  /// 应用中心的呈现方式（卡片 / 图标 / 列表）。
  AppCenterLayout get appCenterLayout => _settings.appCenterLayout;
  Future<void> setAppCenterLayout(AppCenterLayout value) =>
      _settings.setAppCenterLayout(value);

  /// 「常用」入口的 id 列表，按加入顺序。
  List<String> get appCenterFavorites => _settings.appCenterFavorites;

  bool isAppCenterFavorite(String id) =>
      _settings.appCenterFavorites.contains(id);

  /// 切换收藏。
  ///
  /// 返回 false 表示已到上限、这次没能加进去，调用方据此给提示；
  /// 取消收藏永远不会失败，所以返回 true。
  Future<bool> toggleAppCenterFavorite(String id) async {
    final next = List<String>.of(_settings.appCenterFavorites);
    if (next.remove(id)) {
      await _settings.setAppCenterFavorites(next);
      return true;
    }
    if (next.length >= SettingsRepository.maxAppCenterFavorites) return false;
    next.add(id);
    await _settings.setAppCenterFavorites(next);
    return true;
  }

  /// 桌面左侧栏固定的应用 id 列表，按加入顺序。
  List<String> get desktopSidebarAppIds => _settings.desktopSidebarAppIds;

  bool isDesktopSidebarApp(String id) =>
      _settings.desktopSidebarAppIds.contains(id);

  /// 切换侧栏固定应用。返回 false 表示已到上限；取消固定永远成功。
  Future<bool> toggleDesktopSidebarApp(String id) async {
    final next = List<String>.of(_settings.desktopSidebarAppIds);
    if (next.remove(id)) {
      await _settings.setDesktopSidebarAppIds(next);
      return true;
    }
    if (next.length >= SettingsRepository.maxDesktopSidebarApps) return false;
    next.add(id);
    await _settings.setDesktopSidebarAppIds(next);
    return true;
  }
}
