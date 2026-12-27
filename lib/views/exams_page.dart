import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../data/exam_score_disclaimer.dart';
import '../viewmodels/exams_view_model.dart';
import '../widgets/app_page_body.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/course_code_link.dart';
import '../models/exam_entry.dart';
import '../services/external_link_service.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/data_disclaimer_gate.dart';
import '../widgets/exam_editor_dialog.dart';
import '../widgets/list_skeleton.dart';

/// 研究生院官网「通知公告」列表。研究生部分考试（如综合英语）只在官网通知与
/// 签到单里发布，门户「学期考试信息查询」并不收录，考试页要给出直达入口。
const String _graduateOfficialNoticeUrl =
    'https://gs.njust.edu.cn/tzgg/list.htm';

class ExamsPage extends StatefulWidget {
  const ExamsPage({super.key});
  @override
  State<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends State<ExamsPage> {
  late final ExamsViewModel viewModel = AppScope.of(context).exams;

  /// 「考试信息」免责声明是否已不再提示。
  static const _disclaimerKey = 'exams_disclaimer_accepted_v1';

  @override
  void initState() {
    super.initState();
    // 首帧之后再推路由：initState 期间 Navigator 还没就绪。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        maybeShowDataDisclaimer(
          context,
          storageKey: _disclaimerKey,
          title: examsDisclaimerTitle,
          content: examsDisclaimerText,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final now = DateTime.now();
        final exams = viewModel.sortedExamsAt(now);
        final hasCachedExams = !viewModel.isLoggedIn && viewModel.hasExamsCache;

        return Scaffold(
          appBar: AppBar(
            title: Text(hasCachedExams ? '考试安排（缓存）' : '考试安排'),
            backgroundColor: Colors.transparent,
            actions: [
              if (AppRefreshView.showExplicitRefreshAction)
                IconButton(
                  tooltip: '刷新',
                  onPressed: viewModel.isLoading
                      ? null
                      : () => unawaited(_refresh()),
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          body: AppPageBody(
            maxWidth: 820,
            child: AppRefreshView(
              onRefresh: _refresh,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  16 + bottomSafePadding(context),
                ),
                child: _buildBody(context, exams: exams, now: now),
              ),
            ),
          ),
          // 自建考试不依赖教务登录：没连教务也能记补考、竞赛。
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('新增考试'),
          ),
        );
      },
    );
  }

  Future<void> _refresh() async {
    final session = AppScope.of(context).session;
    await viewModel.refresh();
    if (!mounted) return;
    final error = session.error;
    if (error != null) {
      AppToast.show(context, '刷新失败：$error', error: true);
    }
  }

  /// 打开研究生院官网通知公告列表：研究生部分考试只在该处发布。
  Future<void> _openGraduateOfficial() async {
    final uri = Uri.tryParse(_graduateOfficialNoticeUrl);
    if (uri == null) {
      return;
    }
    var opened = false;
    try {
      opened = await ExternalLinkService().open(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      AppToast.show(context, '没有可用的浏览器打开这个链接', error: true);
    }
  }

  Future<void> _openEditor([ExamEntry? initial]) async {
    final result = await ExamEditorDialog.show(context, initial: initial);
    if (result == null) return;
    if (initial != null && !initial.isCustom) {
      // 教务考试：原值不动，只保存用户改过的时间/地点/座位号与备注，
      // 下次同步仍能按原记录匹配并保留。
      await viewModel.saveExamOverride(result);
    } else {
      await viewModel.saveCustomExam(result);
    }
  }

  Future<void> _confirmDelete(ExamEntry exam) async {
    final ok = await showAppDialog<bool>(
      context: context,
      icon: Icons.delete_outline_rounded,
      iconColor: Theme.of(context).colorScheme.error,
      title: '删除这场考试？',
      content: Text('「${exam.title}」将从本机移除。'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '删除',
          variant: AppDialogActionVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (ok == true) {
      await viewModel.deleteCustomExam(exam.id);
    }
  }

  /// 清除手动修改。备注是用户自己写的，不在清除范围内。
  Future<void> _restoreExamAutoValues(ExamEntry exam) async {
    final ok = await showAppDialog<bool>(
      context: context,
      icon: Icons.restore_rounded,
      title: '恢复教务值？',
      content: const Text('你手动改过的时间、地点、座位号会被清空，备注会保留。'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '恢复',
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (ok == true) {
      await viewModel.restoreExamAutoValues(exam);
    }
  }

  /// 打开考试通知原文或签到单。链接来自考试信息服务，只接受 http(s)。
  Future<void> _openExamLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return;
    }
    var opened = false;
    try {
      opened = await ExternalLinkService().open(uri);
    } catch (_) {
      // 没有浏览器/平台调用失败：按「打不开」提示，不让页面抛异常。
      opened = false;
    }
    if (!opened && mounted) {
      AppToast.show(context, '没有可用的浏览器打开这个链接', error: true);
    }
  }

  Widget _buildBody(
    BuildContext context, {
    required List<ExamEntry> exams,
    required DateTime now,
  }) {
    if (!viewModel.isLoggedIn && exams.isEmpty) {
      return const AppEmptyState(
        icon: Icons.fact_check_outlined,
        title: '尚未登录',
        message: '先在个人页连接教务系统，再进入考试安排。',
        scrollable: true,
      );
    }

    if (viewModel.isLoading && exams.isEmpty) {
      return const ListSkeleton(itemCount: 4);
    }

    if (exams.isEmpty) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          if (viewModel.isGraduateAccount) ...[
            _GraduateOfficialBanner(onOpenOfficial: _openGraduateOfficial),
            const SizedBox(height: 18),
          ],
          AppEmptyState(
            icon: Icons.fact_check_outlined,
            title: '暂无考试安排',
            message: '${viewModel.semesterName ?? '当前学期'} 暂时没有可展示的考试记录。',
            scrollable: false,
          ),
        ],
      );
    }

    final nearest = _nearestUpcoming(exams, now);
    final nearestDays = nearest == null
        ? null
        : _daysUntil(exam: nearest, now: now);
    return ListView(
      // 底部多留一截：右下角的「新增考试」是悬浮按钮，不留白时最后一张卡
      // 会被它压住——用户能滚动，但滚到底也看不全，等于永远少一条。
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        if (viewModel.isGraduateAccount) ...[
          _GraduateOfficialBanner(onOpenOfficial: _openGraduateOfficial),
          const SizedBox(height: 18),
        ],
        if (!viewModel.isLoggedIn)
          Container(
            margin: const EdgeInsets.only(bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '当前展示的为本地缓存考试安排',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow(context),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.fact_check_outlined,
                  color: AppColors.accentDeep(context),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      viewModel.semesterName ?? '当前学期',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${exams.length} 场考试',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (nearest != null && nearestDays != null) ...[
                const SizedBox(width: 12),
                // 窄屏上整块收进剩余宽度，不让学期名被挤成省略号之外。
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _ExamCountdown(days: nearestDays),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (final exam in exams)
          Padding(
            // 间距要压过卡片阴影（下移 10 + 模糊 18）：14 时阴影会盖到下一张
            // 卡片顶边，看起来像两张卡叠在一起。
            padding: const EdgeInsets.only(bottom: 20),
            child: _ExamCard(
              exam: exam,
              teacher: viewModel.teacherOf(exam),
              isPast: exam.isPast(now),
              onEdit: () => _openEditor(exam),
              onDelete: exam.isCustom ? () => _confirmDelete(exam) : null,
              onRestore: !exam.isCustom && exam.isEdited
                  ? () => _restoreExamAutoValues(exam)
                  : null,
              onOpenNotice: exam.noticeUrl.isNotEmpty
                  ? () => _openExamLink(exam.noticeUrl)
                  : null,
              onOpenSource: exam.sourceUrl.isNotEmpty
                  ? () => _openExamLink(exam.sourceUrl)
                  : null,
            ),
          ),
      ],
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.exam,
    required this.onEdit,
    this.teacher,
    this.isPast = false,
    this.onDelete,
    this.onRestore,
    this.onOpenNotice,
    this.onOpenSource,
  });

  final ExamEntry exam;

  /// 从课表对照表查到的任课教师；查不到时为 null，不占一行。
  final String? teacher;

  /// 已经考完的历史考试：标题用次要色并标出「已结束」；
  /// 座位号、教室等关键信息仍保持正常对比度。
  final bool isPast;

  /// 所有考试都能编辑：自建考试改自身字段，教务考试改覆盖值。
  final VoidCallback onEdit;

  /// 删除只对自建考试开放；教务考试不提供删除。
  final VoidCallback? onDelete;

  /// 只有手动改过教务值时才给「恢复教务值」。
  final VoidCallback? onRestore;

  /// 考试信息服务的通知原文与签到单地址；没有命中时不显示。
  final VoidCallback? onOpenNotice;
  final VoidCallback? onOpenSource;

  bool get _hasSeat => exam.displaySeatNumber.isNotEmpty;
  bool get _hasRoom => exam.displayExamRoom.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final titleColor = isPast
        ? AppColors.textSecondary(context)
        : AppColors.textPrimary(context);
    final timeLabel = _examTimeLabel(exam);
    final countdownDays = _daysUntil(
      exam: exam,
      now: DateTime.now(),
      isPast: isPast,
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            exam.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                        ),
                        if (isPast) ...[
                          const SizedBox(width: 8),
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: _ExamPastBadge(),
                          ),
                        ] else if (countdownDays != null) ...[
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: _ExamCountdownBadge(days: countdownDays),
                          ),
                        ],
                      ],
                    ),
                    if (exam.courseCode.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      CourseCodeLink(
                        courseCode: exam.courseCode,
                        courseName: exam.title,
                        color: isPast ? titleColor : null,
                      ),
                    ],
                    if (timeLabel.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        timeLabel,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                    if (teacher != null && teacher!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '任课教师',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              teacher!,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '更多',
                onSelected: (v) {
                  if (v == 'edit') onEdit();
                  if (v == 'notice') onOpenNotice?.call();
                  if (v == 'source') onOpenSource?.call();
                  if (v == 'restore') onRestore?.call();
                  if (v == 'delete') onDelete?.call();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('编辑')),
                  if (onOpenNotice != null)
                    const PopupMenuItem(value: 'notice', child: Text('查看原文')),
                  if (onOpenSource != null)
                    const PopupMenuItem(value: 'source', child: Text('下载座位表')),
                  if (onRestore != null)
                    const PopupMenuItem(value: 'restore', child: Text('恢复教务值')),
                  if (onDelete != null)
                    const PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ],
          ),
          if (exam.isEdited) ...[
            const SizedBox(height: 8),
            _ExamEditedFlag(divergentFields: exam.divergentFields),
          ],
          if (_hasSeat || _hasRoom) ...[
            const SizedBox(height: 14),
            Container(height: 1, color: AppColors.divider(context)),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_hasSeat && _hasRoom) ...[
                  // 座位号按内容宽度，教室吃掉剩余；两侧平分时座位号只用
                  // 几十像素却占掉半行，教室稍长就出省略号。
                  _ExamMetric(
                    value: exam.displaySeatNumber,
                    label: '座位号',
                    fontSize: 30,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _ExamMetric(
                      value: exam.displayExamRoom,
                      label: '教室',
                      fontSize: 17,
                      alignEnd: true,
                    ),
                  ),
                ] else if (_hasSeat)
                  _ExamMetric(
                    value: exam.displaySeatNumber,
                    label: '座位号',
                    fontSize: 30,
                  )
                else
                  _ExamMetric(
                    value: exam.displayExamRoom,
                    label: '教室',
                    fontSize: 17,
                  ),
              ],
            ),
          ],
          if (exam.hasNote) ...[
            const SizedBox(height: 10),
            Text(
              exam.note,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 「2026-12-13 周日 08:25~10:25」。
///
/// 星期由 [ExamEntry.weekdayLabel] 按日期在本地推算，不依赖教务返回。
String _examTimeLabel(ExamEntry exam) {
  final time = exam.displayExamTime.trim();
  final weekday = exam.weekdayLabel;
  if (time.isEmpty) {
    return weekday;
  }
  if (weekday.isEmpty) {
    return time;
  }
  final match = RegExp(r'^(\d{4}-\d{1,2}-\d{1,2})\s*(.*)$').firstMatch(time);
  if (match == null) {
    return '$time $weekday';
  }
  final date = match.group(1)!;
  final rest = (match.group(2) ?? '').trim();
  return rest.isEmpty ? '$date $weekday' : '$date $weekday $rest';
}

/// 考试卡片上的重点指标：座位号与教室。
///
/// 无论考试是否结束都保持强调色与粗体：已结束不等于作废，
/// 回查考场和座位时仍要清晰可读。
class _ExamMetric extends StatelessWidget {
  const _ExamMetric({
    required this.value,
    required this.label,
    required this.fontSize,
    this.alignEnd = false,
  });

  final String value;
  final String label;
  final double fontSize;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: AppColors.accentDeep(context),
            height: 1.1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }
}

/// 距离开考还有几天：按自然日算，今天开考就是「还有 0 天」。
///
/// 时间解析不出来时返回 null，界面不显示倒计时——宁可少一个数字，
/// 也不要给用户一个猜出来的天数。
int? _daysUntil({
  required ExamEntry exam,
  required DateTime now,
  bool isPast = false,
}) {
  if (isPast) {
    return null;
  }
  final start = exam.timeRange?.start;
  if (start == null) {
    return null;
  }
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(start.year, start.month, start.day);
  final days = day.difference(today).inDays;
  return days < 0 ? null : days;
}

/// 最近一场还没考完的考试。列表已按时间排好，取第一个还能考的即可。
ExamEntry? _nearestUpcoming(List<ExamEntry> exams, DateTime now) {
  for (final exam in exams) {
    if (exam.isUpcoming(now)) {
      return exam;
    }
  }
  return null;
}

/// 页面顶部汇总卡右侧的倒计时：数字大、单位小，一眼看到「还有 x 天」。
class _ExamCountdown extends StatelessWidget {
  const _ExamCountdown({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    // 外层是「还有 N 天」的整句语义，读屏一次读完整；
    // 数字与单位都用 FittedBox 收进可用宽度，窄屏不给这一行留出溢出。
    final numberStyle = AppType.number.copyWith(
      fontSize: 30,
      height: 1.05,
      color: AppColors.accentDeep(context),
    );
    final unitStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.accentDeep(context),
    );
    return Semantics(
      label: '还有 $days 天',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '还有',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
              const SizedBox(width: 4),
              Text('$days', maxLines: 1, style: numberStyle),
              const SizedBox(width: 3),
              Text('天', style: unitStyle),
            ],
          ),
        ],
      ),
    );
  }
}

