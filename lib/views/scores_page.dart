import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/exam_score_disclaimer.dart';
import '../widgets/app_confirm_dialog.dart';
import '../services/screenshot_watch.dart';
import '../viewmodels/scores_view_model.dart';
import '../models/cet_score_entry.dart';
import '../models/score_entry.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/course_code_link.dart';
import '../widgets/data_disclaimer_gate.dart';
import '../widgets/screenshot_privacy_hint.dart';
import '../widgets/score_edit_dialog.dart';
import 'score_report_page.dart';

class ScoresPage extends StatefulWidget {
  const ScoresPage({super.key});

  @override
  State<ScoresPage> createState() => _ScoresPageState();
}

class _ScoresPageState extends State<ScoresPage> {
  late final ScoresViewModel viewModel = AppScope.of(context).scores;

  bool _syncingTeachers = false;

  /// 「成绩查询」免责声明是否已不再提示。
  static const _disclaimerKey = 'scores_disclaimer_accepted_v1';

  @override
  void initState() {
    super.initState();
    unawaited(ScreenshotWatch.instance.add(_handleScreenshot));
    // 首帧之后再推路由：initState 期间 Navigator 还没就绪。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        maybeShowDataDisclaimer(
          context,
          storageKey: _disclaimerKey,
          title: scoresDisclaimerTitle,
          content: scoresDisclaimerText,
        ),
      );
      unawaited(_backfillPastSemesterTeachers());
    });
  }

  /// 进入成绩页时补齐往期学期的教师。
  ///
  /// 教师取自各学期课表，本地只有当前学期那一份，往期成绩因此没有教师。
  /// 这里只补「成绩里出现、本地还没有」的学期，全都有时不会发起请求；
  /// 结果由仓库通知自动刷新界面，失败静默，下次进页再试。
  Future<void> _backfillPastSemesterTeachers() async {
    try {
      await viewModel.backfillSemesterTeachers();
    } catch (_) {
      // 补齐失败不影响成绩展示：没有教师就只显示课程名。
    }
  }

  @override
  void dispose() {
    ScreenshotWatch.instance.remove(_handleScreenshot);
    super.dispose();
  }

  /// 临时切换「显示模拟 / 查看教务原始成绩」。
  ///
  /// 只改展示层的内存开关，不碰存档；关闭后分数、绩点、统计全部回到教务原值，
  /// 再打开即恢复模拟，方便对比。
  void _toggleSimulationVisibility() {
    final next = !viewModel.simulationVisible;
    setState(() => viewModel.simulationVisible = next);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(next ? '已显示模拟成绩' : '已切回教务原始成绩（模拟数据已保留）')),
      );
  }

  /// 保存模拟成绩到独立存档；重启 App 后仍然有效。
  Future<void> _saveSimulations() async {
    final messenger = ScaffoldMessenger.of(context);
    await viewModel.saveSimulations();
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('模拟成绩已保存，重启后仍有效')));
  }

  /// 清除全部模拟成绩（含已保存的），回到教务原始数据。
  Future<void> _clearSimulations() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清除模拟成绩',
      message: '将撤销全部模拟分数，恢复到教务原始成绩。此操作不可撤销。',
      confirmLabel: '清除',
    );
    if (!confirmed || !mounted) return;
    await viewModel.clearAllSimulations();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已清除全部模拟成绩')));
  }

  /// 点击某一行的笔：编辑 / 撤销该门课的模拟成绩。
  Future<void> _editSimulation(ScoreEntry entry) async {
    final result = await showScoreEditDialog(
      context: context,
      courseTitle: entry.title,
      initialScore: viewModel.scoreOf(entry),
      hasSimulation: viewModel.hasSimulatedScore(entry),
      isPending: viewModel.isSimulationPending(entry),
    );
    if (result == null || !mounted) return;
    if (result.action == ScoreEditAction.clear) {
      viewModel.clearSimulatedScore(entry);
    } else {
      viewModel.setSimulatedScore(entry, result.value);
    }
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
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _syncingTeachers = true);
    try {
      final result = await viewModel.refreshCourseTeachers();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(result.message)));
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

        return Scaffold(
          appBar: AppBar(
            title: Text(hasCachedScores ? '成绩学分（缓存）' : '成绩学分'),
            backgroundColor: Colors.transparent,
            actions: [
              // 模拟成绩：未保存的编辑只在本次运行生效；保存后写入独立存档。
              if (viewModel.hasAnySimulation) ...[
                IconButton(
                  tooltip: viewModel.simulationVisible
                      ? '查看教务原始成绩（暂不删除模拟）'
                      : '恢复显示模拟成绩',
                  icon: Icon(
                    viewModel.simulationVisible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: _toggleSimulationVisibility,
                ),
                if (viewModel.hasPendingSimulations)
                  IconButton(
                    tooltip: '保存模拟成绩（当前未保存，重启会失效）',
                    icon: const Icon(Icons.save_outlined),
                    onPressed: _saveSimulations,
                  ),
                IconButton(
                  tooltip: '清除全部模拟成绩',
                  icon: const Icon(Icons.restore_outlined),
                  onPressed: _clearSimulations,
                ),
              ],
              // 同一门课的正考 / 补考 / 重修可以合并成一条，也可以原样列出。
              // 默认合并（只显示最高分），避免成绩页被多次记录撑散。
              PopupMenuButton<bool>(
                tooltip: '成绩显示方式',
                icon: const Icon(Icons.tune_rounded),
                initialValue: viewModel.showAllScoreRecords,
                onSelected: (value) =>
                    AppScope.of(context).settings.setShowAllScoreRecords(value),
                itemBuilder: (context) => [
                  CheckedPopupMenuItem<bool>(
                    value: false,
                    checked: !viewModel.showAllScoreRecords,
                    child: const Text('显示最高分'),
                  ),
                  CheckedPopupMenuItem<bool>(
                    value: true,
                    checked: viewModel.showAllScoreRecords,
                    child: const Text('显示全部记录'),
                  ),
                ],
              ),
              IconButton(
                tooltip: '生成成绩单图片',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ScoreReportPage()),
                ),
              ),
            ],
          ),
          body: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            child: _buildBody(
              context: context,
              semesters: semesters,
              groupedScores: groupedScores,
              globalStats: viewModel.buildStats(
                viewModel.displayScores,
                cetScore: viewModel.isGraduateAccount
                    ? null
                    : viewModel.cetScore,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required List<String> semesters,
    required Map<String, List<ScoreEntry>> groupedScores,
    required SemesterStats globalStats,
  }) {
    // 用 displayScores 判空：当前学期课表里有未出分课程时也要展示，不能因为
    // 教务还没出分就说「暂无成绩数据」。
    if (!viewModel.isLoggedIn && viewModel.displayScores.isEmpty) {
      return const _ScoresPlaceholder(
        title: '尚未登录',
        message: '先在登录页连接教务系统，再进入成绩学分。',
      );
    }

    if (viewModel.isLoading && viewModel.displayScores.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (viewModel.displayScores.isEmpty) {
      return const _ScoresPlaceholder(
        title: '暂无成绩数据',
        message: '当前没有可展示的成绩记录。',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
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
            child: Text(
              '当前展示的为本地缓存成绩数据',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        if (viewModel.hasAnySimulation && !viewModel.simulationVisible) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.placeholderTint(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 16,
                  color: AppColors.accentDeep(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前显示教务原始成绩（模拟数据已保留，可随时切回）',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (!viewModel.isGraduateAccount) ...[
          _GlobalStatsPanel(
            stats: globalStats,
            cetScore: viewModel.cetScore,
            includeCetScore: viewModel.includeCetScore,
            multiRecordHint: viewModel.hasMultiRecordCourses,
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
        Expanded(
          // 教师对照表平时用本地缓存；下拉列表即手动重抓当前学期课表
          // （结果由 _syncCourseTeachers 用提示条回显：成功给条数、失败给原因）。
          child: RefreshIndicator(
            onRefresh: _syncCourseTeachers,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: semesters.length,
              itemBuilder: (context, index) {
                final semester = semesters[index];
                final entries = groupedScores[semester] ?? const <ScoreEntry>[];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: _SemesterSection(
                    semester: semester,
                    entries: entries,
                    isSelected: viewModel.isSelected,
                    onChanged: viewModel.setEntrySelected,
                    onEdit: _editSimulation,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _SemesterSection extends StatefulWidget {
  const _SemesterSection({
    required this.semester,
    required this.entries,
    required this.isSelected,
    required this.onChanged,
    required this.onEdit,
  });

  final String semester;
  final List<ScoreEntry> entries;
  final bool Function(ScoreEntry entry) isSelected;
  final void Function(ScoreEntry entry, bool selected) onChanged;
  final Future<void> Function(ScoreEntry entry) onEdit;

  @override
  State<_SemesterSection> createState() => _SemesterSectionState();
}

class _SemesterSectionState extends State<_SemesterSection> {
  late final ScoresViewModel viewModel = AppScope.of(context).scores;

  bool _statsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final isGraduateAccount = viewModel.isGraduateAccount;
    final cardColor = AppColors.card(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final dividerColor = AppColors.divider(context);
    final stats = viewModel.buildStats(widget.entries);
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          minTileHeight: 44,
          collapsedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          initiallyExpanded: false,
          leading: Icon(
            Icons.school_rounded,
            size: 17,
            color: AppColors.accentDeep(context),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  widget.semester,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                // 「显示全部记录」时这里是记录条数，按门称呼会误导。
                viewModel.showAllScoreRecords
                    ? '${widget.entries.length} 条'
                    : '${widget.entries.length} 门',
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          children: [
            if (!isGraduateAccount) ...[
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (!mounted) {
                    return;
                  }
                  setState(() {
                    _statsExpanded = !_statsExpanded;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.calculate_outlined,
                        size: 16,
                        color: textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '成绩统计',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        stats.averageScore == null
                            ? '--'
                            : '均分 ${stats.averageScore!.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _statsExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: textSecondary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
              if (_statsExpanded)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _StatChip(
                        label: '总学分',
                        value: stats.totalCredits.toStringAsFixed(
                          stats.totalCredits % 1 == 0 ? 0 : 1,
                        ),
                      ),
                      _StatChip(
                        label: '平均分',
                        value: stats.averageScore == null
                            ? '--'
                            : stats.averageScore!.toStringAsFixed(2),
                      ),
                      _StatChip(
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
                child: Divider(height: 1, thickness: 0.6, color: dividerColor),
              ),
            ],
            for (var index = 0; index < widget.entries.length; index++) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(
                    height: 1,
                    thickness: 0.6,
                    color: dividerColor,
                  ),
                ),
              _ScoreRow(
                entry: widget.entries[index],
                selected: widget.isSelected(widget.entries[index]),
                onChanged: (selected) {
                  widget.onChanged(widget.entries[index], selected);
                },
                onEdit: () => widget.onEdit(widget.entries[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({
    required this.entry,
    required this.onChanged,
    required this.selected,
    required this.onEdit,
  });

  final ScoreEntry entry;
  final ValueChanged<bool> onChanged;
  final bool selected;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final viewModel = AppScope.of(context).scores;
    final isGraduateAccount = viewModel.isGraduateAccount;
    final textSecondary = AppColors.textSecondary(context);
    // 「改革开放史  （张娜）」：教师按课程号从对照表里查；查不到就只显示课程名。
    final teacher = viewModel.teacherOf(entry)?.trim();
    // 展示与算绩点都用模拟后的值；模拟层不存在时就是教务原值。
    final displayScore = viewModel.scoreOf(entry);
    // 隐藏模拟时整行按教务原值呈现：不显示「模拟」标记、不高亮分数、笔恢复普通色。
    final hasSimulation =
        viewModel.simulationVisible && viewModel.hasSimulatedScore(entry);
    final isPending = viewModel.isSimulationPending(entry);
    final numericScore = parseScoreNumber(displayScore);
    // 这门课在更晚的学期里补考 / 重修通过了：教务把及格那条登记在新学期，
    // 原学期只留不及格。按学期看只会看到红着的那行，容易被当成"教务没登记
    // 通过"，所以直接把这句写进这行的说明里。
    final retakePass = isPassedScore(displayScore)
        ? null
        : viewModel.retakePassOf(entry);
    // 反过来，新学期的及格那条也要说明它是重修来的：它出现的学期往往不是
    // 这门课正常排课的学期。
    final isRetake = viewModel.isRetakeEntry(entry);
    final metaItems = <String>[
      if (hasSimulation) (isPending ? '模拟·未保存' : '模拟·已保存'),
      if (retakePass != null)
        '已重修通过 ${retakePass.semester}（${retakePass.score}）',
      if (isRetake) '重修',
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

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isGraduateAccount) ...[
          Checkbox(
            value: selected,
            onChanged: (value) => onChanged(value ?? false),
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.title,
                // 课程名可能很长，允许折行而不是截断成省略号。
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  height: 1.2,
                ),
              ),
              // 教师单独占一行、用与绩点相同的小字，不拼进课程名，也不加
              // 分隔符或括号；名字本身不允许中途换行。
              if (teacher != null && teacher.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  teacher,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary(context),
                    height: 1.2,
                  ),
                ),
              ],
              const SizedBox(height: 2),
              CourseCodeLink(
                courseCode: entry.courseCode,
                courseName: entry.title,
                compact: true,
              ),
              if (metaItems.isNotEmpty) ...[
                // 教师行（或课程名）与这组小字之间只留 1px，靠行高自然分隔。
                const SizedBox(height: 1),
                Text(
                  metaItems.join(' | '),
                  // 绩点、学分、性质、类别在中文字体下很容易挤满一行，
                  // 允许折到第三行，避免只显示半截。
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary(context),
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        // 笔：编辑这一门课的模拟成绩；未出分的课程也能点。
        IconButton(
          tooltip: hasSimulation ? '编辑 / 撤销模拟成绩' : '模拟这门课的成绩',
          icon: Icon(
            hasSimulation ? Icons.edit_note_rounded : Icons.edit_outlined,
            size: 18,
            color: hasSimulation
                ? AppColors.accentDeep(context)
                : textSecondary,
          ),
          visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          padding: EdgeInsets.zero,
          onPressed: onEdit,
        ),
        const SizedBox(width: 4),
        if (displayScore.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: hasSimulation
                  ? AppColors.placeholderTint(context)
                  : AppColors.accentTint(context),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              displayScore,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.accentDeep(context),
                height: 1.0,
              ),
            ),
          ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary(context),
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
    this.multiRecordHint = false,
  });

  final SemesterStats stats;
  final CetScoreEntry? cetScore;
  final bool includeCetScore;
  final ValueChanged<bool> onCetChanged;

  /// 有补考 / 重修的课程时才提示勾选规则，平时不多占一行。
  final bool multiRecordHint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow(context),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '已勾选课程统计',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatChip(
                label: '总学分',
                value: stats.totalCredits.toStringAsFixed(
                  stats.totalCredits % 1 == 0 ? 0 : 1,
                ),
              ),
              _StatChip(
                label: '平均分',
                value: stats.averageScore == null
                    ? '--'
                    : stats.averageScore!.toStringAsFixed(2),
              ),
              _StatChip(
                label: 'GPA',
                value: stats.gpa == null ? '--' : stats.gpa!.toStringAsFixed(2),
              ),
            ],
          ),
          if (multiRecordHint) ...[
            const SizedBox(height: 8),
            Text(
              '补考 / 重修：同一门课只按勾选的一条计入（默认最高分），一次只能勾一个。',
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (cetScore != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: includeCetScore,
                    onChanged: (value) => onCetChanged(value ?? false),
                    visualDensity: const VisualDensity(
                      horizontal: -4,
                      vertical: -4,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '四六级成绩',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${cetScore!.examLevel} ${cetScore!.totalScore} | 折算 ${cetScore!.normalizedScore.toStringAsFixed(2)} | 学分 8',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (cetScore!.examDate.isNotEmpty)
                    Text(
                      cetScore!.examDate,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScoresPlaceholder extends StatelessWidget {
  const _ScoresPlaceholder({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow(context),
              blurRadius: 18,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.query_stats_rounded,
              size: 40,
              color: AppColors.accentDeep(context),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary(context),
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
