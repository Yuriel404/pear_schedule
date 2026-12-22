import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/evaluation.dart';

EvaluationOption _option(String label, String value, double score) {
  return EvaluationOption(label: label, value: value, score: score);
}

EvaluationForm _form({int count = 12, int optionCount = 5}) {
  const labels = ['很符合', '较符合', '一般', '不符合', '极不符合'];
  const scores = [10.0, 8.0, 6.0, 4.0, 2.0];
  return EvaluationForm(
    actionUri: Uri.parse('https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_save.do'),
    hiddenFields: const [EvaluationHiddenField('issubmit', '0')],
    questions: [
      for (var i = 0; i < count; i++)
        EvaluationQuestion(
          key: '${i + 1}',
          text: '题目 ${i + 1}',
          options: [
            for (var j = 0; j < optionCount; j++)
              _option(labels[j], 'Q${i + 1}_O$j', scores[j]),
          ],
          maxScore: scores.take(optionCount).reduce((a, b) => a > b ? a : b),
        ),
    ],
  );
}

void main() {
  group('快捷预填', () {
    test('高分取总分最高组合，中档取中间项，低分取最低组合，且不会全同列', () {
      final form = _form();
      final high = prefillEvaluationAnswers(form, EvaluationTier.high);
      final medium = prefillEvaluationAnswers(form, EvaluationTier.medium);
      final low = prefillEvaluationAnswers(form, EvaluationTier.low);
      expect([
        for (var i = 1; i <= 12; i++) high['$i'],
      ], [for (var i = 1; i <= 11; i++) 'Q${i}_O0'] + ['Q12_O1']);
      expect([
        for (var i = 1; i <= 12; i++) medium['$i'],
      ], [for (var i = 1; i <= 11; i++) 'Q${i}_O2'] + ['Q12_O1']);
      expect([
        for (var i = 1; i <= 12; i++) low['$i'],
      ], [for (var i = 1; i <= 11; i++) 'Q${i}_O4'] + ['Q12_O3']);
      for (final answers in [high, medium, low]) {
        expect(isEvaluationComplete(form, answers), isTrue);
        expect(isEvaluationUniform(form, answers), isFalse);
        expect(evaluationValidationMessage(form, answers), isNull);
      }
    });

    test('高分组合通过只调整扣分最少的题目取得最高总分', () {
      final form = EvaluationForm(
        actionUri: Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_save.do',
        ),
        hiddenFields: [],
        questions: [
          EvaluationQuestion(
            key: '1',
            text: '权重高',
            options: [
              EvaluationOption(label: '高', value: 'A1', score: 10),
              EvaluationOption(label: '中', value: 'A2', score: 8),
              EvaluationOption(label: '低', value: 'A3', score: 0),
            ],
            maxScore: 10,
          ),
          EvaluationQuestion(
            key: '2',
            text: '权重低',
            options: [
              EvaluationOption(label: '高', value: 'B1', score: 2),
              EvaluationOption(label: '中', value: 'B2', score: 1.6),
              EvaluationOption(label: '低', value: 'B3', score: 0),
            ],
            maxScore: 2,
          ),
        ],
      );
      final high = prefillEvaluationAnswers(form, EvaluationTier.high);
      expect(high, const {'1': 'A1', '2': 'B2'});
      expect(evaluationTotalScore(form, high), 11.6);
    });

    test('选项数减少时夹取索引，若仍全同列则调整最后一题', () {
      final form = _form(count: 2, optionCount: 2);
      final low = prefillEvaluationAnswers(form, EvaluationTier.low);
      expect(low['1'], 'Q1_O1');
      expect(low['2'], 'Q2_O0');
      expect(isEvaluationUniform(form, low), isFalse);
    });
  });

  group('总分、校验与分布', () {
    test('总分按选项隐藏分值求和；展示整数省略小数', () {
      final form = _form();
      final high = prefillEvaluationAnswers(form, EvaluationTier.high);
      expect(evaluationTotalScore(form, high), 118);
      expect(formatEvaluationScore(96.4), '96.4');
      expect(formatEvaluationScore(70.0), '70');
    });

    test('未答完与全部同列给出不同提示', () {
      final form = _form(count: 3);
      final missing = <String, String>{'1': 'Q1_O0', '2': 'Q2_O0'};
      expect(evaluationValidationMessage(form, missing), '还有 1 题未选');
      final uniform = <String, String>{
        '1': 'Q1_O0',
        '2': 'Q2_O0',
        '3': 'Q3_O0',
      };
      expect(evaluationValidationMessage(form, uniform), '至少调整 1 题');
    });

    test('零分题按选项列计数，但不把自估区间当成五档标签', () {
      final form = EvaluationForm(
        actionUri: Uri.parse(
          'https://bkjw.njust.edu.cn/njlgdx/xspj/xspj_save.do',
        ),
        hiddenFields: [],
        questions: [
          EvaluationQuestion(
            key: '1',
            text: '计分题',
            options: [
              EvaluationOption(label: '很符合', value: 'a1', score: 10),
              EvaluationOption(label: '较符合', value: 'a2', score: 8),
              EvaluationOption(label: '一般', value: 'a3', score: 6),
              EvaluationOption(label: '不符合', value: 'a4', score: 4),
              EvaluationOption(label: '极不符合', value: 'a5', score: 2),
            ],
            maxScore: 10,
          ),
          EvaluationQuestion(
            key: '2',
            text: '你估计这门课程分数',
            options: [
              EvaluationOption(label: '85分以上', value: 'b1', score: 0),
              EvaluationOption(label: '70-84分', value: 'b2', score: 0),
              EvaluationOption(label: '60-69分', value: 'b3', score: 0),
              EvaluationOption(label: '40-59分', value: 'b4', score: 0),
              EvaluationOption(label: '40分以下', value: 'b5', score: 0),
            ],
            maxScore: 0,
          ),
        ],
      );
      final buckets = evaluationDistribution(form, const {
        '1': 'a1',
        '2': 'b1',
      });
      expect(buckets.map((bucket) => bucket.label), [
        '很符合',
        '较符合',
        '一般',
        '不符合',
        '极不符合',
      ]);
      expect(buckets.map((bucket) => bucket.count), [2, 0, 0, 0, 0]);
    });
  });
}