/// 考试卡片标题右侧的倒计时小标签，与「已结束」标签同一位置。
class _ExamCountdownBadge extends StatelessWidget {
  const _ExamCountdownBadge({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '还有 $days 天',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1.2,
          color: AppColors.accentDeep(context),
        ),
      ),
    );
  }
}

/// 「已结束」小标签：替代标题划线，明确表示这场考试已经考完而非取消。
class _ExamPastBadge extends StatelessWidget {
  const _ExamPastBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '已结束',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          height: 1.2,
          color: AppColors.textSecondary(context),
        ),
      ),
    );
  }
}

/// 教务考试被手动改过的标记。
///
/// 与教务最新值不一致时换成错误色并列出冲突字段：教务改期或换考场后，
/// 用户上次手动改的内容和学校最新发布的不一致，必须让他看见。
class _ExamEditedFlag extends StatelessWidget {
  const _ExamEditedFlag({required this.divergentFields});

  final List<String> divergentFields;

  @override
  Widget build(BuildContext context) {
    final diverged = divergentFields.isNotEmpty;
    final color = diverged
        ? Theme.of(context).colorScheme.error
        : AppColors.accentDeep(context);
    final text = diverged ? '已修改，与教务不一致：${divergentFields.join('、')}' : '已修改';
    return Row(
      children: [
        Icon(
          diverged ? Icons.warning_amber_rounded : Icons.edit_outlined,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.35,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// 研究生考试页的特别提示：部分考试只在研究生院官网通知与签到单里发布。
///
/// 研究生门户的「学期考试信息查询」只收录统一排考的课程，像综合英语这类
/// 由研究生院官网另行发通知的考试不在其中；这里给出特别提示与官网直达入口。
class _GraduateOfficialBanner extends StatelessWidget {
  const _GraduateOfficialBanner({required this.onOpenOfficial});

  final VoidCallback onOpenOfficial;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: AppColors.accentDeep(context),
              ),
              const SizedBox(width: 6),
              Text(
                '特别提示',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentDeep(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '研究生部分考试（如综合英语）只在研究生院官网通知与签到单中发布，'
            '请以研究生院官网通知为准。',
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: onOpenOfficial,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('查看官网'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
