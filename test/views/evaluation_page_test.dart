import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/evaluation.dart';
import 'package:njust_schedule/services/evaluation_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/evaluation_overview_page.dart';

final _theoryCategory = EvaluationCategory(
  label: '理论课评教',
  listUri: Uri.parse(
    'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj01id=1',
  ),
);

final _labCategory = EvaluationCategory(
  label: '实验课评课',
  listUri: Uri.parse(
    'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_list.do?pj01id=2',
  ),
);

EvaluationForm _form() {
  const labels = ['很符合', '较符合', '一般', '不符合', '极不符合'];
  const scores = [10.0, 8.0, 6.0, 4.0, 2.0];
  return EvaluationForm(
    actionUri: Uri.parse('https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_save.do'),
    hiddenFields: const [EvaluationHiddenField('issubmit', '0')],
    questions: [
      for (var i = 0; i < 2; i++)
        EvaluationQuestion(
          key: '${i + 1}',
          text: '第 ${i + 1} 题题干',
          options: [
            for (var j = 0; j < 5; j++)
              EvaluationOption(
                label: labels[j],
                value: 'Q${i + 1}_O$j',
                score: scores[j],
              ),
          ],
          maxScore: 10,
        ),
    ],
  );
}

class _FakeGateway implements EvaluationGateway {
  int saveCalls = 0;
  int submitCalls = 0;
  bool submittedAll = false;
  final Set<String> submittedIds = <String>{};

  EvaluationTask _task({
    required String id,
    required String categoryLabel,
    required String courseCode,
    required String courseName,
    required String teacher,
  }) {
    final submitted = submittedAll || submittedIds.contains(id);
    return EvaluationTask(
      id: id,
      categoryLabel: categoryLabel,
      courseCode: courseCode,
      courseName: courseName,
      teacherName: teacher,
      status: submitted ? EvaluationStatus.submitted : EvaluationStatus.pending,
      editUri: Uri.parse(
        'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=$id',
      ),
      totalScore: submitted ? 18 : null,
    );
  }

  @override
  Future<List<EvaluationCategory>> fetchEvaluationCategories() async {
    return [_theoryCategory, _labCategory];
  }

  @override
  Future<EvaluationListPage> fetchEvaluationTasks(
    EvaluationCategory category,
  ) async {
    final tasks = category.label == _theoryCategory.label
        ? [
            _task(
              id: 'theory-1',
              categoryLabel: _theoryCategory.label,
              courseCode: '06039901',
              courseName: 'Python程序设计',
              teacher: '张老师',
            ),
          ]
        : [
            _task(
              id: 'lab-1',
              categoryLabel: _labCategory.label,
              courseCode: '10063001',
              courseName: '大学物理实验',
              teacher: '李老师',
            ),
          ];
    return EvaluationListPage(
      tasks: tasks,
      totalCount: tasks.length,
      totalPages: 1,
      currentPage: 1,
    );
  }

  @override
  Future<EvaluationForm> fetchEvaluationForm(Uri editUri) async => _form();

