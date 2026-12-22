import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/evaluation.dart';
import 'package:njust_schedule/widgets/evaluation_question_tile.dart';
import 'package:njust_schedule/widgets/evaluation_task_card.dart';

EvaluationTask _task(
  EvaluationStatus status, {
  String teacher = '张老师',
  double? totalScore,
}) {
  return EvaluationTask(
    id: 'task-${status.name}',
    categoryLabel: '理论课评教',
    courseCode: '06039901',
    courseName: '程序设计与算法实践',
    teacherName: teacher,
    status: status,
    editUri: Uri.parse(
      'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_edit.do?jx02id=1',
    ),
    totalScore: totalScore,
  );
}

const _question = EvaluationQuestion(
  key: '1',
  text: '将社会主义核心价值观融入教学，把正确世界观、人生观和价值观培养贯穿于教学全过程',
  options: [
    EvaluationOption(label: '很符合', value: 'a', score: 10),
    EvaluationOption(label: '较符合', value: 'b', score: 8),
    EvaluationOption(label: '一般', value: 'c', score: 6),
    EvaluationOption(label: '不符合', value: 'd', score: 4),
    EvaluationOption(label: '极不符合', value: 'e', score: 2),
  ],
  maxScore: 10,
);

void main() {
  testWidgets('未评卡片显示快捷档位，已评卡片只保留查看全部', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              EvaluationTaskCard(
                task: _task(EvaluationStatus.pending, totalScore: 14.5),
                score: 14.5,
                chosenTier: EvaluationTier.high,
                actionLabel: '自定义',
                onHigh: () {},
                onMedium: () {},
                onLow: () {},
                onViewAll: () {},
              ),
              const SizedBox(height: 12),
              EvaluationTaskCard(
                task: _task(EvaluationStatus.submitted),
                actionLabel: '查看',
                onHigh: () {},
                onMedium: () {},
                onLow: () {},
                onViewAll: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('高'), findsNWidgets(2));
    expect(find.text('中'), findsOneWidget);
    expect(find.text('低'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);
    expect(find.text('查看全部'), findsNothing);
    expect(find.text('14.5 分'), findsOneWidget);
    expect(find.text('未评'), findsOneWidget);
    expect(find.text('已评'), findsOneWidget);
  });

  testWidgets('题目在放大字体下完整显示五档选项，只读时选项不可改', (tester) async {
    var selected = 'a';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                EvaluationQuestionTile(
                  index: 0,
                  question: _question,
                  selectedValue: selected,
                  onSelected: (value) => selected = value,
                  readOnly: false,
                ),
                const EvaluationQuestionTile(
                  index: 1,
                  question: EvaluationQuestion(
                    key: '2',
                    text: '你估计这门课程分数',
                    options: [
                      EvaluationOption(label: '85分以上', value: 'x', score: 0),
                      EvaluationOption(label: '70-84分', value: 'y', score: 0),
                      EvaluationOption(label: '60-69分', value: 'z', score: 0),
                      EvaluationOption(label: '40-59分', value: 'w', score: 0),
                      EvaluationOption(label: '40分以下', value: 'v', score: 0),
                    ],
                    maxScore: 0,
                  ),
                  selectedValue: 'x',
                  onSelected: _noop,
                  readOnly: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('很符合'), findsNothing);
    expect(find.textContaining('很符合 10分'), findsOneWidget);
    expect(find.textContaining('极不符合 2分'), findsOneWidget);
    expect(find.text('不计分'), findsOneWidget);
    await tester.tap(find.textContaining('较符合 8分'));
    await tester.pump();
    expect(selected, 'b');
  });
}

void _noop(String _) {}
