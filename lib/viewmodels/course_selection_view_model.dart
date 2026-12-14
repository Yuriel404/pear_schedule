import 'dart:async';

import '../models/course_category_catalog.dart';
import '../models/course_selection_summary.dart';
import '../models/score_entry.dart';
import '../repositories/account_repository.dart';
import '../repositories/scores_repository.dart';
import '../services/course_category_service.dart';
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
  ) : super([_account, _scores, _session]);

  final AccountRepository _account;
  final ScoresRepository _scores;
  final SessionActions _session;
  final CourseCategoryService _categories;

  CourseCategoryCatalog? _catalog;
  bool _catalogLoading = false;
  bool _catalogFailed = false;
  bool _started = false;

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
  CourseCategoryCatalog? get catalog => _catalog;
  bool get catalogLoading => _catalogLoading;

  /// 分类表是否拉取失败（页面据此提示「全部按未分类展示」并给重试入口）。
  bool get catalogFailed => _catalogFailed;

  CourseSelectionSummary buildSummary() => buildCourseSelectionSummary(
    // 同一课程的正考 / 补考 / 重修必须合并，否则学分与“已通过”会重复计算。
    // 这里按**课程号跨学期**合并：重修通过后成绩挂在重修所在学期，只按学期
    // 合并会把它当成另一门课，学分加两次、「未通过」也多算一门。
    entries: collapseScoreEntriesByCourse(scores),
    catalog: _catalog,
  );

  /// 首次进入页面时调用：并发拉分类表；本地还没有成绩且已登录时补一次成绩。
  ///
  /// 重复调用无副作用，返回的 Future 只在真正需要加载时才等待，页面不必
  /// 在 initState 里 await。
  void ensureReady() {
    if (_started || isDisposed) {
      return;
    }
    _started = true;
    if (_catalog == null) {
      unawaited(loadCatalog());
    }
    if (scores.isEmpty && isLoggedIn) {
      unawaited(refreshScores());
    }
  }

  /// 拉取分类表。`force` 为 true 时忽略内存缓存重新下载。
  Future<void> loadCatalog({bool force = false}) async {
    if (isDisposed || _catalogLoading) {
      return;
    }
    if (_catalog != null && !force) {
      return;
    }
    _catalogLoading = true;
    _catalogFailed = false;
    notifyListeners();

    final catalog = await _categories.fetchCatalog();
    if (isDisposed) {
      return;
    }
    if (catalog != null) {
      _catalog = catalog;
    }
    _catalogLoading = false;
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
    if (_catalog == null) {
      await loadCatalog(force: true);
    }
  }

  /// 页面下拉刷新：成绩与分类表一起重来。
  Future<void> refreshAll() async {
    await refreshScores();
    if (isDisposed) {
      return;
    }
    await loadCatalog(force: _catalog != null);
  }
}
