import '../models/semester_date_catalog.dart';
import '../models/semester_sync_plan.dart';
import '../repositories/semester_sync_repository.dart';
import '../services/diagnostic_log.dart';
import 'view_model.dart';

/// 学期开学日期云端同步的编排。
///
/// 判断逻辑全部在 [SemesterSyncRepository] 里，这里只负责顺序
/// （先读存档、必要时再补拉校历）与结果文案，供界面直接展示。
class SemesterSyncViewModel extends ViewModel {
  SemesterSyncViewModel(this._sync, {DiagnosticLog? diagnostics})
    : _diagnostics = diagnostics,
      super([_sync]);

  final SemesterSyncRepository _sync;
  final DiagnosticLog? _diagnostics;

  bool get enabled => _sync.enabled;
  bool get hasCatalog => _sync.hasCatalog;
  SemesterDateCatalog get catalog => _sync.catalog;

  bool _busy = false;

  /// 是否正在拉取云端校历（只有用户手动点击时才可能为 true）。
  bool get isBusy => _busy;

  String? _message;

  /// 最近一次操作的结果；界面取走后应当调用 [clearMessage]。
  String? get message => _message;

  Future<void> Function(bool) get setEnabled => _sync.setEnabled;

  Future<void> prefetchCatalog() => _sync.ensureCatalog();

  /// 判断某个学期是否需要同步。
  ///
  /// [forceRefresh] 用于用户手动点击：即使上次拉过也要重新拿一次，
  /// 这样"我明明已经改过云端文件了"这类情况能立刻生效。
  /// [forceReview] 同样属于用户主动核对：绕过「已决定过」与「本地为
  /// 手动设置」两类抑制，只要参考日期与本地不同就照常询问。
  Future<SemesterSyncPlan?> evaluate(
    String semester, {
    bool forceRefresh = false,
    bool forceReview = false,
  }) async {
    final term = semester.trim();
    if (term.isEmpty) return null;
    await _sync.restore();
    if (!_sync.enabled) return null;

    // 云端缺这个学期时也要走一次补拉：ensureCatalog 会再尝试教务处回退
    // （同一学期一次会话只试一次，不会反复等待网络）。
    final needFetch =
        forceRefresh ||
        !_sync.hasCatalog ||
        _sync.catalog.entryOf(term) == null;
    if (needFetch) {
      _setBusy(true);
      try {
        await _sync.ensureCatalog(force: forceRefresh, semester: term);
      } finally {
        _setBusy(false);
      }
    }
    return _sync.planFor(term, forceReview: forceReview);
  }

  /// 采用参考日期（教务处与云端校历一致时）。
  Future<void> useReferenceDate(SemesterSyncPlan plan) async {
    final date = plan.referenceDate;
    if (date == null) return;
    // 两个来源一致时优先记成云端校历（本应用维护的那份），来源标注如实展示。
    await _adopt(plan, date, source: plan.cloudDate != null ? 'cloud' : 'jwc');
  }

  /// 采用教务处系统给出的日期（来源冲突时用户二选一）。
  Future<void> useJwcDate(SemesterSyncPlan plan) async {
    final date = plan.jwcDate;
    if (date == null) return;
    await _adopt(plan, date, source: 'jwc');
  }

  /// 采用云端校历给出的日期（来源冲突时用户二选一）。
  Future<void> useCloudDate(SemesterSyncPlan plan) async {
    final date = plan.cloudDate;
    if (date == null) return;
    await _adopt(plan, date, source: 'cloud');
  }

  /// 采纳一个日期：写进本地设置、记下来源，并把这组来源组合标记为已处理。
  Future<void> _adopt(
    SemesterSyncPlan plan,
    DateTime date, {
    required String source,
  }) async {
    await _sync.applyCloudDate(plan.semester, date, source: source);
    await _sync.rememberDecision(
      plan.semester,
      jwcDate: plan.jwcDate,
      cloudDate: plan.cloudDate,
    );
    _diagnostics?.add(
      step: '开学日期同步',
      detail:
          '${plan.semester} 采用${source == 'jwc' ? '教务处' : '云端校历'}'
          ' ${formatSemesterDate(date)}',
    );
    _message = '已将 ${plan.semester} 的开学日期设为 ${formatSemesterDate(date)}';
    notifyListeners();
  }

  /// 保留本地日期（本地是学生自己设置的，或者暂时不想动）。
  Future<void> keepLocalDate(SemesterSyncPlan plan) async {
    await _remember(plan);
    final local = plan.localDate;
    _diagnostics?.add(
      step: '开学日期同步',
      detail:
          '${plan.semester} 保留本地 ${local == null ? '未设置' : formatSemesterDate(local)}',
    );
    _message = local == null
        ? '未修改开学日期，可在设置中手动选择'
        : '已保留本地设置 ${formatSemesterDate(local)}，不会被同步覆盖';
    notifyListeners();
  }

  /// 稍后自己设置（本地还没填日期时的"暂不需要"）。
  Future<void> postpone(SemesterSyncPlan plan) async {
    await _remember(plan);
    _diagnostics?.add(step: '开学日期同步', detail: '${plan.semester} 暂不使用参考日期');
    _message = '稍后可在「设置 → 学期开始日期」手动选择';
    notifyListeners();
  }

  Future<void> _remember(SemesterSyncPlan plan) {
    return _sync.rememberDecision(
      plan.semester,
      jwcDate: plan.jwcDate,
      cloudDate: plan.cloudDate,
    );
  }

  /// 已经处理过（不再打扰）时用一句话说明现状，供手动点击时回显。
  ///
  /// `planFor` 返回 null 的原因不止「拉不到校历」，也可能是一致 / 已问过 /
  /// 云端没有这个学期，手动点击时要说清楚是哪一种。
  String explainQuiet(String semester) => _sync.explainQuiet(semester);

  /// 界面里手动改过开学日期：把来源标成"手动"，避免下次被当成云端数据。
  Future<void> noteManualSetting(String? semester) =>
      _sync.noteManualSetting(semester);

  /// 忘掉某个学期的「已决定」记录（切换学期清零开学日期时调用）。
  Future<void> forgetDecisions(String semester) =>
      _sync.forgetDecisions(semester);

  /// 当前开学日期的来源文案（`云端同步` / `手动设置` / `尚未设置`）。
  String sourceLabel(String semester) => _sync.sourceLabel(semester);

  void clearMessage() {
    if (_message == null) return;
    _message = null;
    notifyListeners();
  }

  void _setBusy(bool value) {
    if (_busy == value) return;
    _busy = value;
    notifyListeners();
  }
}
