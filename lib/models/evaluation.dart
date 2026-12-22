/// 教学评价的数据模型与纯计算逻辑。
///
/// 页面、服务和本地草稿共用这一份定义；题目顺序、分值档位与选项文本全部
/// 来自教务页面解析结果，代码里不写死任何一门课或一道题。
enum EvaluationStatus { pending, saved, submitted }

enum EvaluationTier {
  high('高'),
  medium('中'),
  low('低'),
  custom('自定义');

  const EvaluationTier(this.label);

  final String label;

  static EvaluationTier? fromName(String? value) {
    for (final tier in values) {
      if (tier.name == value) return tier;
    }
    return null;
  }
}

class EvaluationCategory {
  const EvaluationCategory({
    required this.label,
    required this.listUri,
    this.totalCount = 0,
  });

  final String label;
  final Uri listUri;
  final int totalCount;

  EvaluationCategory copyWith({int? totalCount}) {
    return EvaluationCategory(
      label: label,
      listUri: listUri,
      totalCount: totalCount ?? this.totalCount,
    );
  }
}

class EvaluationTask {
  EvaluationTask({
    required this.categoryLabel,
    required this.courseCode,
    required this.courseName,
    required this.teacherName,
    required this.status,
    this.editUri,
    this.totalScore,
    String? id,
  }) : id =
           id ??
           editUri?.toString() ??
           '$categoryLabel|$courseCode|$courseName|$teacherName';

  final String id;
  final String categoryLabel;
  final String courseCode;
  final String courseName;
  final String teacherName;
  final EvaluationStatus status;
  final Uri? editUri;

  /// 教务列表返回的总评分；本地保存 / 提交后也会写入计算结果。
  final double? totalScore;

  String get title => courseName.trim().isEmpty ? '未命名课程' : courseName.trim();

  EvaluationTask copyWith({
    EvaluationStatus? status,
    Uri? editUri,
    double? totalScore,
  }) {
    return EvaluationTask(
      id: id,
      categoryLabel: categoryLabel,
      courseCode: courseCode,
      courseName: courseName,
      teacherName: teacherName,
      status: status ?? this.status,
      editUri: editUri ?? this.editUri,
      totalScore: totalScore ?? this.totalScore,
    );
  }
}

class EvaluationOption {
  const EvaluationOption({
    required this.label,
    required this.value,
    required this.score,
  });

  final String label;
  final String value;
  final double score;
}

class EvaluationQuestion {
  const EvaluationQuestion({
    required this.key,
    required this.text,
    required this.options,
    required this.maxScore,
    this.selectedValue,
  });

  /// 表单里的 `pj06xh`，只作为题目键使用，不参与展示排序。
  final String key;
  final String text;
  final List<EvaluationOption> options;
  final double maxScore;

  /// 教务页面已经勾选的选项（已评 / 已保存时用于只读回显）。
  final String? selectedValue;

  int? selectedIndex(String? value) {
    if (value == null || value.isEmpty) return null;
    final index = options.indexWhere((option) => option.value == value);
    return index < 0 ? null : index;
  }
}

class EvaluationHiddenField {
  const EvaluationHiddenField(this.name, this.value);

  final String name;
  final String value;
}

class EvaluationForm {
  const EvaluationForm({
    required this.actionUri,
    required this.hiddenFields,
    required this.questions,
  });

  final Uri actionUri;

  /// 按页面原顺序保留的全部 hidden 字段。
  ///
  /// `pj06xh` 会在页面里重复出现（每道题一个），提交时必须逐项保留；
  /// 因此这里不能用 Map，否则同名题目键会被覆盖。
  final List<EvaluationHiddenField> hiddenFields;
  final List<EvaluationQuestion> questions;

  /// 固定隐藏字段（不含题目键与选项分值字段）。
  Map<String, String> get fixedHiddenFields {
    final fields = <String, String>{};
    for (final field in hiddenFields) {
      if (field.name == 'pj06xh') continue;
      if (field.name.startsWith('pj0601fz_')) continue;
      fields[field.name] = field.value;
    }
    return fields;
  }

  int get questionCount => questions.length;

  double get maxScore =>
      questions.fold<double>(0, (sum, question) => sum + question.maxScore);
}

class EvaluationListPage {
  const EvaluationListPage({
    required this.tasks,
    required this.totalCount,
    required this.totalPages,
    required this.currentPage,
  });

  final List<EvaluationTask> tasks;
  final int totalCount;
  final int totalPages;
  final int currentPage;
}

class EvaluationDraft {
  const EvaluationDraft({
    required this.taskId,
    required this.answers,
    required this.tier,
    required this.updatedAt,
    this.totalScore,
  });

