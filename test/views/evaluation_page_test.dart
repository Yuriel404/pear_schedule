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

  EvaluationTask _task({
    required String id,
    required String categoryLabel,
    required String courseCode,
    required String courseName,
    required String teacher,
  }) {
    return EvaluationTask(
      id: id,
      categoryLabel: categoryLabel,
      courseCode: courseCode,
      courseName: courseName,
      teacherName: teacher,
      status: submittedAll
          ? EvaluationStatus.submitted
          : EvaluationStatus.pending,
      editUri: Uri.parse(
        'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=$id',
      ),
      totalScore: submittedAll ? 18 : null,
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
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final storage = _MemoryStorage();
  final gateway = _FakeGateway();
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
  testWidgets('一键评教完成选档、批量保存、确认提交与教务核验', (tester) async {
    final fixture = await _pumpOverview(tester);
    final gateway = fixture.gateway;

    expect(find.text('总评价'), findsOneWidget);
    expect(find.text('一键评教 2 门'), findsOneWidget);
    expect(find.text('全部课程'), findsOneWidget);
    expect(find.text('2 门'), findsOneWidget);

    await tester.tap(find.text('一键评教 2 门'));
    await tester.pumpAndSettle();
    expect(find.text('一键评教'), findsOneWidget);
    expect(find.text('已选 2 门'), findsOneWidget);
    expect(find.text('待选档位 2 门'), findsOneWidget);
    expect(find.text('评价分类'), findsOneWidget);

    // 全部课程直接定高档：一次点击覆盖所有分类与课程。
    await tester.tap(find.byKey(const ValueKey('evaluation_one_all_high')));
    await tester.pumpAndSettle();
    expect(find.text('待选档位 2 门'), findsNothing);

    // 展开分类后，单门课程可单独切档，全选档位显示“混合”。
    await tester.tap(find.byTooltip('展开').first);
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('evaluation_one_task_theory-1_low')),
    );
    await tester.pumpAndSettle();
    expect(find.text('混合'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('evaluation_one_all_high')));
    await tester.pumpAndSettle();
    expect(find.text('混合'), findsNothing);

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
    expect(find.text('一键评教'), findsOneWidget);
    expect(find.text('已评 2'), findsOneWidget);
  });

  testWidgets('分类页支持查看全部、单门快捷预填、自定义保存与分数回显', (tester) async {
    final fixture = await _pumpOverview(tester);
    final gateway = fixture.gateway;

    await tester.tap(find.byKey(const ValueKey('evaluation_all_open')));
    await tester.pumpAndSettle();
    expect(find.text('全部课程'), findsOneWidget);
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('大学物理实验'), findsOneWidget);
    expect(find.text('理论课评教 1'), findsOneWidget);
    expect(find.text('实验课评课 1'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('evaluation_category_open_理论课评教')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('evaluation_task_tier_theory-1_high')),
    );
    await tester.pumpAndSettle();
    expect(find.text('评价确认'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);

    await tester.tap(find.text('查看全部内容'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 题题干'), findsOneWidget);
    expect(find.text('第 2 题题干'), findsOneWidget);
    expect(find.text('已选 2 / 2'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);

    await tester.tap(find.textContaining('一般 6分').first);
    await tester.pumpAndSettle();
    expect(find.text('14'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '保存'));
    await tester.pumpAndSettle();
    expect(gateway.saveCalls, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('评价确认'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('Python程序设计'), findsOneWidget);
    expect(find.text('14 分'), findsOneWidget);
    expect(find.text('待提交'), findsOneWidget);
  });
}
