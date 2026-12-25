import 'dart:async';

import '../models/course_category_catalog.dart';
import '../models/course_category_version.dart';
import '../models/course_selection_summary.dart';
import '../models/score_entry.dart';
import '../repositories/account_repository.dart';
import '../repositories/scores_repository.dart';
import '../services/account_scoped_storage.dart';
import '../services/course_category_service.dart';
import '../services/preferences_service.dart';
import 'session_actions.dart';
import 'view_model.dart';

/// 「选课情况汇总」的页面状态。
///
/// 成绩本身完全复用 [ScoresRepository]（同一份缓存、同一套登录态与请求
/// 通路）；这里只额外管理选修分类表的加载状态，不重复实现教务请求。
class CourseSelectionViewModel extends ViewModel {
  CourseSelectionViewModel(
    this._account,
    this._scores,
    this._session,
    this._categories,
    this._preferences,
  ) : super([_account, _scores, _session]) {
    _identity = _account.lastLoginStudentId?.trim() ?? '';
    _manualVersion = _readManualVersion();
  }

  /// 手动分类口径版本的账号分档存储键前缀（值存版本号，自动模式删键）。
  static const String versionPreferenceKey = 'course_category_version';

  final AccountRepository _account;
  final ScoresRepository _scores;
  final SessionActions _session;
  final CourseCategoryService _categories;
  final PreferencesService _preferences;

  String _identity = '';
  CourseCategoryVersion? _manualVersion;
  final Map<CourseCategoryVersion, CourseCategoryCatalog> _catalogs = {};
  CourseCategoryVersion? _loadingVersion;
  bool _catalogLoading = false;
  bool _catalogFailed = false;
  bool _started = false;
  int _catalogRequest = 0;

  bool get isLoggedIn => _account.isLoggedIn;
  bool get isGraduateAccount => _account.isGraduateAccount;
  bool get hasScoresCache => _scores.hasScoresCache;
  bool get isRefreshing => _scores.isRefreshing;
  bool get isLoading =>
      _account.isLoading ||
      _session.running ||
      _scores.isRefreshing ||
      _catalogLoading;
  String? get lastError => _scores.lastError;

  List<ScoreEntry> get scores => _scores.scores;

  /// 从当前账号学号识别出的入学年份。
  ///
  /// 只按学号判断，不依赖账号类型标记：该标记在冷启动/换号恢复时可能滞后，
  /// 一旦把 `923…` 误当成研究生，就会错误兜底到 2026 版。
  int? get enrollmentYear => enrollmentYearFromStudentId(_identity);

  /// 学号对应且受支持的分类口径版本；无法判断或超出范围时为 null。
  CourseCategoryVersion? get detectedVersion =>
      CourseCategoryVersion.forEnrollmentYear(enrollmentYear ?? -1);

  /// 按学号自动选择的版本；无法判断时兜底为最新版（2026 版）。
  CourseCategoryVersion get autoVersion =>
      detectedVersion ?? CourseCategoryVersion.fallback;

  /// 当前实际使用的分类口径版本。
  ///
  /// 自动模式必须严格跟随学号；只有用户手动选择且与自动结果不同才构成覆盖。
  CourseCategoryVersion get effectiveVersion {
    final manual = _manualVersion;
    if (manual != null && manual != autoVersion) return manual;
    return autoVersion;
  }

  /// 是否处于自动选择状态。
  bool get isAutoVersion => effectiveVersion == autoVersion;

  /// 用户显式选择的版本；自动模式下返回 null。
  CourseCategoryVersion? get manualVersion =>
      isAutoVersion ? null : _manualVersion;

  /// 当前版本对应的分类表；未加载或切换成功前返回 null。
  CourseCategoryCatalog? get catalog => _catalogs[effectiveVersion];
  bool get catalogLoading => _catalogLoading;

  /// 分类表是否拉取失败（页面据此提示「全部按未分类展示」并给重试入口）。
  bool get catalogFailed => _catalogFailed;

  String get _versionPreferenceStorageKey =>
      accountScopedStorageKey(versionPreferenceKey, _identity);

  CourseCategoryVersion? _readManualVersion() =>
      CourseCategoryVersion.fromStorage(
        _preferences.getString(_versionPreferenceStorageKey),
      );

  CourseSelectionSummary buildSummary() => buildCourseSelectionSummary(
    // 同一课程的正考 / 补考 / 重修必须合并，否则学分与“已通过”会重复计算。
    // 这里按**课程号跨学期**合并：重修通过后成绩挂在重修所在学期，只按学期
    // 合并会把它当成另一门课，学分加两次、「未通过」也多算一门。
    entries: collapseScoreEntriesByCourse(scores),
    catalog: catalog,
  );

