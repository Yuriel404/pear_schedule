import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/evaluation.dart';
import '../repositories/evaluation_completion_store.dart';
import '../services/evaluation_service.dart';
import '../services/preferences_service.dart';

/// 教学评价的页面状态：分类 / 任务列表、表单、预填、草稿、保存与提交。
class EvaluationViewModel extends ChangeNotifier {
  EvaluationViewModel(
    this._api, {
    required PreferencesService storage,
    required String? Function() accountKeyProvider,
    required bool Function() isLoggedInProvider,
    Future<void> Function(Duration)? delay,
    EvaluationCompletionStore? completionStore,
    Future<void> Function()? onEvaluationCompleted,
  }) : _storage = storage,
       _delay = delay ?? ((duration) => Future<void>.delayed(duration)),
       _completionStore = completionStore,
       _onEvaluationCompleted = onEvaluationCompleted,
       _accountKeyProvider = accountKeyProvider,
       _isLoggedInProvider = isLoggedInProvider;

  final EvaluationGateway _api;
  final PreferencesService _storage;
  final Future<void> Function(Duration) _delay;
  final EvaluationCompletionStore? _completionStore;
  final Future<void> Function()? _onEvaluationCompleted;
  final String? Function() _accountKeyProvider;
  final bool Function() _isLoggedInProvider;

