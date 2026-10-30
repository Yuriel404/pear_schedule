import '../widgets/app_text.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_arrow_preference.dart';
import '../widgets/app_messages.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_scope.dart';
import '../background/background_sync_copy.dart';
import '../background/background_sync_run_log.dart';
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
        final pageChildren = <Widget>[
          AppPreferenceGroup(
            title: '考试安排提醒',
            children: [
              MiuixSwitchPreference(
                title: '弹窗提醒',
                summary: '打开应用时提醒',
                value: settings.examAlertPopupEnabled,
                onChanged: settings.setExamAlertPopupEnabled,
              ),
              MiuixSwitchPreference(
                title: '系统通知',
                summary: '通过系统通知栏提醒',
                value: settings.examAlertNotificationEnabled,
                onChanged: settings.setExamAlertNotificationEnabled,
              ),
            ],
          ),
          const SizedBox(height: 20),
          AppPreferenceGroup(
            title: '成绩更新提醒',
            footer: '系统通知需要获得设备通知权限。',
            children: [
              MiuixSwitchPreference(
                title: '弹窗提醒',
                summary: '打开应用时提醒',
                value: settings.scoreAlertPopupEnabled,
                onChanged: settings.setScoreAlertPopupEnabled,
              ),
              MiuixSwitchPreference(
                title: '系统通知',
                summary: '通过系统通知栏提醒',
                value: settings.scoreAlertNotificationEnabled,
                onChanged: settings.setScoreAlertNotificationEnabled,
              ),
            ],
          ),
          const SizedBox(height: 20),
          AppPreferenceGroup(
            title: '后台自动检查',
            footer: '应用关闭后，系统根据设备状态安排检查。检查结果保存在本机。',
            children: [
              MiuixSwitchPreference(
                title: '检查考试安排',
                value: settings.backgroundExamCheckEnabled,
                onChanged: (value) => _setBackgroundCheck(context, exam: value),
              ),
              MiuixSwitchPreference(
                title: '检查成绩',
                value: settings.backgroundScoreCheckEnabled,
                onChanged: (value) =>
                    _setBackgroundCheck(context, score: value),
              ),
              AppArrowPreference(
                title: '检查记录',
                summary: _latestLabel(_latest),
                onClick: () async {
                  await Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const BackgroundSyncLogPage(),
                      settings: const RouteSettings(
                        name: '/settings/exam-score/log',
                      ),
                    ),
                  );
                  await _loadLatest();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          MiuixButton(
            onPressed: _checking ? null : () => _runNow(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: MiuixCircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
                const SizedBox(width: 8),
                AppText(_checking ? '检查中…' : '立即检查'),
              ],
            ),
          ),
        ];

        return AppPage(
          title: '考试与成绩提醒',
          scrollable: true,
          content: (contentPadding) => ListView(
            padding: contentPadding + const EdgeInsets.fromLTRB(0, 8, 0, 24),
            children: pageChildren,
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
      AppMessages.of(context).show(
        backgroundSyncOutcomeText(
          outcome.failure,
          outcome.newExams,
          outcome.newScores,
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
    return '最近检查：$time · '
        '${backgroundSyncResultText(record.failure, record.newExams, record.newScores)}';
  }
}
