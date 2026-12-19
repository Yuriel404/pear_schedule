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

  /// 是否正在拉取远端参考日期（手动点击或自动补同步都可能为 true）。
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
    // 新一轮评估开始前清掉上一次操作的结果文案，避免旧消息被当成本次结果。
    _message = null;

    // 每次评估都让 repository 补齐该学期的三个参考来源；它内部按会话做了
    // 缓存（云端整份一次、教务处/智慧理工按学期各一次），不会重复请求。
    _setBusy(true);
    try {
      await _sync.ensureCatalog(force: forceRefresh, semester: term);
    } catch (_) {
      // 远端来源属于"有就用、没有就算了"：拉取异常不该阻塞本地设置与界面。
    } finally {
      _setBusy(false);
    }
    final plan = _sync.planFor(term, forceReview: forceReview);
    if (plan == null || !plan.willAutoAdopt) return plan;

    // 本地未设置，且各来源之间没有冲突：直接采用智慧理工教学周历的值，
    // 不弹窗询问。采用后仍返回 null（不进入询问流程），但保留「已将…设为…」
    // 的结果文案，界面据此回显，不能再用 explainQuiet 说成「一致无需更新」。
    final date = plan.ehall2Date;
    if (date != null) {
      await _adopt(plan, date, source: 'ehall2');
      _diagnostics?.addAction(
        '开学日期同步',
        detail: '${plan.semester} 本地未设置且来源无冲突，自动采用智慧理工教学周历',
      );
    }
    return null;
  }

  /// 采用参考日期（各来源一致时）。
  Future<void> useReferenceDate(SemesterSyncPlan plan) async {
    final date = plan.referenceDate;
    if (date == null) return;
    // 来源一致时如实记录日期来源：云端优先，其次教务处，最后智慧理工。
    final source = plan.cloudDate != null
        ? 'cloud'
        : plan.jwcDate != null
        ? 'jwc'
        : 'ehall2';
    await _adopt(plan, date, source: source);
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

  /// 采用智慧理工（ehall2）教学周历给出的日期（来源冲突时用户选择，或自动采用）。
  Future<void> useEhall2Date(SemesterSyncPlan plan) async {
    final date = plan.ehall2Date;
    if (date == null) return;
    await _adopt(plan, date, source: 'ehall2');
  }

  /// 采纳一个日期：写进本地设置、记下来源，并把这组来源组合标记为已处理。
  Future<void> _adopt(
    SemesterSyncPlan plan,
    DateTime date, {
    required String source,
    bool announce = true,
  }) async {
    await _sync.applyCloudDate(plan.semester, date, source: source);
    await _sync.rememberDecision(
      plan.semester,
      jwcDate: plan.jwcDate,
      cloudDate: plan.cloudDate,
      ehall2Date: plan.ehall2Date,
    );
    _diagnostics?.add(
      step: '开学日期同步',
      detail:
          '${plan.semester} 采用${_sourceName(source)} '
          '${formatSemesterDate(date)}',
    );
    if (announce) {
      _message = '已将 ${plan.semester} 的开学日期设为 ${formatSemesterDate(date)}';
    } else {
      _message = null;
    }
    notifyListeners();
  }

  String _sourceName(String source) {
    switch (source) {
      case 'jwc':
        return '教务处';
      case 'cloud':
        return '云端校历';
      case 'ehall2':
        return '智慧理工教学周历';
      default:
        return '手动设置';
    }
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
      ehall2Date: plan.ehall2Date,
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
