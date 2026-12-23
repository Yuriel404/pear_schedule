import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/evaluation.dart';
import 'package:njust_schedule/repositories/evaluation_completion_store.dart';
import 'package:njust_schedule/services/evaluation_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/viewmodels/evaluation_view_model.dart';

final _category = EvaluationCategory(
  label: '理论课评教',
  listUri: Uri.parse(
    'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj01id=1',
  ),
);

EvaluationForm _form({Map<String, String> selected = const {}}) {
  const labels = ['很符合', '较符合', '一般', '不符合', '极不符合'];
  const scores = [10.0, 8.0, 6.0, 4.0, 2.0];
  return EvaluationForm(
    actionUri: Uri.parse('https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_save.do'),
    hiddenFields: const [
      EvaluationHiddenField('issubmit', '0'),
      EvaluationHiddenField('pj01id', '1'),
    ],
    questions: [
      for (var i = 0; i < 2; i++)
        EvaluationQuestion(
          key: '${i + 1}',
          text: '题目 ${i + 1}',
          options: [
            for (var j = 0; j < 5; j++)
              EvaluationOption(
                label: labels[j],
                value: 'Q${i + 1}_O$j',
                score: scores[j],
              ),
          ],
          maxScore: 10,
          selectedValue: selected['${i + 1}'],
        ),
    ],
  );
}

EvaluationTask _task({
  EvaluationStatus status = EvaluationStatus.pending,
  String id = 'task-1',
  String courseCode = '06039901',
  String courseName = 'Python程序设计',
}) {
  return EvaluationTask(
    id: id,
    categoryLabel: _category.label,
    courseCode: courseCode,
    courseName: courseName,
    teacherName: '张老师',
    status: status,
    editUri: Uri.parse(
      'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=$id',
    ),
  );
}

class _FakeGateway implements EvaluationGateway {
  _FakeGateway({
    required this.serverTasks,
    List<EvaluationCategory>? categories,
  }) : categories = categories ?? [_category];

  List<EvaluationTask> serverTasks;
  final List<EvaluationCategory> categories;
  final List<bool> submitFlags = [];
  bool failSubmit = false;
  bool markSubmittedOnFinal = false;
  bool revealSubmittedOnFinal = true;
  bool removeOnFinal = false;
  int? revealAfterTaskFetches;
  int? _revealAtTaskFetch;
  int taskFetchCalls = 0;
  int formCalls = 0;
  int activeTaskFetches = 0;
  int maxConcurrentTaskFetches = 0;
  int activeFormCalls = 0;
  int maxConcurrentFormCalls = 0;
  EvaluationForm Function(Uri editUri)? formBuilder;
  final List<Map<String, String>> submittedAnswers = [];

  @override
  Future<List<EvaluationCategory>> fetchEvaluationCategories() async {
    return categories;
  }

  @override
  Future<EvaluationListPage> fetchEvaluationTasks(
    EvaluationCategory category,
  ) async {
    activeTaskFetches++;
    if (activeTaskFetches > maxConcurrentTaskFetches) {
      maxConcurrentTaskFetches = activeTaskFetches;
    }
    await Future<void>.delayed(Duration.zero);
    activeTaskFetches--;
    taskFetchCalls++;
    final revealed =
        markSubmittedOnFinal ||
        (_revealAtTaskFetch != null && taskFetchCalls >= _revealAtTaskFetch!);
    final tasks = revealed
        ? (removeOnFinal
              ? <EvaluationTask>[]
              : [
                  for (final task in serverTasks)
                    task.copyWith(
                      status: EvaluationStatus.submitted,
                      totalScore: 18,
                    ),
                ])
        : List<EvaluationTask>.of(serverTasks);
    return EvaluationListPage(
      tasks: tasks,
      totalCount: tasks.length,
      totalPages: 1,
      currentPage: 1,
    );
  }

