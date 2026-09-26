import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../models/semester_sync_plan.dart';
import 'semester_sync_dialog.dart';

/// 开学日期同步的整条交互流程。
///
/// 自动触发（切换学期）与手动触发（设置页按钮）走的是同一段代码，
/// 差别只有一个 [manual]：手动点击时强制重拉云端校历，而且拿不到数据时
/// 也要明确回一句（用户点了按钮，理应知道结果）。
Future<void> syncSemesterStartDate(
  BuildContext context, {
  required String semester,
  bool manual = false,
}) async {
  final dependencies = AppScope.maybeOf(context);
  if (dependencies == null) return;
  final viewModel = dependencies.semesterSync;
  final term = semester.trim();

  if (term.isEmpty) {
    if (manual) {
      _notify(context, '尚未获取到当前学期，暂时无法同步开学日期。');
    }
    return;
  }

  SemesterSyncPlan? plan;
  try {
    plan = await viewModel.evaluate(term, forceRefresh: manual);
  } catch (_) {
    // 同步是"有就用、没有就算了"的旁路能力：任何异常都不该打断用户操作。
    plan = null;
  }
  if (!context.mounted) return;

  if (plan == null) {
    // 不用打扰的原因有很多种：要说清楚是哪一种，
    // 不能一律说成"没有获取到云端校历"。
    if (manual) _notify(context, viewModel.explainQuiet(term));
    return;
  }

  dependencies.diagnostics.addAction(
    '开学日期同步',
    detail: '${plan.semester} · ${plan.kind.name}',
  );

  if (!plan.needsPrompt) {
    // 自动触发时"云端没拉到"保持静默（与公告、更新检查同一套契约）；
    // 手动点击是学生明确发起的操作，结果要回显。
    if (plan.kind == SemesterSyncKind.unavailable && !manual) return;
    _notify(context, plan.message);
    return;
  }

  final choice = await showSemesterSyncDialog(context, plan);
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case SemesterSyncChoice.useReference:
      await viewModel.useReferenceDate(plan);
    case SemesterSyncChoice.useJwc:
      await viewModel.useJwcDate(plan);
    case SemesterSyncChoice.useCloud:
      await viewModel.useCloudDate(plan);
    case SemesterSyncChoice.keepLocal:
      await viewModel.keepLocalDate(plan);
    case SemesterSyncChoice.postpone:
      await viewModel.postpone(plan);
  }
  if (!context.mounted) return;

  final message = viewModel.message;
  viewModel.clearMessage();
  if (message != null) _notify(context, message);
}

void _notify(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
}
