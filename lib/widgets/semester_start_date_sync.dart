import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import 'app_toast.dart';
import '../models/semester_date_catalog.dart';
import '../models/semester_sync_plan.dart';
import 'semester_sync_dialog.dart';

/// 「课表与开学日期已就绪」自动提示的文案；不该展示时返回 null。
///
/// 自动路径（登录后的启动补同步）在「参考数据与本地一致」时用这条提示
/// 告诉用户课表与开学日期已就绪。三种情况不产出文案、也就不弹提示：
/// - 同步总开关关闭（整条同步都不工作，提示更无从谈起）；
/// - 用户关过这条提示（提示条上的「不再提醒」与设置页的「同步完成提示」
///   开关写的是同一个偏好 `SettingsRepository.showSyncReadyNotice`）；
/// - 本地没有开学日期（说不清具体日期，且该场景由 missing / 弹窗路径负责）。
///
/// 独立成函数是为了让单测能直接覆盖「关闭后不再展示」这条约定，
/// 不必搭起整个 AppDependencies（见 `test/widgets/semester_start_date_sync_test.dart`）。
String? syncReadyNoticeText({
  required bool syncEnabled,
  required bool noticeEnabled,
  required String semester,
  required DateTime? startDate,
  required String sourceLabel,
}) {
  if (!syncEnabled || !noticeEnabled || startDate == null) return null;
  // 带上学期号与具体日期：光说「已读取课表与开学日期」用户不知道是哪一学期、
  // 哪一天，核对时还得再翻设置页。
  return '已读取 $semester 学期课表和开学日期 ${formatSemesterDate(startDate)}'
      '（$sourceLabel）';
}

/// 「三个来源都没有开学日期」这条提示是否该弹出。
///
/// 自动路径（登录后的启动补同步）受用户开关控制——点过「不再提示」就不再打扰；
/// 手动路径（设置页点「同步开学日期」、切换学期）是用户明确发起的操作，
/// 无论开关如何都要给回显，否则点下去像没反应。
///
/// 独立成函数是为了让单测能直接钉住这条约定：这个判断此前被改写成
/// `manual ? null : ...`，把按钮从手动路径上摘掉了。
@visibleForTesting
bool shouldShowMissingNotice({
  required bool manual,
  required bool noticeEnabled,
}) => manual || noticeEnabled;

/// 构造这条流程里的提示条。
///
/// **必须显式写 `persist: false`**：Flutter 3.4x 起 `SnackBar.persist` 的默认值
/// 是 `action != null`（见 SDK 的 `snack_bar.dart`），带按钮的提示条因此**永不自动
/// 消失**，会一直挂在屏幕底部，直到用户点按钮或手动划走。这些提示条都是旁路通知
/// （已经写进诊断日志），不该占着屏幕，停留时间到了就走。
///
/// 抽成函数是为了让单测能直接断言这条约定，不必搭起整个 AppDependencies。
@visibleForTesting
SnackBar buildSyncNoticeSnackBar({
  required String text,
  Duration duration = const Duration(seconds: 3),
  SnackBarAction? action,
}) {
  return SnackBar(
    content: Text(text),
    duration: duration,
    action: action,
    persist: false,
  );
}