  @override
  Future<EvaluationForm> fetchEvaluationForm(Uri editUri) async {
    activeFormCalls++;
    if (activeFormCalls > maxConcurrentFormCalls) {
      maxConcurrentFormCalls = activeFormCalls;
    }
    await Future<void>.delayed(Duration.zero);
    activeFormCalls--;
    formCalls++;
    return formBuilder?.call(editUri) ?? _form();
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation(
    EvaluationForm form,
    Map<String, String> answers, {
    required bool finalSubmit,
  }) async {
    submitFlags.add(finalSubmit);
    submittedAnswers.add(Map<String, String>.from(answers));
    if (failSubmit) {
      return EvaluationSubmitResult(
        success: false,
        message: '模拟失败',
        finalSubmit: finalSubmit,
      );
    }
    if (finalSubmit) {
      if (revealSubmittedOnFinal) markSubmittedOnFinal = true;
      final after = revealAfterTaskFetches;
      if (after != null) _revealAtTaskFetch = taskFetchCalls + after;
    }
    return EvaluationSubmitResult(
      success: true,
      message: finalSubmit ? '提交成功' : '保存成功',
      finalSubmit: finalSubmit,
    );
  }
}

EvaluationViewModel _viewModel(
  _FakeGateway gateway,
  _MemoryStorage storage, {
  Future<void> Function(Duration)? delay,
  EvaluationCompletionStore? completionStore,
  Future<void> Function()? onEvaluationCompleted,
}) {
  return EvaluationViewModel(
    gateway,
    storage: storage,
    accountKeyProvider: () => '2024001',
    isLoggedInProvider: () => true,
    delay: delay ?? (_) async {},
    completionStore: completionStore,
    onEvaluationCompleted: onEvaluationCompleted,
  );
}

void main() {
  group('教学评价状态管理', () {
    test('预填、保存草稿、重新进入恢复与正式提交', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()]);
      final viewModel = _viewModel(gateway, storage);

      await viewModel.load();
      expect(viewModel.categories.single.totalCount, 1);
      expect(
        viewModel.tasksForCategory(null).single.status,
        EvaluationStatus.pending,
      );

      expect(
        await viewModel.openForTier(
          viewModel.tasksForCategory(null).single,
          EvaluationTier.high,
        ),
        isTrue,
      );
      expect(viewModel.selectedTier, EvaluationTier.high);
      expect(viewModel.answeredCount, 2);
      expect(viewModel.validationMessage, isNull);
      expect(viewModel.totalScore, 18);
      expect(viewModel.canSaveOrSubmit, isTrue);

      expect(await viewModel.saveActive(), isNull);
      expect(gateway.submitFlags, [false]);
      expect(viewModel.activeTask?.status, EvaluationStatus.saved);
      expect(
        viewModel.tasksForCategory(null).single.status,
        EvaluationStatus.saved,
      );
      expect(
        viewModel.scoreForTask(viewModel.tasksForCategory(null).single),
        18,
      );
      viewModel.dispose();

      gateway.serverTasks = [
        gateway.serverTasks.single.copyWith(status: EvaluationStatus.saved),
      ];
      final reopened = _viewModel(gateway, storage);
      await reopened.load();
      expect(
        reopened.tasksForCategory(null).single.status,
        EvaluationStatus.saved,
      );
      await reopened.openForDetail(reopened.tasksForCategory(null).single);
      expect(reopened.selectedTier, EvaluationTier.high);
      expect(reopened.answers, const {'1': 'Q1_O0', '2': 'Q2_O1'});
      expect(reopened.totalScore, 18);

      expect(await reopened.submitActive(), isNull);
      expect(gateway.submitFlags.last, isTrue);
      expect(reopened.isActiveSubmitted, isTrue);
      expect(
        reopened.tasksForCategory(null).single.status,
        EvaluationStatus.submitted,
      );
      expect(storage.values['evaluation_drafts_v1_2024001'], isNull);
      reopened.dispose();

      gateway.serverTasks = [
        gateway.serverTasks.single.copyWith(status: EvaluationStatus.submitted),
      ];
      final afterSubmit = _viewModel(gateway, storage);
      await afterSubmit.load();
      expect(
        afterSubmit.tasksForCategory(null).single.status,
        EvaluationStatus.submitted,
      );
      await afterSubmit.openForDetail(
        afterSubmit.tasksForCategory(null).single,
      );
      expect(afterSubmit.isActiveSubmitted, isTrue);
      expect(afterSubmit.canSaveOrSubmit, isFalse);
      afterSubmit.dispose();
    });

