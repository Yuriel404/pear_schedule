import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../models/semester_date_catalog.dart';
import '../models/semester_sync_plan.dart';
import 'semester_sync_dialog.dart';

/// 开学日期同步的整条交互流程。
///
/// 触发场景分两级：
/// - **用户主动**（[manual] = true）：设置页点「同步开学日期」、切换学期。
///   强制重拉云端校历并**强制重审**——绕过「已决定过」与「本地为手动设置」
///   两类抑制，只要参考日期与本地不同就弹窗；无论结果如何都有可见反馈。
/// - **自动**（[manual] = false）：进入页面后的启动补同步。本地未设置时
///   弹窗帮忙带上当前学期的日期；本地是学生手动设置的 → 完全静默；
///   拉不到数据 → 静默，与公告 / 更新同一套契约。
///
/// **提示不依赖调用方页面存活**：等待网络期间发起页面可能被销毁——典型如
/// 切换学期成功后 RootPage 自动跳到课表页、整个登录面板被销毁重建。因此
/// 这里在第一时间取好全局 [ScaffoldMessenger] 与依赖注入对象，后续的提示
/// 不再使用 context；[context] 只在弹确认对话框（必须挂在活页面上）时用。
Future<void> syncSemesterStartDate(
  BuildContext context, {
  required String semester,
  bool manual = false,
  AppDependencies? dependencies,
}) async {
  final deps = dependencies ?? AppScope.maybeOf(context);
  if (deps == null) return;
  final viewModel = deps.semesterSync;
  // ScaffoldMessenger 挂在 MaterialApp 上，与单个页面是否销毁无关；
  // 先取好，后面哪怕 context 已失效也照样能弹。
  final messenger = ScaffoldMessenger.maybeOf(context);
  final term = semester.trim();

  void notify(String text) {
    if (messenger == null) return;
    // 不显式指定 behavior：弹出形态跟随主题里的 snackBarTheme
    // （设置 → 主题 → 提示条样式），这里写死会让该设置失效。
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
      );
    // 提示是否真的发出过，日志是唯一凭证（SnackBar 本身不写日志）：
    // 排查「同步了但没提示」时，看这里就知道断在哪一环。
    deps.diagnostics.addAction('开学日期提示', detail: text);
  }

  if (term.isEmpty) {
    if (manual) {
      notify('尚未获取到当前学期，暂时无法同步开学日期。');
    }
    return;
  }

  SemesterSyncPlan? plan;
  try {
    plan = await viewModel.evaluate(
      term,
      forceRefresh: manual,
      forceReview: manual,
    );
  } catch (_) {
    // 同步是"有就用、没有就算了"的旁路能力：任何异常都不该打断用户操作。
    plan = null;
  }

  if (plan == null) {
    if (manual) {
      // 不用打扰的原因有很多种：要说清楚是哪一种，
      // 不能一律说成"没有获取到云端校历"。
      notify(viewModel.explainQuiet(term));
    } else {
      // 登录进来的自动补同步走到这里 = 参考数据与本地一致（或已决定过）：
      // 此时明确告诉用户「课表与开学日期已就绪」及来源，不再完全静默。
      // 同步开关关闭、或本地还没设开学日期（后者由 missing / 弹窗路径
      // 负责）时不弹，避免无意义的噪音。
      if (deps.semesterSync.enabled) {
        final date = deps.settings.semesterStartDate;
        if (date != null) {
          // 带上学期号与具体日期：光说「已读取课表与开学日期」用户不知道
          // 是哪一学期、哪一天，核对时还得再翻设置页。
          notify(
            '已读取 $term 学期课表和开学日期 ${formatSemesterDate(date)}'
            '（${deps.semesterSync.sourceLabel(term)}）',
          );
        }
      }
    }
    return;
  }

  deps.diagnostics.addAction(
    '开学日期同步',
    detail: '${plan.semester} · ${plan.kind.name}',
  );

  if (!plan.needsPrompt) {
    // 自动触发时"云端没拉到"保持静默（与公告、更新检查同一套契约）；
    // 手动点击是学生明确发起的操作，结果要回显。
    if (plan.kind == SemesterSyncKind.unavailable && !manual) return;
    notify(plan.message);
    return;
  }

  // 确认对话框必须挂在活页面上：页面已销毁时只能放弃弹窗，
  // 改用一句提示交代「有参考日期但没问成」，避免静默。
  if (!context.mounted) {
    notify('检测到 ${plan.semester} 的参考日期，'
        '可在「设置 → 学期开始日期」中查看或采用。');
    return;
  }
  final choice = await showSemesterSyncDialog(context, plan);
  if (choice == null) return;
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

  final message = viewModel.message;
  viewModel.clearMessage();
  if (message != null) notify(message);
}
