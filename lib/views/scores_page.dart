import '../widgets/app_preference.dart';
import '../widgets/app_statistic.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_text.dart';
import '../widgets/app_disclosure.dart';
import '../widgets/app_messages.dart';
import '../widgets/app_menu.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../services/screenshot_watch.dart';
import '../viewmodels/scores_view_model.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import '../widgets/screenshot_privacy_hint.dart';
import 'score_report_page.dart';

class ScoresPage extends StatefulWidget {
  const ScoresPage({super.key});

  @override
  State<ScoresPage> createState() => _ScoresPageState();
}

class _ScoresPageState extends State<ScoresPage> {
  late final ScoresViewModel viewModel = AppScope.of(context).scores;

  bool _syncingTeachers = false;

  @override
  void initState() {
    super.initState();
    unawaited(ScreenshotWatch.instance.add(_handleScreenshot));
  }

  @override
  void dispose() {
    ScreenshotWatch.instance.remove(_handleScreenshot);
    super.dispose();
  }

  /// 截屏时提醒：这一页在最上层、且屏幕上确实有成绩才提示。
  ///
  /// 空列表（还没同步到 / 本学期没成绩）截图里没有分数，不必打扰。
  void _handleScreenshot() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final hasScores = viewModel.scores.isNotEmpty;
    final hasCet = viewModel.cetScore != null;
    debugPrint(
      '[screenshot] scores: current=$isCurrent scores=$hasScores cet=$hasCet',
    );
    if (!isCurrent) return;
    if (!hasScores && !hasCet) return;
    showScreenshotPrivacyHint(context);
  }

  /// 用户主动重新抓当前学期的课程教师：结果（条数 / 失败原因）用提示条回显。
  ///
  /// 不在这里触发历史学期的补齐——那是启动后的后台任务（每学期 5 秒间隔），
  /// 放前台会让人对着进度条干等。
  Future<void> _syncCourseTeachers() async {
    if (_syncingTeachers) return;
    final messenger = AppMessages.of(context);
    setState(() => _syncingTeachers = true);
    try {
      final result = await viewModel.refreshCourseTeachers();
      if (!mounted) return;
      messenger..show(result.message);
    } finally {
      if (mounted) setState(() => _syncingTeachers = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final groupedScores = viewModel.groupBySemester(
          viewModel.displayScores,
        );
        final semesters = groupedScores.keys.toList()
          ..sort(viewModel.compareSemesterDescending);
        final hasCachedScores =
            !viewModel.isLoggedIn && viewModel.hasScoresCache;

        return AppPage(
          title: hasCachedScores ? '成绩查询（缓存）' : '成绩查询',
          scrollable: true,
          actions: [
            // 同一门课的正考 / 补考 / 重修可以合并成一条，也可以原样列出。
            // 默认合并（只显示最高分），避免成绩页被多次记录撑散。
            MiuixTooltipBox(
              semanticLabel: '成绩显示方式',
              tooltip: (context, scope) =>
                  MiuixPlainTooltip(scope: scope, child: AppText('成绩显示方式')),
              child: AppMenu.icon(
                icon: const Icon(Icons.tune_rounded),
                items: [
                  for (final (value, label) in [
                    (false, '显示最高分'),
                    (true, '显示全部记录'),
                  ])
                    MiuixDropdownItem(
                      text: label,
                      selected: viewModel.showAllScoreRecords == value,
                      onClick: () => AppScope.of(
                        context,
                      ).settings.setShowAllScoreRecords(value),
                    ),
                ],
              ),
            ),
            // 教师对照表平时用本地缓存；这里给一个手动重抓的入口，
            // 用户主动操作必须回显结果（成功给条数、失败给原因）。
            Semantics(
              label: '重新同步课程教师',
              child: MiuixIconButton(
                onPressed: _syncingTeachers ? null : _syncCourseTeachers,
                child: const Icon(Icons.sync_rounded),
              ),
            ),
            Semantics(
              label: '生成成绩单图片',
              child: MiuixIconButton(
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute(builder: (_) => const ScoreReportPage()),
                ),
                child: const Icon(Icons.ios_share_rounded),
              ),
            ),
          ],
          content: (contentPadding) => _buildBody(
            context: context,
            padding:
                contentPadding + const EdgeInsets.only(top: 12, bottom: 16),
            semesters: semesters,
            groupedScores: groupedScores,
            globalStats: viewModel.buildStats(
              viewModel.displayScores,
              cetScore: viewModel.isGraduateAccount ? null : viewModel.cetScore,
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required EdgeInsets padding,
    required List<String> semesters,
    required Map<String, List<ScoreEntry>> groupedScores,
    required SemesterStats globalStats,
  }) {
    if (!viewModel.isLoggedIn && viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const AppEmptyState(
          icon: Icons.query_stats_rounded,
          title: '尚未登录',
          message: '先在登录页连接教务系统，再进入成绩查询。',
        ),
      );
    }

    if (viewModel.isLoading && viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const Center(child: MiuixCircularProgressIndicator()),
      );
    }

    if (viewModel.scores.isEmpty) {
      return Padding(
        padding: padding,
        child: const AppEmptyState(
          icon: Icons.query_stats_rounded,
          title: '暂无成绩数据',
          message: '当前没有可展示的成绩记录。',
        ),
      );
    }

    return ListView(
      padding: padding,
      children: [
        if (!viewModel.isLoggedIn) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: AppText(
              '当前展示的为本地缓存成绩数据',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.normal,
              ),
            ),
          ),
        ],
        if (!viewModel.isGraduateAccount) ...[
          _GlobalStatsPanel(
            stats: globalStats,
            cetScore: viewModel.cetScore,
            includeCetScore: viewModel.includeCetScore,
            onCetChanged: (value) {
              if (!mounted) {
                return;
              }
              setState(() {
                viewModel.includeCetScore = value;
              });
            },
          ),
          const SizedBox(height: 14),
        ],
        for (final semester in semesters)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: _SemesterSection(
              key: ValueKey(semester),
              initiallyExpanded: semester == semesters.first,
              semester: semester,
              entries: groupedScores[semester] ?? const <ScoreEntry>[],
              isSelected: viewModel.isSelected,
              onChanged: viewModel.setEntrySelected,
            ),
          ),
      ],
    );
  }
}