  final String taskId;
  final Map<String, String> answers;
  final EvaluationTier tier;
  final DateTime updatedAt;

  /// 这份草稿的最近一次计算结果；旧版草稿没有该字段。
  final double? totalScore;

  Map<String, dynamic> toJson() {
    return {
      'answers': answers,
      'tier': tier.name,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
      if (totalScore != null) 'totalScore': totalScore,
    };
  }

  factory EvaluationDraft.fromJson(String taskId, Map<String, dynamic> json) {
    final rawAnswers = json['answers'];
    final answers = <String, String>{};
    if (rawAnswers is Map) {
      for (final entry in rawAnswers.entries) {
        final key = entry.key?.toString() ?? '';
        final value = entry.value?.toString() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) answers[key] = value;
      }
    }
    final tier = EvaluationTier.fromName(json['tier']?.toString());
    final updatedAtValue = json['updatedAt'];
    final updatedAt = updatedAtValue is num
        ? DateTime.fromMillisecondsSinceEpoch(updatedAtValue.toInt())
        : DateTime.fromMillisecondsSinceEpoch(0);
    final rawTotalScore = json['totalScore'];
    final totalScore = rawTotalScore is num
        ? rawTotalScore.toDouble()
        : double.tryParse(rawTotalScore?.toString() ?? '');
    return EvaluationDraft(
      taskId: taskId,
      answers: answers,
      tier: tier ?? EvaluationTier.custom,
      updatedAt: updatedAt,
      totalScore: totalScore,
    );
  }
}

class EvaluationSubmitResult {
  const EvaluationSubmitResult({
    required this.success,
    required this.message,
    required this.finalSubmit,
  });

  final bool success;
  final String message;
  final bool finalSubmit;
}

class EvaluationException implements Exception {
  const EvaluationException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum EvaluationBatchResultStatus {
  saved,
  saveFailed,
  verified,
  unverified,
  submitFailed,
}

/// 一键评教里单门课程的保存 / 提交结果。
class EvaluationBatchResultItem {
  const EvaluationBatchResultItem({
    required this.taskId,
    required this.categoryLabel,
    required this.courseName,
    required this.teacherName,
    required this.tier,
    required this.status,
    this.score,
    this.message,
  });

  final String taskId;
  final String categoryLabel;
  final String courseName;
  final String teacherName;
  final EvaluationTier tier;
  final EvaluationBatchResultStatus status;
  final double? score;
  final String? message;

  String get title => courseName.trim().isEmpty ? '未命名课程' : courseName.trim();

  EvaluationBatchResultItem copyWith({
    EvaluationBatchResultStatus? status,
    double? score,
    String? message,
  }) {
    return EvaluationBatchResultItem(
      taskId: taskId,
      categoryLabel: categoryLabel,
      courseName: courseName,
      teacherName: teacherName,
      tier: tier,
      status: status ?? this.status,
      score: score ?? this.score,
      message: message ?? this.message,
    );
  }
}

/// 批量操作中的单门课程实时回显（进度遮罩里逐条出现）。
class EvaluationBatchProgressEntry {
  const EvaluationBatchProgressEntry({
    required this.title,
    required this.status,
    required this.success,
  });

  final String title;
  final String status;
  final bool success;
}

class EvaluationScoreBucket {
  const EvaluationScoreBucket({required this.label, required this.count});