  /// 手动切换分类口径版本；传 null 恢复按学号自动选择。
  ///
  /// 选择按账号分档落盘，下次进入或重启后仍保留。
  Future<void> setManualVersion(CourseCategoryVersion? version) async {
    // 切回「自动」或首次手动选择时，都以当前账号为准：先重新取学号，避免
    // _identity 还是空串时把自动版本兜底成 2026。
    _syncIdentityFromAccount();
    final previousVersion = effectiveVersion;
    final identity = _identity;
    final storageKey = _versionPreferenceStorageKey;
    // 用户手动选择的值才是这里的写入值；_syncIdentityFromAccount 可能刚按
    // 磁盘恢复过 _manualVersion，不能据此提前返回，否则“自动”删不掉旧存储。
    _manualVersion = version;

    final preferences = await _preferences.open();
    if (isDisposed || identity != _identity || _manualVersion != version) {
      return;
    }
    if (version == null) {
      await preferences.remove(storageKey);
    } else {
      await preferences.setString(storageKey, version.storageValue);
    }
    if (isDisposed || identity != _identity || _manualVersion != version) {
      return;
    }
    if (effectiveVersion != previousVersion) {
      _onVersionChanged();
    } else {
      notifyListeners();
    }
  }

  @override
  void onDataChanged() {
    _syncIdentityFromAccount();
    super.onDataChanged();
  }

  /// 重新取当前账号学号；学号变化时重算自动版本并读取该账号的手动选择。
  ///
  /// 页面每次进入都会调用 [ensureReady]；账号通知之外再做一次同步，避免
  /// 冷启动/换号恢复时只依赖通知而停在旧的兜底版本。
  void _syncIdentityFromAccount() {
    final nextIdentity = _account.lastLoginStudentId?.trim() ?? '';
    if (nextIdentity == _identity) {
      final restored = _readManualVersion();
      final resolved = _resolveManualVersion(restored);
      if (resolved != _manualVersion) {
        final previousVersion = effectiveVersion;
        _manualVersion = resolved;
        if (effectiveVersion != previousVersion) {
          _onVersionChanged();
        } else {
          notifyListeners();
        }
      }
      return;
    }
    final previousVersion = effectiveVersion;
    _identity = nextIdentity;
    _manualVersion = _resolveManualVersion(_readManualVersion());
    if (effectiveVersion != previousVersion) {
      _onVersionChanged();
    } else {
      notifyListeners();
    }
  }

  /// 学号可识别时，历史存储中的同版本手动值视为自动，防止自动模式被
  /// 旧存档的默认值“假装”成手动覆盖。
  CourseCategoryVersion? _resolveManualVersion(CourseCategoryVersion? stored) {
    if (stored != null && stored == autoVersion) return null;
    return stored;
  }

  /// 每次进入页面时调用：先重新读取当前学号，再按需拉分类表和补成绩。
  ///
  /// 重复调用不会重复拉取已在内存里的分类表；学号变化时由
  /// [_syncIdentityFromAccount] 负责切换版本。
  void ensureReady() {
    if (isDisposed) {
      return;
    }
    _syncIdentityFromAccount();
    if (_started) {
      return;
    }
    _started = true;
    unawaited(_restoreVersionAndLoadCatalog());
    if (scores.isEmpty && isLoggedIn) {
      unawaited(refreshScores());
    }
  }

  Future<void> _restoreVersionAndLoadCatalog() async {
    final preferences = await _preferences.open();
    if (isDisposed) {
      return;
    }
    final previousVersion = effectiveVersion;
    _manualVersion = _resolveManualVersion(
      CourseCategoryVersion.fromStorage(
        preferences.getString(_versionPreferenceStorageKey),
      ),
    );
    if (effectiveVersion != previousVersion) {
      _onVersionChanged();
      return;
    }
    if (catalog == null) {
      await loadCatalog();
    } else {
      notifyListeners();
    }
  }

  /// 拉取当前版本的分类表。`force` 为 true 时忽略内存缓存重新下载。
  Future<void> loadCatalog({bool force = false}) async {
    if (isDisposed) {
      return;
    }
    final version = effectiveVersion;
    if (!force && _catalogs[version] != null) {
      return;
    }
    if (!force && _catalogLoading && _loadingVersion == version) {
      return;
    }
    final request = ++_catalogRequest;
    _catalogLoading = true;
    _loadingVersion = version;
    _catalogFailed = false;
    notifyListeners();

    final catalog = await _categories.fetchCatalog(version: version);
    if (isDisposed || request != _catalogRequest) {
      return;
    }
    if (catalog != null) {
      _catalogs[version] = catalog;
    }
    _catalogLoading = false;
    _loadingVersion = null;
    // 有旧缓存时刷新失败不算「不可用」，只是这次没更新；提示文案会区分。
    _catalogFailed = catalog == null;
    notifyListeners();
  }

  /// 只刷新课程成绩（跳过四六级那次请求），分类表失败过就顺带重试。
  Future<void> refreshScores() async {
    await _scores.refresh(
      isGraduateAccount: isGraduateAccount,
      includeCet: false,
    );
    if (isDisposed) {
      return;
    }
    if (catalog == null) {
      await loadCatalog(force: true);
    }
  }

  /// 页面下拉刷新：成绩与分类表一起重来。
  Future<void> refreshAll() async {
    await refreshScores();
    if (isDisposed) {
      return;
    }
    await loadCatalog(force: catalog != null);
  }

  /// 分类口径切换后丢弃旧请求结果；新版本有内存缓存就直接用，否则重新拉。
  void _onVersionChanged() {
    _catalogRequest++;
    _catalogLoading = false;
    _loadingVersion = null;
    _catalogFailed = false;
    notifyListeners();
    if (_started && catalog == null) {
      unawaited(loadCatalog());
    }
  }
}