/// 开学日期同步的整条交互流程。
///
/// 触发场景分两级：
/// - **用户主动**（[manual] = true）：设置页点「同步开学日期」、切换学期。
///   强制重拉云端校历并**强制重审**——绕过「已决定过」与「本地为手动设置」
///   两类抑制，只要参考日期与本地不同就弹窗；无论结果如何都有可见反馈。
/// - **自动**（[manual] = false）：进入页面后的启动补同步。本地未设置时
///   若明了各来源一致，自动采用智慧理工教学周历日期；否则弹窗帮忙带上
///   当前学期的日期。本地是学生手动设置的 → 完全静默；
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

  /// [action] 非空时把按钮挂到提示条右侧，并把停留时间放长——3 秒来不及
  /// 看清并点中按钮。
  void notify(String text, {SnackBarAction? action}) {
    if (messenger == null) return;
    // 不显式指定 behavior：弹出形态跟随主题里的 snackBarTheme
    // （设置 → 主题 → 提示条样式），这里写死会让该设置失效。
    AppToast.showBarOn(
      messenger,
      buildSyncNoticeSnackBar(
        text: text,
        duration: Duration(seconds: action == null ? 3 : 5),
        action: action,
      ),
    );
    // 提示是否真的发出过，日志是唯一凭证（SnackBar 本身不写日志）：
    // 排查「同步了但没提示」时，看这里就知道断在哪一环。
    deps.diagnostics.addAction('开学日期提示', detail: text);
  }

  /// 「不再提醒」按钮：持久化关闭「已读取课表与开学日期」这条提示。
  ///
  /// 只给自动路径的「已读取」提示用：手动路径（设置页点「同步开学日期」、
  /// 切换学期）是用户明确发起的操作，结果必须回显，不提供关掉提示的入口。
  SnackBarAction readyNoticeDisableAction() {
    return SnackBarAction(
      label: '不再提醒',
      onPressed: () {
        unawaited(deps.settings.setShowSyncReadyNotice(false));
        deps.diagnostics.addAction('关闭同步完成提示', detail: '用户在提示条上点「不再提醒」');
        // 光消失用户不知道发生了什么、也不知道去哪恢复：
        // 给一条可见回执，把重新开启的入口写清楚。
        notify('已关闭该提示，可在「设置 → 同步完成提示」中重新开启。');
      },
    );
  }

  /// 「不再提示」按钮：持久化关闭「三个来源都没有开学日期」这条提示。
  SnackBarAction missingNoticeDisableAction() {
    return SnackBarAction(
      label: '不再提示',
      onPressed: () {
        unawaited(deps.settings.setShowSemesterDateMissingNotice(false));
        deps.diagnostics.addAction('关闭开学日期缺失提示', detail: '用户在提示条上点「不再提示」');
        notify('已关闭该提示，可在「设置 → 开学日期缺失提示」中重新开启。');
      },
    );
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
    // 自动采用智慧理工日期时 evaluate 不返回计划，但会留下「已将…设为…」
    // 的结果文案；必须先消费它，否则 manual 分支会误报「一致，无需更新」。
    final autoMessage = viewModel.message;
    if (autoMessage != null) {
      viewModel.clearMessage();
    }
    if (manual) {
      // 不用打扰的原因有很多种：要说清楚是哪一种，
      // 不能一律说成"没有获取到云端校历"。
      notify(autoMessage ?? viewModel.explainQuiet(term));
    } else {
      // 登录进来的自动补同步走到这里 = 参考数据与本地一致（或已决定过）：
      // 此时明确告诉用户「课表与开学日期已就绪」及来源，不再完全静默。
      // 是否展示与文案都由 [syncReadyNoticeText] 决定：用户关过提示
      // （提示条上的「不再提醒」）、同步开关关闭、或本地还没设开学日期
      // （后者由 missing / 弹窗路径负责）时不弹，避免无意义的噪音。
      final text = syncReadyNoticeText(
        syncEnabled: deps.semesterSync.enabled,
        noticeEnabled: deps.settings.showSyncReadyNotice,
        semester: term,
        startDate: deps.settings.semesterStartDate,
        sourceLabel: deps.semesterSync.sourceLabel(term),
      );
      if (text != null) notify(text, action: readyNoticeDisableAction());
    }
    return;
  }

  deps.diagnostics.addAction(
    '开学日期同步',
    detail: '${plan.semester}  ${plan.kind.name}',
  );

  if (!plan.needsPrompt) {
    // 自动触发时"云端没拉到"保持静默（与公告、更新检查同一套契约）；
    // 手动点击是学生明确发起的操作，结果要回显。
    if (plan.kind == SemesterSyncKind.unavailable && !manual) return;
    if (plan.kind == SemesterSyncKind.missing) {
      // 「三个来源都没有这个学期」每次登录 / 启动都会命中，是最容易变成
      // 噪音的一条：自动路径尊重开关，手动路径始终回显。
      if (!shouldShowMissingNotice(
        manual: manual,
        noticeEnabled: deps.settings.showSemesterDateMissingNotice,
      )) {
        return;
      }
      // 两条路径都挂按钮：同一个文案在手动路径上反复出现时，
      // 用户不该因为「这次是手点的」就没有关掉它的入口。
      notify(plan.message, action: missingNoticeDisableAction());
      return;
    }
    notify(plan.message);
    return;
  }

  // 确认对话框必须挂在活页面上：页面已销毁时只能放弃弹窗，
  // 改用一句提示交代「有参考日期但没问成」，避免静默。
  if (!context.mounted) {
    notify(
      '检测到 ${plan.semester} 的参考日期，'
      '可在「设置 → 学期开始日期」中查看或采用。',
    );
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
    case SemesterSyncChoice.useEhall2:
      await viewModel.useEhall2Date(plan);
    case SemesterSyncChoice.keepLocal:
      await viewModel.keepLocalDate(plan);
    case SemesterSyncChoice.postpone:
      await viewModel.postpone(plan);
  }

  final message = viewModel.message;
  viewModel.clearMessage();
  if (message != null) notify(message);
}