  final String label;
  final int count;
}

/// 由“高 / 中 / 低”生成完整作答。
///
/// 生成后的结果始终会再做一次“不能全部同列”的修正：选项数减少时先夹取到
/// 有效范围；若仍有超过一题且全部落在同一列，就调整最后一题。预设只生成
/// 答案，保存与提交仍由用户显式触发。
Map<String, String> prefillEvaluationAnswers(
  EvaluationForm form,
  EvaluationTier tier,
) {
  if (tier == EvaluationTier.custom) {
    throw ArgumentError.value(tier, 'tier', '自定义档位不生成预填答案');
  }
  final answers = <String, String>{};
  final selectedIndices = <int>[];
  for (final question in form.questions) {
    if (question.options.isEmpty) {
      selectedIndices.add(-1);
      continue;
    }
    var target = 0;
    switch (tier) {
      case EvaluationTier.high:
        for (var i = 1; i < question.options.length; i++) {
          if (question.options[i].score > question.options[target].score) {
            target = i;
          }
        }
      case EvaluationTier.medium:
        target = (question.options.length - 1) ~/ 2;
      case EvaluationTier.low:
        for (var i = 1; i < question.options.length; i++) {
          if (question.options[i].score <= question.options[target].score) {
            target = i;
          }
        }
      case EvaluationTier.custom:
        throw StateError('unreachable');
    }
    selectedIndices.add(target);
    answers[question.key] = question.options[target].value;
  }

  // 教务不允许所有题目都落在同一个选项列。只有发生全同列时，才调整一题：
  // 高 / 低优先选分数损失或增加最少、且离原选项最近的替代项；中都选“中档”，
  // 冲突时优先换到最接近中档、分值变化最小的题目。
  final validIndices = selectedIndices.where((index) => index >= 0).toSet();
  if (selectedIndices.length > 1 && validIndices.length == 1) {
    final uniform = validIndices.first;
    var bestQuestion = -1;
    var bestOption = -1;
    var bestCost = double.infinity;
    var bestIndexDistance = 1 << 30;
    var bestCandidateScore = double.negativeInfinity;

    // 从后往前扫，分数与距离完全相同时修改最后一题。
    for (var i = form.questions.length - 1; i >= 0; i--) {
      final question = form.questions[i];
      if (question.options.length <= 1 || selectedIndices[i] < 0) continue;
      final current = question.options[uniform];
      for (var j = 0; j < question.options.length; j++) {
        if (j == uniform) continue;
        final option = question.options[j];
        final double cost;
        switch (tier) {
          case EvaluationTier.high:
            cost = current.score - option.score;
          case EvaluationTier.low:
            cost = option.score - current.score;
          case EvaluationTier.medium:
            cost = (option.score - current.score).abs();
          case EvaluationTier.custom:
            throw StateError('unreachable');
        }
        final distance = (j - uniform).abs();
        final better =
            cost < bestCost ||
            (cost == bestCost && distance < bestIndexDistance) ||
            (cost == bestCost &&
                distance == bestIndexDistance &&
                option.score > bestCandidateScore);
        if (!better) continue;
        bestQuestion = i;
        bestOption = j;
        bestCost = cost;
        bestIndexDistance = distance;
        bestCandidateScore = option.score;
      }
    }
    if (bestQuestion >= 0 && bestOption >= 0) {
      answers[form.questions[bestQuestion].key] =
          form.questions[bestQuestion].options[bestOption].value;
    }
  }
  return answers;
}

bool isEvaluationComplete(EvaluationForm form, Map<String, String> answers) {
  return form.questions.every(
    (question) => question.selectedIndex(answers[question.key]) != null,
  );
}

bool isEvaluationUniform(EvaluationForm form, Map<String, String> answers) {
  final indices = <int>{};
  for (final question in form.questions) {
    final index = question.selectedIndex(answers[question.key]);
    if (index == null) return false;
    indices.add(index);
  }
  return indices.isNotEmpty && indices.length == 1;
}

String? evaluationValidationMessage(
  EvaluationForm form,
  Map<String, String> answers,
) {
  final missing = form.questions
      .where(
        (question) => question.selectedIndex(answers[question.key]) == null,
      )
      .length;
  if (missing > 0) return '还有 $missing 题未选';
  if (isEvaluationUniform(form, answers)) return '至少调整 1 题';
  return null;
}

int evaluationAnsweredCount(EvaluationForm form, Map<String, String> answers) {
  return form.questions
      .where(
        (question) => question.selectedIndex(answers[question.key]) != null,
      )
      .length;
}

double evaluationTotalScore(EvaluationForm form, Map<String, String> answers) {
  var total = 0.0;
  for (final question in form.questions) {
    final index = question.selectedIndex(answers[question.key]);
    if (index != null) total += question.options[index].score;
  }
  return total;
}

/// 预览用“评价总分”：保留一位小数，整数省略 `.0`。
String formatEvaluationScore(double value) {
  final fixed = value.toStringAsFixed(1);
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

/// 五档分布按选项列统计，标签取第一道计分题的选项文本。
///
/// “你估计这门课程分数”这类零分题的选项文本不进入分布标签，避免把
/// “85分以上”等自估区间拆成新的语义；它的选择仍然按所在列计数。
List<EvaluationScoreBucket> evaluationDistribution(
  EvaluationForm form,
  Map<String, String> answers,
) {
  if (form.questions.isEmpty) return const [];
  EvaluationQuestion? labelQuestion;
  for (final question in form.questions) {
    if (question.maxScore > 0 && question.options.isNotEmpty) {
      labelQuestion = question;
      break;
    }
  }
  labelQuestion ??= form.questions.first;
  final labels = [for (final option in labelQuestion.options) option.label];
  final counts = List<int>.filled(labels.length, 0);
  for (final question in form.questions) {
    final index = question.selectedIndex(answers[question.key]);
    if (index != null && index < counts.length) counts[index] += 1;
  }
  return [
    for (var i = 0; i < labels.length; i++)
      EvaluationScoreBucket(label: labels[i], count: counts[i]),
  ];
}