    test('缺题、全同列禁用操作，提交失败保留当前作答', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()]);
      final viewModel = _viewModel(gateway, storage);
      await viewModel.load();
      await viewModel.openForDetail(viewModel.tasksForCategory(null).single);

      expect(viewModel.validationMessage, '还有 2 题未选');
      expect(viewModel.canSaveOrSubmit, isFalse);

      viewModel.updateAnswer('1', 'Q1_O0');
      viewModel.updateAnswer('2', 'Q2_O0');
      expect(viewModel.validationMessage, '至少调整 1 题');
      expect(viewModel.canSaveOrSubmit, isFalse);

      viewModel.updateAnswer('2', 'Q2_O1');
      expect(viewModel.validationMessage, isNull);
      expect(viewModel.canSaveOrSubmit, isTrue);
      gateway.failSubmit = true;
      expect(await viewModel.submitActive(), '模拟失败');
      expect(viewModel.isActiveSubmitted, isFalse);
      expect(viewModel.answers['2'], 'Q2_O1');
      expect(viewModel.canSaveOrSubmit, isTrue);
      viewModel.dispose();
    });

    test('一键评教批量保存并提交，按教务列表确认已评', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(
        serverTasks: [
          _task(),
          _task(id: 'task-2', courseCode: '36100002', courseName: '形势与政策(1)'),
          _task(
            id: 'task-3',
            status: EvaluationStatus.submitted,
            courseCode: '10063001',
            courseName: '大学物理实验',
          ),
        ],
      );
      final viewModel = _viewModel(gateway, storage);
      await viewModel.load();
      await viewModel.beginBatchSelection();

      expect(viewModel.selectedBatchCount, 2);
      expect(viewModel.selectedBatchMissingTierCount, 2);
      expect(viewModel.canSaveSelectedBatch, isFalse);
      expect(
        viewModel
            .evaluableTasksForCategory(null)
            .any((task) => task.id == 'task-3'),
        isFalse,
      );

      viewModel.setBatchTierForScope(null, EvaluationTier.medium);
      expect(viewModel.selectedBatchMissingTierCount, 0);
      expect(viewModel.canSaveSelectedBatch, isTrue);

      await viewModel.saveSelectedBatch();
      expect(gateway.submitFlags.where((value) => !value), hasLength(2));
      expect(gateway.formCalls, 2);
      expect(viewModel.batchProgressEntries, hasLength(2));
      expect(
        viewModel.batchProgressEntries.every((entry) => entry.success),
        isTrue,
      );
      expect(viewModel.batchSaveResults, hasLength(2));
      expect(
        viewModel.batchSaveResults.every(
          (item) => item.status == EvaluationBatchResultStatus.saved,
        ),
        isTrue,
      );
      expect(viewModel.batchSaveResults.map((item) => item.score), [14, 14]);
      expect(
        viewModel
            .tasksForCategory(null)
            .where((task) => task.status == EvaluationStatus.saved),
        hasLength(2),
      );
      expect(
        storage.values['evaluation_drafts_v1_2024001'],
        contains('"tier":"medium"'),
      );

      await viewModel.submitSavedBatch();
      expect(gateway.submitFlags.where((value) => !value), hasLength(2));
      expect(gateway.submitFlags.where((value) => value), hasLength(2));
      expect(gateway.formCalls, 2);
      expect(viewModel.batchSubmitResults, hasLength(2));
      expect(viewModel.batchProgressEntries, hasLength(2));
      expect(
        viewModel.batchProgressEntries.every(
          (entry) => entry.success && entry.status.startsWith('已提交'),
        ),
        isTrue,
      );
      expect(
        viewModel.batchSubmitResults.every(
          (item) => item.status == EvaluationBatchResultStatus.verified,
        ),
        isTrue,
      );
      expect(
        viewModel
            .tasksForCategory(null)
            .where((task) => task.status == EvaluationStatus.submitted),
        hasLength(3),
      );
      expect(storage.values['evaluation_drafts_v1_2024001'], isNull);
      viewModel.dispose();
    });

    test('教务端已评未提交的课程仍进入一键范围并使用自定义档位', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(
        serverTasks: [_task(status: EvaluationStatus.saved)],
      );
      final viewModel = _viewModel(gateway, storage);
      await viewModel.load();
      expect(
        viewModel.tasksForCategory(null).single.status,
        EvaluationStatus.saved,
      );

      await viewModel.beginBatchSelection();
      expect(viewModel.selectedBatchCount, 1);
      expect(viewModel.batchTierForTask('task-1'), EvaluationTier.custom);
      expect(viewModel.canSaveSelectedBatch, isTrue);
      viewModel.dispose();
    });

    test('教务端已有部分答案时保留原选择并补齐未答题目', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()])
        ..formBuilder = (uri) => _form(selected: const {'1': 'Q1_O2'});
      final viewModel = _viewModel(gateway, storage);
      await viewModel.load();
      await viewModel.beginBatchSelection(initialTier: EvaluationTier.high);
      await viewModel.saveSelectedBatch();

      expect(gateway.submittedAnswers, hasLength(1));
      expect(gateway.submittedAnswers.single['1'], 'Q1_O2');
      expect(gateway.submittedAnswers.single['2'], 'Q2_O1');
      expect(viewModel.batchSaveResults.single.tier, EvaluationTier.custom);
      expect(viewModel.batchSaveResults.single.score, 14);
      viewModel.dispose();
    });

    test('提交接口成功但教务列表未显示已评时标记未生效', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()])
        ..revealSubmittedOnFinal = false;
      final delays = <Duration>[];
      final viewModel = _viewModel(
        gateway,
        storage,
        delay: (duration) async => delays.add(duration),
      );
      await viewModel.load();
      await viewModel.beginBatchSelection();
      viewModel.setBatchTierForScope(null, EvaluationTier.high);
      await viewModel.saveSelectedBatch();
      await viewModel.submitSavedBatch();

      expect(gateway.submitFlags, [false, true]);
      expect(viewModel.batchSubmitResults, hasLength(1));
      expect(
        viewModel.batchSubmitResults.single.status,
        EvaluationBatchResultStatus.unverified,
      );
      expect(
        viewModel.batchSubmitResults.single.message,
        contains('教务列表未显示已评'),
      );
      expect(delays, const [
        Duration(seconds: 1),
        Duration(seconds: 3),
        Duration(seconds: 5),
        Duration(seconds: 10),
        Duration(seconds: 15),
        Duration(seconds: 20),
      ]);
      viewModel.dispose();
    });

    test('提交后先等待教务回显，未出现时退避查询且不重复提交', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()])
        ..revealSubmittedOnFinal = false
        ..revealAfterTaskFetches = 3;
      final delays = <Duration>[];
      final viewModel = _viewModel(
        gateway,
        storage,
        delay: (duration) async => delays.add(duration),
      );
      await viewModel.load();
      await viewModel.beginBatchSelection();
      viewModel.setBatchTierForScope(null, EvaluationTier.high);
      await viewModel.saveSelectedBatch();
      await viewModel.submitSavedBatch();

      expect(gateway.submitFlags.where((value) => value), hasLength(1));
      expect(delays, const [
        Duration(seconds: 1),
        Duration(seconds: 3),
        Duration(seconds: 5),
      ]);
      expect(
        viewModel.batchSubmitResults.single.status,
        EvaluationBatchResultStatus.verified,
      );
      expect(viewModel.isBatchRunning, isFalse);
      viewModel.dispose();
    });

    test('提交后课程从列表消失按已完成处理并刷新成绩', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()])
        ..removeOnFinal = true;
      final delays = <Duration>[];
      var scoreRefreshCount = 0;
      final viewModel = _viewModel(
        gateway,
        storage,
        delay: (duration) async => delays.add(duration),
        onEvaluationCompleted: () async {
          scoreRefreshCount++;
        },
      );
      await viewModel.load();
      await viewModel.beginBatchSelection();
      viewModel.setBatchTierForScope(null, EvaluationTier.high);
      await viewModel.saveSelectedBatch();
      await viewModel.submitSavedBatch();

      expect(delays, const [Duration(seconds: 1)]);
      expect(
        viewModel.batchSubmitResults.single.status,
        EvaluationBatchResultStatus.verified,
      );
      expect(viewModel.tasksForCategory(null), isEmpty);
      expect(scoreRefreshCount, 1);
      viewModel.dispose();
    });

    test('评教确认完成后记录课程，列表重新出现待评时清除', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(serverTasks: [_task()])
        ..removeOnFinal = true;
      final store = EvaluationCompletionStore(storage);
      final viewModel = _viewModel(
        gateway,
        storage,
        completionStore: store,
      );
      await viewModel.load();
      await viewModel.beginBatchSelection();
      viewModel.setBatchTierForScope(null, EvaluationTier.high);
      await viewModel.saveSelectedBatch();
      await viewModel.submitSavedBatch();
      // 完成记录写入是异步的，等它落盘。
      await Future<void>.delayed(Duration.zero);

      expect(store.isCompleted('2024001', 'code:06039901'), isTrue);

      gateway
        ..markSubmittedOnFinal = false
        ..serverTasks = [_task()];
      await viewModel.load(force: true);
      expect(store.isCompleted('2024001', 'code:06039901'), isFalse);
      viewModel.dispose();
    });

    test('一键选择支持取消单门课程，范围档位只作用于已选课程', () async {
      final storage = _MemoryStorage();
      final gateway = _FakeGateway(
        serverTasks: [
          _task(),
          _task(id: 'task-2', courseCode: '36100002', courseName: '形势与政策(1)'),
        ],
      );
      final viewModel = _viewModel(gateway, storage);
      await viewModel.load();
      await viewModel.beginBatchSelection();

      viewModel.selectBatchTask('task-1', false);
      expect(viewModel.selectedBatchCount, 1);
      viewModel.setBatchTierForScope(null, EvaluationTier.low);
      expect(viewModel.batchTierForTask('task-2'), EvaluationTier.low);
      expect(viewModel.batchTierForTask('task-1'), isNull);
      expect(viewModel.canSaveSelectedBatch, isTrue);

      viewModel.selectBatchAll(true);
      expect(viewModel.selectedBatchMissingTierCount, 1);
      expect(viewModel.canSaveSelectedBatch, isFalse);
      viewModel.setBatchTierForTask('task-1', EvaluationTier.high);
      expect(viewModel.batchTierForTask('task-1'), EvaluationTier.high);
      expect(viewModel.batchTierForTask('task-2'), EvaluationTier.low);
      expect(viewModel.batchScopeTierIsMixed(null), isTrue);
      expect(viewModel.selectedBatchMissingTierCount, 0);
      expect(viewModel.canSaveSelectedBatch, isTrue);
      viewModel.dispose();
    });

    test('评教分类逐页拉取串行，不并发压同一个教务会话', () async {
      final categories = [
        for (var i = 0; i < 4; i++)
          EvaluationCategory(
            label: '分类$i',
            listUri: Uri.parse(
              'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj01id=$i',
            ),
          ),
      ];
      final gateway = _FakeGateway(
        serverTasks: [_task()],
        categories: categories,
      );
      final viewModel = _viewModel(gateway, _MemoryStorage());

      await viewModel.load();

      expect(gateway.maxConcurrentTaskFetches, 1);
      expect(viewModel.categories, hasLength(4));
      viewModel.dispose();
    });

    test('一键保存逐门读取表单，不并发请求教务', () async {
      final gateway = _FakeGateway(
        serverTasks: [
          _task(id: 'task-1', courseCode: '1001'),
          _task(id: 'task-2', courseCode: '1002'),
          _task(id: 'task-3', courseCode: '1003'),
        ],
      );
      final viewModel = _viewModel(gateway, _MemoryStorage());

      await viewModel.load();
      await viewModel.beginBatchSelection(initialTier: EvaluationTier.high);
      await viewModel.saveSelectedBatch();

      expect(gateway.maxConcurrentFormCalls, 1);
      expect(gateway.formCalls, 3);
      viewModel.dispose();
    });
  });
}

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}