  @override
  Future<EvaluationSubmitResult> submitEvaluation(
    EvaluationForm form,
    Map<String, String> answers, {
    required bool finalSubmit,
  }) async {
    if (finalSubmit) {
      submitCalls++;
      submittedAll = true;
    } else {
      saveCalls++;
    }
    return EvaluationSubmitResult(
      success: true,
      message: finalSubmit ? '提交成功' : '保存成功',
      finalSubmit: finalSubmit,
    );
  }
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

Future<({AppDependencies dependencies, _FakeGateway gateway})> _pumpOverview(
  WidgetTester tester, {
  Set<String> submittedIds = const <String>{},
}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final storage = _MemoryStorage();
  final gateway = _FakeGateway()..submittedIds.addAll(submittedIds);
  final dependencies = AppDependencies(
    storage: storage,
    evaluationGateway: gateway,
    evaluationDelay: (_) async {},
    evaluationCompletedAction: () async {},
  );
  addTearDown(() {
    dependencies.dispose();
  });
  await dependencies.account.login(
    username: 'demo',
    password: 'demo',
    isGraduateAccount: false,
  );
  await tester.pumpWidget(
    AppScope(
      dependencies: dependencies,
      child: const MaterialApp(home: EvaluationOverviewPage()),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
  return (dependencies: dependencies, gateway: gateway);
}

void main() {
  testWidgets('总评价直接批量选档、保存、确认提交与教务核验', (tester) async {
    final fixture = await _pumpOverview(tester);
    final gateway = fixture.gateway;

    expect(find.text('总评价'), findsOneWidget);
    expect(find.text('全部课程'), findsOneWidget);
    expect(find.text('2 门'), findsOneWidget);
    expect(find.text('保存到教务 2 门'), findsOneWidget);
    expect(find.text('评价分类'), findsOneWidget);

    // 展开分类后直接在总评价页勾选与定档，不再进入独立的一键评教页。
    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_理论课评教')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('大学物理实验'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('evaluation_one_理论课评教_high')),
    );
    await tester.pumpAndSettle();
    // 收起本分类，避免展开后的长列表把下一个分类按钮挤出视口。
    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_理论课评教')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_实验课评课')),
    );
    await tester.pumpAndSettle();
    expect(find.text('大学物理实验'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('evaluation_one_实验课评课_high')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存到教务 2 门'));
    await tester.pumpAndSettle();
    expect(find.text('确认提交'), findsOneWidget);
    expect(find.text('已保存 2 门'), findsOneWidget);
    expect(find.text('理论课评教'), findsOneWidget);
    expect(find.text('实验课评课'), findsOneWidget);
    expect(find.text('Python程序设计'), findsNothing);
    expect(find.text('大学物理实验'), findsNothing);
    expect(gateway.saveCalls, 2);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_save_category_理论课评教')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('大学物理实验'), findsNothing);
    expect(find.text('18 分'), findsOneWidget);
    expect(find.text('已保存'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_save_category_实验课评课')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsNothing);
    expect(find.text('大学物理实验'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_save_category_实验课评课')),
    );
    await tester.pumpAndSettle();
    expect(find.text('大学物理实验'), findsNothing);

    await tester.tap(find.text('提交 2 门'));
    await tester.pumpAndSettle();
    expect(find.text('提交后锁定'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pumpAndSettle();

    expect(gateway.saveCalls, 2);
    expect(gateway.submitCalls, 2);
    expect(find.text('提交结果'), findsOneWidget);
    expect(find.text('已完成 2 门'), findsOneWidget);
    expect(find.text('理论课评教'), findsOneWidget);
    expect(find.text('实验课评课'), findsOneWidget);
    expect(find.text('Python程序设计'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_submit_category_理论课评教')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('大学物理实验'), findsNothing);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('18 分'), findsOneWidget);

    await tester.tap(find.text('返回总评价'));
    await tester.pumpAndSettle();
    expect(find.text('总评价'), findsOneWidget);
    expect(find.text('已评 2'), findsOneWidget);
  });

  testWidgets('总评价页直接有全部课程档位，分类展开可按课程进详情', (tester) async {
    await _pumpOverview(tester);

    expect(find.byKey(const ValueKey('evaluation_all_open')), findsNothing);
    expect(find.text('查看全部'), findsNothing);
    expect(find.byKey(const ValueKey('evaluation_one_all_high')), findsOneWidget);
    expect(find.byKey(const ValueKey('evaluation_one_all_medium')), findsOneWidget);
    expect(find.byKey(const ValueKey('evaluation_one_all_low')), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_理论课评教')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('全选本分类'), findsOneWidget);
    expect(find.text('逐门评教'), findsNothing);

    // 勾选单门课程不应撑开档位行；单门档位改为点进详情处理。
    final before = tester.getTopLeft(find.text('Python程序设计'));
    await tester.tap(
      find.byKey(const ValueKey('evaluation_task_checkbox_theory-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('evaluation_one_task_theory-1_high')),
      findsNothing,
    );
    expect(
      tester.getTopLeft(find.text('Python程序设计')).dy,
      before.dy,
    );

    await tester.tap(find.text('Python程序设计'));
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.byKey(const ValueKey('evaluation_detail_theory-1_high')),
        findsOneWidget);
    expect(find.text('提交'), findsOneWidget);

    // 详情内可以按档位预填，也可逐题改答案。
    await tester.tap(
      find.byKey(const ValueKey('evaluation_detail_theory-1_high')),
    );
    await tester.pumpAndSettle();
    expect(find.text('已选 2 / 2'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
  });

  testWidgets('全部课程下方直接有档位且点击生效', (tester) async {
    final fixture = await _pumpOverview(tester);
    final gateway = fixture.gateway;

    expect(find.text('全部课程'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('evaluation_one_all_high')));
    await tester.pumpAndSettle();

    // 档位按钮只负责设档，保存仍由底栏按钮触发，不会误跳保存结果。
    expect(gateway.saveCalls, 0);
    expect(find.text('全部课程'), findsOneWidget);
    expect(find.text('保存到教务 2 门'), findsOneWidget);
  });

  testWidgets('分类展开列表同时显示已评课程与未评课程', (tester) async {
    await _pumpOverview(tester, submittedIds: {'theory-1'});

    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_理论课评教')),
    );
    await tester.pumpAndSettle();

    // 已评课程也要显示在分类展开列表里，只是不参与批量勾选。
    expect(find.text('Python程序设计'), findsOneWidget);
    final checkbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey('evaluation_task_checkbox_theory-1')),
    );
    expect(checkbox.onChanged, isNull);
    expect(checkbox.value, isNot(isTrue));
  });
}