  static const String _draftKeyPrefix = 'evaluation_drafts_v1_';
  static const List<Duration> _submitVerifyDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 20),
  ];

  List<EvaluationCategory> _categories = const [];
  Map<String, List<EvaluationTask>> _tasksByCategory = {};

  /// 任务 id → 课程身份；提交后任务可能从列表消失，靠它把“已完成”落到课程上。
  final Map<String, String> _courseKeyByTaskId = {};
  Map<String, EvaluationDraft> _drafts = {};
  String? _loadedAccountKey;
  bool _loaded = false;
  bool _isLoading = false;
  String? _loadError;
  int _loadToken = 0;

  EvaluationTask? _activeTask;
  EvaluationForm? _activeForm;
  Map<String, String> _answers = {};
  EvaluationTier? _selectedTier;
  bool _isLoadingForm = false;
  String? _formError;
  bool _isSaving = false;
  bool _isSubmitting = false;
  int _formToken = 0;

  bool _batchSelectionActive = false;
  Set<String> _selectedBatchTaskIds = {};
  Map<String, EvaluationTier?> _batchTiers = {};
  final Map<String, EvaluationForm> _batchForms = {};
  final Map<String, Map<String, String>> _batchAnswers = {};
  final Map<String, double> _batchScores = {};
  Set<String> _batchTargetIds = {};
  List<EvaluationBatchResultItem> _batchSaveResults = [];
  List<EvaluationBatchResultItem> _batchSubmitResults = [];
  bool _batchRunning = false;
  String _batchProgressTitle = '';
  int _batchDone = 0;
  int _batchTotal = 0;
  String? _batchCurrentTitle;
  final List<EvaluationBatchProgressEntry> _batchProgressEntries = [];

  List<EvaluationCategory> get categories => List.unmodifiable(_categories);
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;
  bool get isLoggedIn => _isLoggedInProvider();
  bool get isLoaded => _loaded;

  int get totalCount =>
      _categories.fold(0, (sum, category) => sum + category.totalCount);

  List<EvaluationTask> tasksForCategory(String? categoryLabel) {
    if (categoryLabel == null) {
      return [
        for (final category in _categories)
          ...?_tasksByCategory[category.label],
      ];
    }
    return List.unmodifiable(
      _tasksByCategory[categoryLabel] ?? const <EvaluationTask>[],
    );
  }

  /// 还可预填的课程（未评与已保存）。已评课程不参与批量档位。
  List<EvaluationTask> evaluableTasksForCategory(String? categoryLabel) {
    return List.unmodifiable([
      for (final task in tasksForCategory(categoryLabel))
        if (task.status != EvaluationStatus.submitted) task,
    ]);
  }

  /// 当前课程已选档位；未设置或已评时返回 null。
  EvaluationTier? tierForTask(EvaluationTask task) {
    if (task.status == EvaluationStatus.submitted) return null;
    return _drafts[task.id]?.tier;
  }

  /// 课程卡片要回显的总评分。
  ///
  /// 已评与服务器已保存的分数优先；只有档位、尚未展开成具体答案的本地预填
  /// 不显示旧分数，避免把上一次的成绩误当成新选择的结果。
  double? scoreForTask(EvaluationTask task) {
    if (task.status == EvaluationStatus.submitted) return task.totalScore;
    final draft = _drafts[task.id];
    if (draft != null) {
      if (draft.answers.isEmpty) return null;
      return task.totalScore ?? draft.totalScore;
    }
    return task.totalScore;
  }

  EvaluationTask? get activeTask => _activeTask;
  EvaluationForm? get activeForm => _activeForm;
  Map<String, String> get answers => Map.unmodifiable(_answers);
  EvaluationTier? get selectedTier => _selectedTier;

  bool get isBatchSelectionActive => _batchSelectionActive;
  Set<String> get selectedBatchTaskIds =>
      Set.unmodifiable(_selectedBatchTaskIds);
  int get selectedBatchCount => _selectedBatchTaskIds.length;
  int get selectedBatchMissingTierCount => _selectedBatchTaskIds
      .where((taskId) => _batchTiers[taskId] == null)
      .length;
  bool get canSaveSelectedBatch =>
      !_batchRunning &&
      _batchSelectionActive &&
      selectedBatchCount > 0 &&
      selectedBatchMissingTierCount == 0;
  bool get isBatchRunning => _batchRunning;
  String get batchProgressTitle => _batchProgressTitle;
  int get batchDone => _batchDone;
  int get batchTotal => _batchTotal;
  String? get batchCurrentTitle => _batchCurrentTitle;
  List<EvaluationBatchProgressEntry> get batchProgressEntries =>
      List.unmodifiable(_batchProgressEntries);
  List<EvaluationBatchResultItem> get batchSaveResults =>
      List.unmodifiable(_batchSaveResults);
  List<EvaluationBatchResultItem> get batchSubmitResults =>
      List.unmodifiable(_batchSubmitResults);

  bool isBatchTaskSelected(String taskId) =>
      _selectedBatchTaskIds.contains(taskId);

  EvaluationTier? batchTierForTask(String taskId) => _batchTiers[taskId];

  bool allBatchScopeSelected(String? categoryLabel) {
    final tasks = evaluableTasksForCategory(categoryLabel);
    return tasks.isNotEmpty &&
        tasks.every((task) => _selectedBatchTaskIds.contains(task.id));
  }

  bool someBatchScopeSelected(String? categoryLabel) {
    return evaluableTasksForCategory(
      categoryLabel,
    ).any((task) => _selectedBatchTaskIds.contains(task.id));
  }

  int selectedBatchCountForScope(String? categoryLabel) {
    return evaluableTasksForCategory(
      categoryLabel,
    ).where((task) => _selectedBatchTaskIds.contains(task.id)).length;
  }

  int missingTierCountForScope(String? categoryLabel) {
    return evaluableTasksForCategory(categoryLabel)
        .where(
          (task) =>
              _selectedBatchTaskIds.contains(task.id) &&
              _batchTiers[task.id] == null,
        )
        .length;
  }

  /// 范围内已选课程的共同档位；出现空档位或不同档位时返回 null。
  EvaluationTier? uniformBatchTierForScope(String? categoryLabel) {
    final selected = evaluableTasksForCategory(
      categoryLabel,
    ).where((task) => _selectedBatchTaskIds.contains(task.id)).toList();
    if (selected.isEmpty) return null;
    EvaluationTier? tier;
    for (final task in selected) {
      final current = _batchTiers[task.id];
      if (current == null) return null;
      if (tier == null) {
        tier = current;
      } else if (tier != current) {
        return null;
      }
    }
    return tier;
  }

  bool batchScopeTierIsMixed(String? categoryLabel) {
    final selected = evaluableTasksForCategory(
      categoryLabel,
    ).where((task) => _selectedBatchTaskIds.contains(task.id)).toList();
    if (selected.isEmpty) return false;
    final tiers = <EvaluationTier>{};
    for (final task in selected) {
      final current = _batchTiers[task.id];
      if (current == null) return false;
      tiers.add(current);
    }
    return tiers.length > 1;
  }

  int customDraftCountInScope(String? categoryLabel) {
    return evaluableTasksForCategory(categoryLabel).where((task) {
      if (!_selectedBatchTaskIds.contains(task.id)) return false;
      if (_batchTiers[task.id] != EvaluationTier.custom) return false;
      final draft = _drafts[task.id];
      return draft != null &&
          draft.tier == EvaluationTier.custom &&
          draft.answers.isNotEmpty;
    }).length;
  }

  bool get isLoadingForm => _isLoadingForm;
  String? get formError => _formError;
  bool get isSaving => _isSaving;
  bool get isSubmitting => _isSubmitting;
  bool get isBusy => _isSaving || _isSubmitting;
  bool get isActiveSubmitted =>
      _activeTask?.status == EvaluationStatus.submitted;

  double get totalScore {
    final form = _activeForm;
    return form == null ? 0 : evaluationTotalScore(form, _answers);
  }

  double get maxScore => _activeForm?.maxScore ?? 0;

  int get answeredCount {
    final form = _activeForm;
    return form == null ? 0 : evaluationAnsweredCount(form, _answers);
  }

  int get questionCount => _activeForm?.questionCount ?? 0;

  String? get validationMessage {
    final form = _activeForm;
    return form == null ? null : evaluationValidationMessage(form, _answers);
  }

  bool get canSaveOrSubmit =>
      _activeForm != null &&
      _activeTask != null &&
      !isActiveSubmitted &&
      validationMessage == null &&
      !isBusy;

  List<EvaluationScoreBucket> get distribution {
    final form = _activeForm;
    return form == null ? const [] : evaluationDistribution(form, _answers);
  }

  /// 加载分类与全部任务；同一账号默认复用已加载结果。
  Future<void> load({bool force = false}) async {
    final accountKey = _accountKeyProvider() ?? '';
    if (_loadedAccountKey != null && _loadedAccountKey != accountKey) {
      _batchForms.clear();
      _batchAnswers.clear();
      _batchScores.clear();
      _batchProgressEntries.clear();
      _courseKeyByTaskId.clear();
    }
    if (!_isLoggedInProvider()) {
      _isLoading = false;
      _loadError = '请先登录教务系统';
      _loaded = false;
      _loadedAccountKey = accountKey;
      notifyListeners();
      return;
    }
    if (!force && _loaded && _loadedAccountKey == accountKey) return;

    final token = ++_loadToken;
    _isLoading = true;
    _loadError = null;
    notifyListeners();
    try {
      final fetchedCategories = await _api.fetchEvaluationCategories();
      final pages = <EvaluationListPage>[];
      for (final category in fetchedCategories) {
        pages.add(await _api.fetchEvaluationTasks(category));
      }
      if (token != _loadToken) return;

      await _loadDrafts(accountKey);
      if (token != _loadToken) return;

      final nextCategories = <EvaluationCategory>[];
      final nextTasks = <String, List<EvaluationTask>>{};
      final nextTaskIds = <String>{};
      var draftsChanged = false;
      for (var i = 0; i < fetchedCategories.length; i++) {
        final category = fetchedCategories[i];
        final page = pages[i];
        final count = page.totalCount < page.tasks.length
            ? page.tasks.length
            : page.totalCount;
        nextCategories.add(category.copyWith(totalCount: count));
        final nextList = <EvaluationTask>[];
        for (final task in page.tasks) {
          nextTaskIds.add(task.id);
          if (task.status == EvaluationStatus.submitted) {
            if (_drafts.remove(task.id) != null) draftsChanged = true;
            nextList.add(task);
            continue;
          }
          final hasDraft = _drafts.containsKey(task.id);
          nextList.add(
            hasDraft ? task.copyWith(status: EvaluationStatus.saved) : task,
          );
        }
        nextTasks[category.label] = nextList;
      }
      // 教务在提交完成后会把课程移出列表；对应草稿一并清理，
      // 避免下次进入时又出现已完成的本地待提交记录。
      for (final taskId in _drafts.keys.toList()) {
        if (nextTaskIds.contains(taskId)) continue;
        _drafts.remove(taskId);
        draftsChanged = true;
      }

      if (draftsChanged) await _persistDrafts(accountKey);
      await _syncCompletionStore(nextTasks, nextCategories, accountKey);
      _categories = nextCategories;
      _tasksByCategory = nextTasks;
      if (_batchSelectionActive) {
        final eligibleIds = <String>{
          for (final category in nextCategories)
            for (final task in nextTasks[category.label] ?? const [])
              if (task.status != EvaluationStatus.submitted) task.id,
        };
        _selectedBatchTaskIds = _selectedBatchTaskIds.intersection(eligibleIds);
        _batchTiers.removeWhere(
          (taskId, _) => !_selectedBatchTaskIds.contains(taskId),
        );
      }
      _loaded = true;
      _loadedAccountKey = accountKey;
    } catch (error) {
      if (token != _loadToken) return;
      _loadError = _friendlyError(error);
    } finally {
      if (token == _loadToken) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// 进入一键评教选择页时初始化范围与已有档位。
  ///
  /// [categoryLabel] 为空时默认选中全部未评 / 已保存课程；指定分类时只选中该分类。
  /// [initialTier] 非空时直接作为本次选中课程的初始档位。
  Future<void> beginBatchSelection({
    String? categoryLabel,
    EvaluationTier? initialTier,
  }) async {
    await load();
    final eligible = evaluableTasksForCategory(categoryLabel);
    _batchSelectionActive = true;
    _selectedBatchTaskIds = {for (final task in eligible) task.id};
    _batchTiers = {
      for (final task in eligible)
        task.id:
            initialTier ??
            _drafts[task.id]?.tier ??
            (task.status == EvaluationStatus.saved
                ? EvaluationTier.custom
                : null),
    };
    _batchAnswers.clear();
    _batchScores.clear();
    _batchTargetIds = {};
    _batchSaveResults = [];
    _batchSubmitResults = [];
    _batchProgressEntries.clear();
    _batchRunning = false;
    _batchDone = 0;
    _batchTotal = 0;
    _batchCurrentTitle = null;
    notifyListeners();
  }

  void selectBatchTask(String taskId, bool selected) {
    final task = _findTask(taskId);
    if (task == null || task.status == EvaluationStatus.submitted) return;
    if (selected) {
      _selectedBatchTaskIds.add(taskId);
      _batchTiers.putIfAbsent(
        taskId,
        () =>
            _drafts[taskId]?.tier ??
            (task.status == EvaluationStatus.saved
                ? EvaluationTier.custom
                : null),
      );
    } else {
      _selectedBatchTaskIds.remove(taskId);
    }
    notifyListeners();
  }

  void selectBatchCategory(String categoryLabel, bool selected) {
    for (final task in evaluableTasksForCategory(categoryLabel)) {
      if (selected) {
        _selectedBatchTaskIds.add(task.id);
        _batchTiers.putIfAbsent(
          task.id,
          () =>
              _drafts[task.id]?.tier ??
              (task.status == EvaluationStatus.saved
                  ? EvaluationTier.custom
                  : null),
        );
      } else {
        _selectedBatchTaskIds.remove(task.id);
      }
    }
    notifyListeners();
  }

  void selectBatchAll(bool selected) {
    for (final task in evaluableTasksForCategory(null)) {
      if (selected) {
        _selectedBatchTaskIds.add(task.id);
        _batchTiers.putIfAbsent(
          task.id,
          () =>
              _drafts[task.id]?.tier ??
              (task.status == EvaluationStatus.saved
                  ? EvaluationTier.custom
                  : null),
        );
      } else {
        _selectedBatchTaskIds.remove(task.id);
      }
    }
    notifyListeners();
  }

  void setBatchTierForTask(String taskId, EvaluationTier tier) {
    final task = _findTask(taskId);
    if (task == null || task.status == EvaluationStatus.submitted) return;
    _selectedBatchTaskIds.add(taskId);
    _batchTiers[taskId] = tier;
    _batchAnswers.remove(taskId);
    _batchScores.remove(taskId);
    notifyListeners();
  }

  void setBatchTierForScope(String? categoryLabel, EvaluationTier tier) {
    final tasks = evaluableTasksForCategory(
      categoryLabel,
    ).where((task) => _selectedBatchTaskIds.contains(task.id));
    for (final task in tasks) {
      _batchTiers[task.id] = tier;
      _batchAnswers.remove(task.id);
      _batchScores.remove(task.id);
    }
    notifyListeners();
  }

  /// 打开某个评教任务：沿用同任务已加载的表单与答案。
  Future<void> openForDetail(EvaluationTask task) async {
    if (_activeTask?.id == task.id && _activeForm != null) {
      _activeTask = task;
      notifyListeners();
      return;
    }
    await _loadTaskForm(task);
  }

  void _recordBatchProgress(
    String title,
    String status, {
    required bool success,
    double? score,
  }) {
    _batchProgressEntries.add(
      EvaluationBatchProgressEntry(
        title: title,
        status: score == null
            ? status
            : '$status ${formatEvaluationScore(score)} 分',
        success: success,
      ),
    );
  }

  /// 小并发执行，保持结果顺序与输入一致。
  ///
  /// 评教请求默认串行：同一教务会话下并发拉表单/保存会被服务端中断，并且
  /// 可能与静默重登关闭旧会话同时发生。调用方可以显式提高并发度。
  Future<List<R>> _mapConcurrent<T, R>(
    List<T> items,
    Future<R> Function(int index, T item) action, {
    int concurrency = 1,
  }) async {
    if (items.isEmpty) return const [];
    final results = List<R?>.filled(items.length, null);
    var nextIndex = 0;
    Future<void> worker() async {
      while (true) {
        final index = nextIndex++;
        if (index >= items.length) return;
        results[index] = await action(index, items[index]);
      }
    }

    final workers = math.min(concurrency, items.length);
    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
    return [for (final result in results) result as R];
  }

  Future<EvaluationForm> _formForBatchTask(EvaluationTask task) async {
    final cached = _batchForms[task.id];
    if (cached != null) return cached;
    if (task.editUri == null) {
      throw const EvaluationException('缺少评教表单地址');
    }
    final form = await _api.fetchEvaluationForm(task.editUri!);
    _batchForms[task.id] = form;
    return form;
  }

  Map<String, String> _checkedAnswers(EvaluationForm form) {
    final answers = <String, String>{};
    for (final question in form.questions) {
      final value = question.selectedValue;
      if (question.selectedIndex(value) != null) {
        answers[question.key] = value!;
      }
    }
    return answers;
  }

  Map<String, String> _answersForBatchTask(
    EvaluationTask task,
    EvaluationForm form,
    EvaluationTier tier,
  ) {
    final cached = _batchAnswers[task.id];
    final draftAnswers = _drafts[task.id]?.answers ?? const <String, String>{};
    final existing = _checkedAnswers(form);
    if (tier == EvaluationTier.custom) {
      if (draftAnswers.isNotEmpty) {
        return Map<String, String>.from(draftAnswers);
      }
      if (cached != null && cached.isNotEmpty) {
        return Map<String, String>.from(cached);
      }
      if (existing.isNotEmpty) {
        return Map<String, String>.from(existing);
      }
      throw const EvaluationException('请先完成自定义');
    }
    if (cached != null && cached.isNotEmpty) {
      return Map<String, String>.from(cached);
    }
    final generated = prefillEvaluationAnswers(form, tier);
    // 教务端已经保存过部分答案时保留原选择，只补齐未答题目；
    // 本地已有完整草稿时则按本次明确选择的档位重新生成。
    if (draftAnswers.isEmpty && existing.isNotEmpty) {
      generated.addAll(existing);
    }
    return generated;
  }

  EvaluationBatchResultItem _batchFailure(
    EvaluationTask task,
    EvaluationTier tier,
    EvaluationBatchResultStatus status,
    String message,
  ) {
    return EvaluationBatchResultItem(
      taskId: task.id,
      categoryLabel: task.categoryLabel,
      courseName: task.title,
      teacherName: task.teacherName,
      tier: tier,
      status: status,
      score: _batchScores[task.id],
      message: message,
    );
  }

  Future<EvaluationBatchResultItem> _saveBatchTask(EvaluationTask task) async {
    final tier = _batchTiers[task.id];
    if (tier == null) {
      return _batchFailure(
        task,
        EvaluationTier.custom,
        EvaluationBatchResultStatus.saveFailed,
        '尚未选择档位',
      );
    }
    try {
      final form = await _formForBatchTask(task);
      final answers = _answersForBatchTask(task, form, tier);
      var effectiveTier = tier;
      if (tier != EvaluationTier.custom) {
        final pure = prefillEvaluationAnswers(form, tier);
        if (pure.length != answers.length ||
            pure.entries.any((entry) => answers[entry.key] != entry.value)) {
          effectiveTier = EvaluationTier.custom;
        }
      }
      final validation = evaluationValidationMessage(form, answers);
      if (validation != null) throw EvaluationException(validation);
      final result = await _api.submitEvaluation(
        form,
        answers,
        finalSubmit: false,
      );
      if (!result.success) throw EvaluationException(result.message);
      final score = evaluationTotalScore(form, answers);
      _batchAnswers[task.id] = Map<String, String>.from(answers);
      _batchScores[task.id] = score;
      _drafts[task.id] = EvaluationDraft(
        taskId: task.id,
        answers: Map<String, String>.from(answers),
        tier: effectiveTier,
        updatedAt: DateTime.now(),
        totalScore: score,
      );
      _batchTiers[task.id] = effectiveTier;
      _updateTaskStatus(task.id, EvaluationStatus.saved, totalScore: score);
      return EvaluationBatchResultItem(
        taskId: task.id,
        categoryLabel: task.categoryLabel,
        courseName: task.title,
        teacherName: task.teacherName,
        tier: effectiveTier,
        status: EvaluationBatchResultStatus.saved,
        score: score,
      );
    } catch (error) {
      return _batchFailure(
        task,
        tier,
        EvaluationBatchResultStatus.saveFailed,
        _friendlyError(error),
      );
    }
  }

  /// 一键评教：逐门读取表单、生成答案并保存到教务（issubmit=0）。
  Future<void> saveSelectedBatch() async {
    if (!canSaveSelectedBatch || _batchRunning) return;
    final selectedTasks = <EvaluationTask>[];
    for (final category in _categories) {
      for (final task in _tasksByCategory[category.label] ?? const []) {
        if (_selectedBatchTaskIds.contains(task.id) &&
            task.status != EvaluationStatus.submitted) {
          selectedTasks.add(task);
        }
      }
    }
    if (selectedTasks.isEmpty) return;
    _batchTargetIds = {for (final task in selectedTasks) task.id};
    _batchSaveResults = [];
    _batchSubmitResults = [];
    _batchRunning = true;
    _batchProgressTitle = '正在保存到教务';
    _batchDone = 0;
    _batchTotal = selectedTasks.length;
    _batchCurrentTitle = null;
    _batchProgressEntries.clear();
    notifyListeners();
    try {
      final results =
          await _mapConcurrent<EvaluationTask, EvaluationBatchResultItem>(
            selectedTasks,
            (index, task) async {
              _batchCurrentTitle = task.title;
              notifyListeners();
              final result = await _saveBatchTask(task);
              _recordBatchProgress(
                task.title,
                result.status == EvaluationBatchResultStatus.saved
                    ? '已保存'
                    : '保存失败',
                success: result.status == EvaluationBatchResultStatus.saved,
                score: result.score,
              );
              _batchDone++;
              notifyListeners();
              return result;
            },
          );
      _batchSaveResults = results;
      await _persistDrafts(_accountKeyProvider() ?? '');
    } finally {
      _batchRunning = false;
      _batchDone = _batchTotal;
      _batchCurrentTitle = null;
      notifyListeners();
    }
  }

  /// 只重试上一次保存失败的课程。
  Future<void> retryFailedSaves() async {
    if (_batchRunning) return;
    final failedIndexes = [
      for (var i = 0; i < _batchSaveResults.length; i++)
        if (_batchSaveResults[i].status ==
            EvaluationBatchResultStatus.saveFailed)
          i,
    ];
    if (failedIndexes.isEmpty) return;
    _batchRunning = true;
    _batchProgressTitle = '正在重新保存';
    _batchDone = 0;
    _batchTotal = failedIndexes.length;
    _batchCurrentTitle = null;
    _batchProgressEntries.clear();
    notifyListeners();
    try {
      final targets = [
        for (final index in failedIndexes)
          (index: index, taskId: _batchSaveResults[index].taskId),
      ];
      final retried =
          await _mapConcurrent<
            ({int index, String taskId}),
            ({int index, EvaluationBatchResultItem result})
          >(targets, (position, target) async {
            final task = _findTask(target.taskId);
            final original = _batchSaveResults[target.index];
            if (task == null) {
              _recordBatchProgress(
                original.title,
                original.message ?? '保存失败',
                success: false,
                score: original.score,
              );
              _batchDone++;
              notifyListeners();
              return (index: target.index, result: original);
            }
            _batchCurrentTitle = task.title;
            notifyListeners();
            final result = await _saveBatchTask(task);
            _recordBatchProgress(
              task.title,
              result.status == EvaluationBatchResultStatus.saved
                  ? '已保存'
                  : '保存失败',
              success: result.status == EvaluationBatchResultStatus.saved,
              score: result.score,
            );
            _batchDone++;
            notifyListeners();
            return (index: target.index, result: result);
          });
      for (final entry in retried) {
        _batchSaveResults[entry.index] = entry.result;
      }
      await _persistDrafts(_accountKeyProvider() ?? '');
    } finally {
      _batchRunning = false;
      _batchDone = _batchTotal;
      _batchCurrentTitle = null;
      notifyListeners();
    }
  }

  /// 一键评教：逐门提交已保存课程，并重新拉取教务列表确认是否已评。
  Future<void> submitSavedBatch() async {
    if (_batchRunning) return;
    final targets = [
      for (final item in _batchSaveResults)
        if (item.status == EvaluationBatchResultStatus.saved) item,
    ];
    if (targets.isEmpty) return;
    _batchRunning = true;
    _batchProgressTitle = '正在提交到教务';
    _batchDone = 0;
    _batchTotal = targets.length;
    _batchCurrentTitle = null;
    _batchSubmitResults = [];
    _batchProgressEntries.clear();
    notifyListeners();
    try {
      final attempts =
          await _mapConcurrent<EvaluationBatchResultItem, _BatchSubmitAttempt>(
            targets,
            (index, item) async {
              final task = _findTask(item.taskId);
              _batchCurrentTitle = item.title;
              notifyListeners();
              _BatchSubmitAttempt attempt;
              if (task == null) {
                attempt = _BatchSubmitAttempt(
                  item: item,
                  requestSucceeded: false,
                  error: '课程已不在列表中',
                );
              } else {
                try {
                  final form = await _formForBatchTask(task);
                  final tier = _batchTiers[task.id] ?? item.tier;
                  final answers = _answersForBatchTask(task, form, tier);
                  final validation = evaluationValidationMessage(form, answers);
                  if (validation != null) throw EvaluationException(validation);
                  final result = await _api.submitEvaluation(
                    form,
                    answers,
                    finalSubmit: true,
                  );
                  if (!result.success) {
                    throw EvaluationException(result.message);
                  }
                  _batchAnswers[task.id] = Map<String, String>.from(answers);
                  attempt = _BatchSubmitAttempt(
                    item: item,
                    requestSucceeded: true,
                  );
                } catch (error) {
                  attempt = _BatchSubmitAttempt(
                    item: item,
                    requestSucceeded: false,
                    error: _friendlyError(error),
                  );
                }
              }
              _recordBatchProgress(
                item.title,
                attempt.requestSucceeded ? '已提交' : '提交失败',
                success: attempt.requestSucceeded,
                score: attempt.item.score,
              );
              _batchDone++;
              notifyListeners();
              return attempt;
            },
          );
      await _awaitSubmitReflection([for (final item in targets) item.taskId]);
      _batchSubmitResults = _resolveSubmitAttempts(attempts);
      _triggerScoreRefreshIfBatchVerified();
    } finally {
      _batchRunning = false;
      _batchDone = _batchTotal;
      _batchCurrentTitle = null;
      notifyListeners();
    }
  }

  /// 只重试提交失败或提交后未显示已评的课程。
  Future<void> retryFailedSubmits() async {
    if (_batchRunning) return;
    final failedIds = [
      for (final item in _batchSubmitResults)
        if (item.status != EvaluationBatchResultStatus.verified) item.taskId,
    ];
    if (failedIds.isEmpty) return;
    _batchRunning = true;
    _batchProgressTitle = '正在核对教务状态';
    _batchDone = 0;
    _batchTotal = failedIds.length;
    _batchCurrentTitle = null;
    _batchProgressEntries.clear();
    notifyListeners();
    try {
      await _awaitSubmitReflection(failedIds);
      if (_loadError != null) {
        _batchSubmitResults = [
          for (final item in _batchSubmitResults)
            item.status == EvaluationBatchResultStatus.verified
                ? item
                : EvaluationBatchResultItem(
                    taskId: item.taskId,
                    categoryLabel: item.categoryLabel,
                    courseName: item.courseName,
                    teacherName: item.teacherName,
                    tier: item.tier,
                    status: EvaluationBatchResultStatus.unverified,
                    score: item.score,
                    message: _loadError,
                  ),
        ];
        return;
      }
      final results = List<EvaluationBatchResultItem>.of(_batchSubmitResults);
      final remaining = <int>[];
      for (var i = 0; i < results.length; i++) {
        if (results[i].status == EvaluationBatchResultStatus.verified) continue;
        final task = _findTask(results[i].taskId);
        if (_isTaskCompleted(results[i].taskId)) {
          results[i] = EvaluationBatchResultItem(
            taskId: results[i].taskId,
            categoryLabel: results[i].categoryLabel,
            courseName: results[i].courseName,
            teacherName: results[i].teacherName,
            tier: results[i].tier,
            status: EvaluationBatchResultStatus.verified,
            score: task?.totalScore ?? results[i].score,
          );
        } else {
          remaining.add(i);
        }
      }

      if (remaining.isEmpty) {
        _batchSubmitResults = results;
        _triggerScoreRefreshIfBatchVerified();
        return;
      }

      _batchProgressTitle = '正在重新提交';
      _batchDone = 0;
      _batchTotal = remaining.length;
      notifyListeners();
      final outcomes =
          await _mapConcurrent<
            int,
            ({int index, bool succeeded, String? error})
          >(remaining, (position, index) async {
            final item = results[index];
            final task = _findTask(item.taskId);
            _batchCurrentTitle = item.title;
            notifyListeners();
            var succeeded = false;
            String? error;
            if (task == null) {
              error = '课程已不在列表中';
            } else {
              try {
                final form = await _formForBatchTask(task);
                final tier = _batchTiers[task.id] ?? item.tier;
                final answers = _answersForBatchTask(task, form, tier);
                final validation = evaluationValidationMessage(form, answers);
                if (validation != null) throw EvaluationException(validation);
                final result = await _api.submitEvaluation(
                  form,
                  answers,
                  finalSubmit: true,
                );
                if (!result.success) throw EvaluationException(result.message);
                succeeded = true;
              } catch (caught) {
                error = _friendlyError(caught);
              }
            }
            _recordBatchProgress(
              item.title,
              succeeded ? '已提交' : '提交失败',
              success: succeeded,
              score: item.score,
            );
            _batchDone++;
            notifyListeners();
            return (index: index, succeeded: succeeded, error: error);
          });
      final succeededIndexes = <int>{};
      final errors = <int, String>{};
      for (final outcome in outcomes) {
        if (outcome.succeeded) {
          succeededIndexes.add(outcome.index);
        } else {
          errors[outcome.index] = outcome.error ?? '提交失败';
        }
      }
      final succeeded = succeededIndexes;

      if (succeeded.isNotEmpty) {
        await _awaitSubmitReflection([
          for (final index in succeeded) results[index].taskId,
        ]);
      }
      for (final index in remaining) {
        final item = results[index];
        final task = _findTask(item.taskId);
        if (_isTaskCompleted(item.taskId)) {
          results[index] = EvaluationBatchResultItem(
            taskId: item.taskId,
            categoryLabel: item.categoryLabel,
            courseName: item.courseName,
            teacherName: item.teacherName,
            tier: item.tier,
            status: EvaluationBatchResultStatus.verified,
            score: task?.totalScore ?? item.score,
          );
        } else if (succeeded.contains(index)) {
          results[index] = EvaluationBatchResultItem(
            taskId: item.taskId,
            categoryLabel: item.categoryLabel,
            courseName: item.courseName,
            teacherName: item.teacherName,
            tier: item.tier,
            status: EvaluationBatchResultStatus.unverified,
            score: task?.totalScore ?? item.score,
            message: _loadError ?? '教务列表未显示已评',
          );
        } else {
          results[index] = EvaluationBatchResultItem(
            taskId: item.taskId,
            categoryLabel: item.categoryLabel,
            courseName: item.courseName,
            teacherName: item.teacherName,
            tier: item.tier,
            status: EvaluationBatchResultStatus.submitFailed,
            score: item.score,
            message: errors[index] ?? item.message,
          );
        }
      }
      _batchSubmitResults = results;
      _triggerScoreRefreshIfBatchVerified();
    } finally {
      _batchRunning = false;
      _batchDone = _batchTotal;
      _batchCurrentTitle = null;
      notifyListeners();
    }
  }

  /// 提交完成后，教务会把已完成的评教课程从列表移除。
  /// 成功刷新列表后，状态变成已提交或直接消失都算完成。
  bool _isTaskCompleted(String taskId) {
    if (_loadError != null) return false;
    final task = _findTask(taskId);
    return task == null || task.status == EvaluationStatus.submitted;
  }

  void _triggerScoreRefresh() {
    final callback = _onEvaluationCompleted;
    if (callback == null) return;
    unawaited(
      callback().catchError((Object error) {
        debugPrint('[evaluation] 评教完成后刷新成绩失败：$error');
      }),
    );
  }

  void _triggerScoreRefreshIfBatchVerified() {
    final verified = [
      for (final item in _batchSubmitResults)
        if (item.status == EvaluationBatchResultStatus.verified) item,
    ];
    if (verified.isEmpty) return;
    if (_completionStore == null) {
      _triggerScoreRefresh();
      return;
    }
    unawaited(_completeVerifiedEvaluations(verified));
  }

  Future<void> _completeVerifiedEvaluations(
    Iterable<EvaluationBatchResultItem> verified,
  ) async {
    await _markVerifiedCourses(verified);
    _triggerScoreRefresh();
  }

  /// 提交响应已返回，但教务列表回显可能稍晚。先等待再刷新，
  /// 仍未显示完成状态时按间隔继续查询；期间只刷新，不再次提交。
  Future<void> _awaitSubmitReflection(Iterable<String> taskIds) async {
    final ids = taskIds.toList();
    if (ids.isEmpty) return;
    for (var attempt = 0; attempt < _submitVerifyDelays.length; attempt++) {
      final hasPending = ids.any((taskId) => !_isTaskCompleted(taskId));
      if (!hasPending) return;
      _batchProgressTitle = attempt == 0 ? '等待教务回显' : '正在再次核对教务状态';
      _batchCurrentTitle = null;
      notifyListeners();
      await _delay(_submitVerifyDelays[attempt]);
      _batchProgressTitle = '正在核对教务状态';
      notifyListeners();
      await load(force: true);
    }
  }

  List<EvaluationBatchResultItem> _resolveSubmitAttempts(
    List<_BatchSubmitAttempt> attempts,
  ) {
    final results = <EvaluationBatchResultItem>[];
    for (final attempt in attempts) {
      final task = _findTask(attempt.item.taskId);
      if (_isTaskCompleted(attempt.item.taskId)) {
        results.add(
          EvaluationBatchResultItem(
            taskId: attempt.item.taskId,
            categoryLabel: attempt.item.categoryLabel,
            courseName: attempt.item.courseName,
            teacherName: attempt.item.teacherName,
            tier: attempt.item.tier,
            status: EvaluationBatchResultStatus.verified,
            score: task?.totalScore ?? attempt.item.score,
          ),
        );
      } else if (!attempt.requestSucceeded) {
        results.add(
          EvaluationBatchResultItem(
            taskId: attempt.item.taskId,
            categoryLabel: attempt.item.categoryLabel,
            courseName: attempt.item.courseName,
            teacherName: attempt.item.teacherName,
            tier: attempt.item.tier,
            status: EvaluationBatchResultStatus.submitFailed,
            score: attempt.item.score,
            message: attempt.error ?? '提交失败',
          ),
        );
      } else {
        results.add(
          EvaluationBatchResultItem(
            taskId: attempt.item.taskId,
            categoryLabel: attempt.item.categoryLabel,
            courseName: attempt.item.courseName,
            teacherName: attempt.item.teacherName,
            tier: attempt.item.tier,
            status: EvaluationBatchResultStatus.unverified,
            score: task?.totalScore ?? attempt.item.score,
            message: _loadError ?? '教务列表未显示已评',
          ),
        );
      }
    }
    return results;
  }

  /// 选择高 / 中 / 低后生成答案，但不保存也不提交。
  Future<bool> openForTier(EvaluationTask task, EvaluationTier tier) async {
    if (task.status == EvaluationStatus.submitted ||
        tier == EvaluationTier.custom) {
      return false;
    }
    if (_activeTask?.id == task.id && _activeForm != null) {
      _activeTask = task;
    } else if (!await _loadTaskForm(task)) {
      return false;
    }
    final form = _activeForm;
    if (form == null) return false;
    _answers = prefillEvaluationAnswers(form, tier);
    _selectedTier = tier;
    notifyListeners();
    return true;
  }

  /// 详情页错误态的重试。
  Future<void> retryActiveForm() async {
    final task = _activeTask;
    if (task == null) return;
    await _loadTaskForm(task, force: true);
  }

  void updateAnswer(String questionKey, String value) {
    final form = _activeForm;
    if (form == null || isActiveSubmitted || isBusy) return;
    EvaluationQuestion? question;
    for (final candidate in form.questions) {
      if (candidate.key == questionKey) {
        question = candidate;
        break;
      }
    }
    if (question == null || question.selectedIndex(value) == null) return;
    if (_answers[questionKey] == value) return;
    _answers = {..._answers, questionKey: value};
    if (_selectedTier != EvaluationTier.custom) {
      _selectedTier = EvaluationTier.custom;
    }
    notifyListeners();
  }

  /// 保存草稿；成功返回 null，失败返回可展示的错误文案。
  Future<String?> saveActive() async {
    if (isBusy) return '正在处理中';
    if (!canSaveOrSubmit) {
      return isActiveSubmitted ? '该评价已提交' : '请先完成全部题目并调整选项';
    }
    final form = _activeForm!;
    final task = _activeTask!;
    _isSaving = true;
    notifyListeners();
    try {
      final result = await _api.submitEvaluation(
        form,
        Map<String, String>.from(_answers),
        finalSubmit: false,
      );
      if (!result.success) {
        throw EvaluationException(result.message);
      }
      final totalScore = evaluationTotalScore(form, _answers);
      final updated =
          _updateTaskStatus(
            task.id,
            EvaluationStatus.saved,
            totalScore: totalScore,
          ) ??
          task.copyWith(status: EvaluationStatus.saved, totalScore: totalScore);
      _activeTask = updated;
      final accountKey = _accountKeyProvider() ?? '';
      _drafts[task.id] = EvaluationDraft(
        taskId: task.id,
        answers: Map<String, String>.from(_answers),
        tier: _selectedTier ?? EvaluationTier.custom,
        updatedAt: DateTime.now(),
        totalScore: totalScore,
      );
      if (_batchSelectionActive) {
        _batchForms[task.id] = form;
        _batchAnswers[task.id] = Map<String, String>.from(_answers);
        _batchScores[task.id] = totalScore;
        _selectedBatchTaskIds.add(task.id);
        _batchTiers[task.id] = _selectedTier ?? EvaluationTier.custom;
        if (_batchTargetIds.contains(task.id)) {
          _upsertBatchSaveResult(
            EvaluationBatchResultItem(
              taskId: task.id,
              categoryLabel: task.categoryLabel,
              courseName: task.title,
              teacherName: task.teacherName,
              tier: _selectedTier ?? EvaluationTier.custom,
              status: EvaluationBatchResultStatus.saved,
              score: totalScore,
            ),
          );
        }
      }
      await _persistDrafts(accountKey);
      return null;
    } catch (error) {
      return _friendlyError(error);
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  /// 正式提交；成功返回 null，失败返回可展示的错误文案。
  Future<String?> submitActive() async {
    if (isBusy) return '正在处理中';
    if (!canSaveOrSubmit) {
      return isActiveSubmitted ? '该评价已提交' : '请先完成全部题目并调整选项';
    }
    final form = _activeForm!;
    final task = _activeTask!;
    _isSubmitting = true;
    notifyListeners();
    try {
      final result = await _api.submitEvaluation(
        form,
        Map<String, String>.from(_answers),
        finalSubmit: true,
      );
      if (!result.success) {
        throw EvaluationException(result.message);
      }
      final totalScore = evaluationTotalScore(form, _answers);
      final updated =
          _updateTaskStatus(
            task.id,
            EvaluationStatus.submitted,
            totalScore: totalScore,
          ) ??
          task.copyWith(
            status: EvaluationStatus.submitted,
            totalScore: totalScore,
          );
      _activeTask = updated;
      final accountKey = _accountKeyProvider() ?? '';
      _drafts.remove(task.id);
      _selectedBatchTaskIds.remove(task.id);
      _batchTiers.remove(task.id);
      _batchTargetIds.remove(task.id);
      _batchSaveResults.removeWhere((item) => item.taskId == task.id);
      final submitIndex = _batchSubmitResults.indexWhere(
        (item) => item.taskId == task.id,
      );
      if (submitIndex >= 0) {
        final old = _batchSubmitResults[submitIndex];
        _batchSubmitResults[submitIndex] = EvaluationBatchResultItem(
          taskId: old.taskId,
          categoryLabel: old.categoryLabel,
          courseName: old.courseName,
          teacherName: old.teacherName,
          tier: old.tier,
          status: EvaluationBatchResultStatus.verified,
          score: totalScore,
        );
      }
      await _persistDrafts(accountKey);
      await _markCourseCompletedIfAllSubmitted(task);
      _triggerScoreRefresh();
      return null;
    } catch (error) {
      return _friendlyError(error);
    } finally {
      _isSubmitting = false;
      notifyListeners();
    }
  }

  /// 关闭弹层 / 离开详情时丢弃内存中的未保存修改。
  void discardActive() {
    if (isBusy) return;
    _formToken++;
    _activeTask = null;
    _activeForm = null;
    _answers = {};
    _selectedTier = null;
    _isLoadingForm = false;
    _formError = null;
    notifyListeners();
  }

  Future<bool> _loadTaskForm(EvaluationTask task, {bool force = false}) async {
    if (task.editUri == null) {
      _activeTask = task;
      _activeForm = null;
      _formError = '缺少评教表单地址';
      _isLoadingForm = false;
      notifyListeners();
      return false;
    }
    final token = ++_formToken;
    final sameTask = _activeTask?.id == task.id;
    _activeTask = task;
    if (!sameTask || force) {
      _activeForm = null;
      _answers = {};
      _selectedTier = null;
    }
    _isLoadingForm = true;
    _formError = null;
    notifyListeners();
    try {
      final form = await _api.fetchEvaluationForm(task.editUri!);
      if (token != _formToken) return false;
      _activeForm = form;
      _hydrateAnswers(form, task);
      _isLoadingForm = false;
      notifyListeners();
      return true;
    } catch (error) {
      if (token != _formToken) return false;
      _formError = _friendlyError(error);
      _isLoadingForm = false;
      notifyListeners();
      return false;
    }
  }

  void _hydrateAnswers(EvaluationForm form, EvaluationTask task) {
    final answers = <String, String>{};
    EvaluationTier? tier;
    if (task.status != EvaluationStatus.submitted) {
      final draft = _drafts[task.id];
      if (draft != null) {
        if (draft.answers.isEmpty && draft.tier != EvaluationTier.custom) {
          answers.addAll(prefillEvaluationAnswers(form, draft.tier));
          tier = draft.tier;
        } else {
          for (final question in form.questions) {
            final value = draft.answers[question.key];
            if (question.selectedIndex(value) != null) {
              answers[question.key] = value!;
            }
          }
          tier = answers.isEmpty ? null : draft.tier;
        }
      }
    }
    if (answers.isEmpty) {
      for (final question in form.questions) {
        final value = question.selectedValue;
        if (question.selectedIndex(value) != null) {
          answers[question.key] = value!;
        }
      }
      tier = answers.isEmpty ? null : EvaluationTier.custom;
    }
    _answers = answers;
    _selectedTier = tier;
  }

  EvaluationTask? _findTask(String taskId) {
    for (final category in _categories) {
      final list = _tasksByCategory[category.label];
      if (list == null) continue;
      for (final task in list) {
        if (task.id == taskId) return task;
      }
    }
    return null;
  }

  void _upsertBatchSaveResult(EvaluationBatchResultItem item) {
    final index = _batchSaveResults.indexWhere(
      (current) => current.taskId == item.taskId,
    );
    if (index >= 0) {
      _batchSaveResults[index] = item;
    } else {
      _batchSaveResults.add(item);
    }
  }

  EvaluationTask? _updateTaskStatus(
    String taskId,
    EvaluationStatus status, {
    double? totalScore,
  }) {
    for (final category in _categories) {
      final list = _tasksByCategory[category.label];
      if (list == null) continue;
      final index = list.indexWhere((task) => task.id == taskId);
      if (index < 0) continue;
      final updated = list[index].copyWith(
        status: status,
        totalScore: totalScore,
      );
      list[index] = updated;
      if (_activeTask?.id == taskId) _activeTask = updated;
      return updated;
    }
    return null;
  }

  String _draftKey(String accountKey) => '$_draftKeyPrefix$accountKey';

  Future<void> _syncCompletionStore(
    Map<String, List<EvaluationTask>> tasksByCategory,
    List<EvaluationCategory> categories,
    String accountKey,
  ) async {
    final store = _completionStore;
    if (store == null) return;
    final submitted = <String>{};
    final pending = <String>{};
    for (final category in categories) {
      for (final task
          in tasksByCategory[category.label] ?? const <EvaluationTask>[]) {
        final key = EvaluationCompletionStore.courseKeyFor(
          courseCode: task.courseCode,
          courseName: task.courseName,
        );
        _courseKeyByTaskId[task.id] = key;
        if (task.status == EvaluationStatus.submitted) {
          submitted.add(key);
        } else {
          pending.add(key);
        }
      }
    }
    await store.syncFromTasks(
      accountKey,
      submitted: submitted,
      pending: pending,
    );
  }

  Set<String> _pendingCourseKeys() {
    final pending = <String>{};
    for (final list in _tasksByCategory.values) {
      for (final task in list) {
        if (task.status == EvaluationStatus.submitted) continue;
        pending.add(
          EvaluationCompletionStore.courseKeyFor(
            courseCode: task.courseCode,
            courseName: task.courseName,
          ),
        );
      }
    }
    return pending;
  }

  /// 把已确认完成的评教落到课程上；同一课程还有未提交任务时暂不标记。
  Future<void> _markVerifiedCourses(
    Iterable<EvaluationBatchResultItem> verified,
  ) async {
    final store = _completionStore;
    if (store == null) return;
    final pending = _pendingCourseKeys();
    final keys = <String>{};
    for (final item in verified) {
      final key = _courseKeyByTaskId[item.taskId];
      if (key != null && !pending.contains(key)) keys.add(key);
    }
    await store.markCompleted(_accountKeyProvider() ?? '', keys);
  }

  Future<void> _markCourseCompletedIfAllSubmitted(EvaluationTask task) async {
    final store = _completionStore;
    if (store == null) return;
    final key = EvaluationCompletionStore.courseKeyFor(
      courseCode: task.courseCode,
      courseName: task.courseName,
    );
    _courseKeyByTaskId[task.id] = key;
    if (_pendingCourseKeys().contains(key)) return;
    await store.markCompleted(_accountKeyProvider() ?? '', [key]);
  }

  Future<void> _loadDrafts(String accountKey) async {
    _drafts = {};
    try {
      final prefs = await _storage.open();
      final raw = prefs.getString(_draftKey(accountKey));
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final taskId = entry.key?.toString() ?? '';
        final value = entry.value;
        if (taskId.isEmpty || value is! Map) continue;
        _drafts[taskId] = EvaluationDraft.fromJson(
          taskId,
          Map<String, dynamic>.from(value),
        );
      }
    } catch (_) {
      _drafts = {};
    }
  }

  Future<void> _persistDrafts(String accountKey) async {
    try {
      final prefs = await _storage.open();
      final key = _draftKey(accountKey);
      if (_drafts.isEmpty) {
        await prefs.remove(key);
        return;
      }
      await prefs.setString(
        key,
        jsonEncode({
          for (final entry in _drafts.entries) entry.key: entry.value.toJson(),
        }),
      );
    } catch (_) {
      // 草稿只是本地恢复手段，写盘失败不影响本次保存 / 提交结果。
    }
  }

  String _friendlyError(Object error) {
    return error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceFirst('EvaluationException: ', '')
        .trim();
  }
}

class _BatchSubmitAttempt {
  const _BatchSubmitAttempt({
    required this.item,
    required this.requestSucceeded,
    this.error,
  });

  final EvaluationBatchResultItem item;
  final bool requestSucceeded;
  final String? error;
}