class _SemesterSection extends StatefulWidget {
  const _SemesterSection({
    super.key,
    required this.initiallyExpanded,
    required this.semester,
    required this.entries,
    required this.isSelected,
    required this.onChanged,
  });

  final bool initiallyExpanded;
  final String semester;
  final List<ScoreEntry> entries;
  final bool Function(ScoreEntry entry) isSelected;
  final void Function(ScoreEntry entry, bool selected) onChanged;

  @override
  State<_SemesterSection> createState() => _SemesterSectionState();
}

class _SemesterSectionState extends State<_SemesterSection> {
  late final ScoresViewModel viewModel = AppScope.of(context).scores;

  bool _statsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final isGraduateAccount = viewModel.isGraduateAccount;
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final dividerColor = AppColors.divider(context);
    final stats = viewModel.buildStats(widget.entries);
    return MiuixCard(
      child: AppDisclosure(
        headerPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        minHeight: 44,
        initiallyExpanded: widget.initiallyExpanded,
        title: AppText(
          widget.semester,
          style: AppTypography.sectionHeader.copyWith(color: textPrimary),
        ),
        subtitle: AppText(
          viewModel.showAllScoreRecords
              ? '${widget.entries.length} 条'
              : '${widget.entries.length} 门',
          style: AppTypography.footnote.copyWith(color: textSecondary),
        ),
        children: [
          if (!isGraduateAccount) ...[
            AppPreference(
              title: '成绩统计',
              insideMargin: const EdgeInsets.symmetric(vertical: 11),
              onClick: () => setState(() => _statsExpanded = !_statsExpanded),
              endActions: [
                AppText(
                  stats.averageScore == null
                      ? '--'
                      : '均分 ${stats.averageScore!.toStringAsFixed(2)}',
                  style: AppTypography.footnote.copyWith(color: textSecondary),
                ),
                const SizedBox(width: 8),
                Icon(
                  _statsExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: textSecondary,
                  size: 16,
                ),
              ],
            ),
            if (_statsExpanded)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppStatistics(
                  items: [
                    AppStatistic(
                      label: '总学分',
                      value: stats.totalCredits.toStringAsFixed(
                        stats.totalCredits % 1 == 0 ? 0 : 1,
                      ),
                    ),
                    AppStatistic(
                      label: '平均分',
                      value: stats.averageScore == null
                          ? '--'
                          : stats.averageScore!.toStringAsFixed(2),
                    ),
                    AppStatistic(
                      label: 'GPA',
                      value: stats.gpa == null
                          ? '--'
                          : stats.gpa!.toStringAsFixed(2),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 1,
                child: Center(
                  child: MiuixHorizontalDivider(
                    thickness: 0.6,
                    color: dividerColor,
                  ),
                ),
              ),
            ),
          ],
          for (var index = 0; index < widget.entries.length; index++) ...[
            if (index > 0)
              MiuixHorizontalDivider(thickness: 0.6, color: dividerColor),
            _ScoreRow(
              entry: widget.entries[index],
              selected: widget.isSelected(widget.entries[index]),
              onChanged: (selected) {
                widget.onChanged(widget.entries[index], selected);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({
    required this.entry,
    required this.onChanged,
    required this.selected,
  });

  final ScoreEntry entry;
  final ValueChanged<bool> onChanged;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final viewModel = AppScope.of(context).scores;
    final isGraduateAccount = viewModel.isGraduateAccount;
    // 「改革开放史 · （张娜）」：教师按课程号从对照表里查；查不到就只显示课程名。
    final teacher = viewModel.teacherOf(entry)?.trim();
    final numericScore = parseScoreNumber(entry.score);
    final metaItems = <String>[
      if (!isGraduateAccount && numericScore != null)
        '绩点 ${gpaFromNumericScore(numericScore).toStringAsFixed(1)}',
      if (entry.credit.isNotEmpty) '学分 ${entry.credit}',
      // 同课程的正考 / 补考 / 重修已合并成一行，这里说明合并了几条。
      if (entry.recordCount > 1) '共 ${entry.recordCount} 次记录',
      if (entry.courseAttribute.isNotEmpty) entry.courseAttribute,
      if (!isGraduateAccount && entry.courseNature.isNotEmpty)
        entry.courseNature,
      if (!isGraduateAccount && entry.scoreFlag.isNotEmpty) entry.scoreFlag,
    ];

    return MiuixPressable(
      onPressed: isGraduateAccount ? null : () => onChanged(!selected),
      borderRadius: BorderRadius.circular(12),
      feedbackType: MiuixPressFeedbackType.none,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isGraduateAccount) ...[
              MiuixCheckbox(
                value: selected,
                onChanged: (value) => onChanged(value ?? false),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: AppText(
                          entry.title,
                          style: AppTypography.body.copyWith(
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      if (entry.score.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        AppText(
                          entry.score,
                          style: AppTypography.body.copyWith(
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (teacher != null && teacher.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    AppText(
                      teacher,
                      style: AppTypography.footnote.copyWith(
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                  if (metaItems.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        for (final item in metaItems)
                          AppText(
                            item,
                            style: AppTypography.footnote.copyWith(
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlobalStatsPanel extends StatelessWidget {
  const _GlobalStatsPanel({
    required this.stats,
    required this.cetScore,
    required this.includeCetScore,
    required this.onCetChanged,
  });

  final SemesterStats stats;
  final CetScoreEntry? cetScore;
  final bool includeCetScore;
  final ValueChanged<bool> onCetChanged;

  @override
  Widget build(BuildContext context) => MiuixCard(
    insideMargin: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppText(
          '已勾选课程统计',
          style: AppTypography.sectionHeader.copyWith(
            color: AppColors.textPrimary(context),
          ),
        ),
        const SizedBox(height: 16),
        AppStatistics(
          items: [
            AppStatistic(
              label: '总学分',
              value: stats.totalCredits.toStringAsFixed(
                stats.totalCredits % 1 == 0 ? 0 : 1,
              ),
            ),
            AppStatistic(
              label: '平均分',
              value: stats.averageScore?.toStringAsFixed(2) ?? '--',
            ),
            AppStatistic(
              label: 'GPA',
              value: stats.gpa?.toStringAsFixed(2) ?? '--',
            ),
          ],
        ),
        if (cetScore != null) ...[
          const SizedBox(height: 12),
          MiuixCheckboxPreference(
            title: '四六级成绩',
            summary:
                '${cetScore!.examLevel} ${cetScore!.totalScore}  折算 ${cetScore!.normalizedScore.toStringAsFixed(2)}  学分 8${cetScore!.examDate.isEmpty ? '' : '\n${cetScore!.examDate}'}',
            value: includeCetScore,
            onChanged: onCetChanged,
            insideMargin: const EdgeInsets.only(top: 8),
          ),
        ],
      ],
    ),
  );
}
