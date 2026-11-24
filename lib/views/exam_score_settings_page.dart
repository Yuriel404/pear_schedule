import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../background/background_sync_copy.dart';
import '../background/background_sync_run_log.dart';
import '../widgets/bottom_safe_area.dart';
import 'background_sync_log_page.dart';

/// 「考试与成绩提醒」二级页：新内容提醒 + 后台定期检查都收在这里。
///
/// 为什么不再塞进「数据收集与隐私政策」：
/// - 后台检查查的是用户**自己的**考试与成绩，数据只进本机；数据收集是匿名
///   使用统计（Clarity 会话回放）。放在同一页会让人以为它们是一回事；
/// - 这里要按「考试 / 成绩」各给弹窗与系统通知开关，再加后台检查与运行记录，
///   本身已经是一屏内容，和隐私设置挤在一起谁也看不清。
///
/// 开关的刷新方式见 [build] 里的注释：**所有开关都直接构建**，不做成 const
/// 子 widget，否则点了开关界面不会更新。
class ExamScoreSettingsPage extends StatefulWidget {
  const ExamScoreSettingsPage({super.key});

  @override
  State<ExamScoreSettingsPage> createState() => _ExamScoreSettingsPageState();
}

class _ExamScoreSettingsPageState extends State<ExamScoreSettingsPage> {
  BackgroundSyncRunRecord? _latest;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  Future<void> _loadLatest() async {
    final records = await AppScope.of(context).backgroundSyncRunLog.read();
    if (!mounted) return;
    setState(() {
      _latest = records.isEmpty ? null : records.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    // 整页跟着设置重建，并且**开关是在 builder 里直接构建的**，没有包成 const
    // 子 widget。这一点不是风格问题：const 子 widget 在父级重建时会被 Flutter
    // 判定为"同一个 widget"而跳过 rebuild，结果就是开关点了值已经变了、界面
    // 却不刷新——表现成"开关点不动"。
    return ListenableBuilder(
      listenable: dependencies.settings,
      builder: (context, child) {
        final settings = dependencies.settings;
        return Scaffold(
          appBar: AppBar(
            title: const Text('考试与成绩提醒'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              _SectionCard(
                title: '新内容提醒',
                description: '发现新的考试安排或成绩时，选择提醒方式。',
                children: [
                  _GroupLabel('考试安排'),
                  _SwitchRow(
                    title: '弹窗提醒',
                    subtitle: '打开应用时提醒',
                    value: settings.examAlertPopupEnabled,
                    onChanged: settings.setExamAlertPopupEnabled,
                  ),
                  // 系统通知靠 flutter_local_notifications，插件没有 Web 实现：
                  // 浏览器里开关能点但什么也不会发生，直接不展示。
                  if (!kIsWeb)
                    _SwitchRow(
                      title: '系统通知',
                      subtitle: '通过系统通知栏提醒',
                      value: settings.examAlertNotificationEnabled,
                      onChanged: settings.setExamAlertNotificationEnabled,
                    ),
                  _GroupLabel('成绩更新'),
                  _SwitchRow(
                    title: '弹窗提醒',
                    subtitle: '打开应用时提醒',
                    value: settings.scoreAlertPopupEnabled,
                    onChanged: settings.setScoreAlertPopupEnabled,
                  ),
                  if (!kIsWeb)
                    _SwitchRow(
                      title: '系统通知',
                      subtitle: '通过系统通知栏提醒',
                      value: settings.scoreAlertNotificationEnabled,
                      onChanged: settings.setScoreAlertNotificationEnabled,
                    ),
                  if (!kIsWeb) _Footnote('系统通知需要获得设备通知权限。'),
                ],
              ),
              // 考前提醒：原生闹钟 + 系统通知，只在 Android 有实现。
              if (!kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.android) ...[
                const SizedBox(height: 16),
                _SectionCard(
                  title: '考前提醒',
                  description: '按考试时间自动提醒，应用关掉也会发出。',
                  children: [
                    _SwitchRow(
                      title: '考前提醒',
                      subtitle: '开考前 60、30、15 分钟各提醒一次',
                      value: settings.examReminderEnabled,
                      onChanged: settings.setExamReminderEnabled,
                    ),
                    if (settings.examReminderEnabled) ...[
                      const SizedBox(height: 4),
                      _GroupLabel('提前提醒'),
                      _DayChoiceRow(
                        value: settings.examReminderDaysBefore,
                        onChanged: settings.setExamReminderDaysBefore,
                      ),
                      _Footnote('提前提醒在当天上午 9:00 发出。系统通知需要获得设备通知权限。'),
                    ],
                  ],
                ),
              ],
              // 后台检查依赖 WorkManager 一类的系统调度；Web 端是空实现，
              // 开关打开也不会跑，连「立即检查」都会因两项开关默认关而直接返回
              // 「后台检查未开启」，整块没有可用内容。
              if (!kIsWeb) ...[
                const SizedBox(height: 16),
                _SectionCard(
                  title: '后台自动检查',
                  description:
                      '应用关闭后，系统将根据设备状态定期检查考试安排和成绩。'
                      '实际检查时间由系统调度。不保证一定可用。',
                  children: [
                    _SwitchRow(
                      title: '检查考试安排',
                      subtitle: '自动检查考试安排变更',
                      value: settings.backgroundExamCheckEnabled,
                      onChanged: (value) =>
                          _setBackgroundCheck(context, exam: value),
                    ),
                    _SwitchRow(
                      title: '检查成绩',
                      subtitle: '自动检查成绩更新',
                      value: settings.backgroundScoreCheckEnabled,
                      onChanged: (value) =>
                          _setBackgroundCheck(context, score: value),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _latestLabel(_latest),
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _NavRow(
                      title: '检查记录',
                      description: '查看历史检查时间与结果',
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const BackgroundSyncLogPage(),
                            settings: const RouteSettings(
                              name: '/settings/exam-score/log',
                            ),
                          ),
                        );
                        await _loadLatest();
                      },
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _checking ? null : () => _runNow(context),
                        icon: _checking
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(_checking ? '检查中…' : '立即检查'),
                      ),
                    ),
                    _Footnote(
                      '后台检查仅用于发现考试安排和成绩更新。'
                      '检查结果保存在本机，不会因启用此功能而上传为使用统计数据。',
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// 切换后台检查（考试 / 成绩各一次调用）：落盘后立刻对齐 WorkManager 的
  /// 注册状态——任一开关打开就注册周期任务，两个都关就取消。考试与成绩数据
  /// 本身不动。
  Future<void> _setBackgroundCheck(
    BuildContext context, {
    bool? exam,
    bool? score,
  }) async {
    final dependencies = AppScope.of(context);
    if (exam != null) {
      dependencies.diagnostics.addAction(exam ? '开启后台检查考试' : '关闭后台检查考试');
      await dependencies.settings.setBackgroundExamCheckEnabled(exam);
    }
    if (score != null) {
      dependencies.diagnostics.addAction(score ? '开启后台检查成绩' : '关闭后台检查成绩');
      await dependencies.settings.setBackgroundScoreCheckEnabled(score);
    }
    await dependencies.syncBackgroundSchedule();
  }

  Future<void> _runNow(BuildContext context) async {
    final dependencies = AppScope.of(context);
    setState(() => _checking = true);
    try {
      final outcome = await dependencies.runBackgroundSyncNow();
      // 跑完顺便把最新数据读回界面（后台这次可能查到了新东西）。
      await dependencies.restoreRemoteCachesIfUpdatedByBackground();
      await _loadLatest();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            backgroundSyncOutcomeText(
              outcome.failure,
              outcome.newExams,
              outcome.newScores,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// 「最近检查」那一行。
  ///
  /// 没有记录时只说"尚无检查记录"：按钮就在下面，不需要再教一遍怎么触发。
  /// 状态措辞一律来自 [backgroundSyncResultText]，与检查记录页保持一致。
  String _latestLabel(BackgroundSyncRunRecord? record) {
    if (record == null) return '尚无检查记录';
    final at = record.at;
    final time =
        '${at.month}月${at.day}日 '
        '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
    return '最近检查：$time  '
        '${backgroundSyncResultText(record.failure, record.newExams, record.newScores)}';
  }
}

/// 一张分组卡片：标题 + 说明 + 若干开关行。
///
/// 刻意做成"直接构建"的普通 widget（不是 const 单例）：父级每次重建都会
/// 生成新实例，保证内部的开关跟着最新的设置值刷新。
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.description,
    required this.children,
  });

  final String title;
  final String description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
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
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

/// 卡片内部的分组小标题（「考试」/「成绩」）。
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.accentDeep(context),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 一行开关：标题 + 说明 + 右侧 Switch。
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.accentDeep(context),
          ),
        ],
      ),
    );
  }
}

/// 考前提前几天：0 表示不提前，只保留 60/30/15 三档。
///
/// 用 ChoiceChip 而不是下拉：选项只有五个，全都摆出来比点开一层再选更快，
/// 也省得用户不知道"当前选的是哪个"。
class _DayChoiceRow extends StatelessWidget {
  const _DayChoiceRow({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  static const _options = <int>[0, 1, 2, 3, 7];

  static String _labelOf(int days) => days == 0 ? '不提前' : '$days 天';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final days in _options)
            ChoiceChip(
              label: Text(_labelOf(days)),
              selected: value == days,
              onSelected: (_) => onChanged(days),
              selectedColor: AppColors.accentTint(context),
              labelStyle: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: value == days
                    ? AppColors.accentDeep(context)
                    : AppColors.textSecondary(context),
              ),
              side: BorderSide(
                color: value == days
                    ? AppColors.accentDeep(context)
                    : AppColors.divider(context),
              ),
              showCheckmark: false,
            ),
        ],
      ),
    );
  }
}

/// 一行可点入口（右侧带箭头）。
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.title,
    required this.description,
    required this.onTap,
  });

  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 卡片底部的一句小字说明：解释性内容，不参与操作，所以比开关副标题还轻一档。
class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12,
          height: 1.4,
        ),
      ),
    );
  }
}
