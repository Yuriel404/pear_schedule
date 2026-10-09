import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../background/background_sync_run_log.dart';
import '../background/background_sync_service.dart';
import '../background/background_sync_state.dart';
import '../widgets/bottom_safe_area.dart';
import 'background_sync_log_page.dart';

/// 「考试与成绩提醒」二级页：新内容提醒 + 后台定期检查都收在这里。
///
/// 为什么不再塞进「数据收集与隐私政策」：
/// - 后台检查查的是用户**自己的**考试与成绩，数据只进本机；数据收集是匿名
///   使用统计与崩溃上报。放在同一页会让人以为它们是一回事；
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
                description:
                    '发现新的考试或成绩时，用哪种方式告诉你。'
                    '两列彼此独立：关掉「系统通知」只是不再往通知栏推，'
                    '关掉「弹窗提醒」只是不再打断你当前的操作——'
                    '数据照常同步，考试 / 成绩页面随时能看到。',
                children: [
                  _GroupLabel('考试'),
                  _SwitchRow(
                    title: '弹窗提醒',
                    subtitle: '打开 App 时把新考试摆到眼前',
                    value: settings.examAlertPopupEnabled,
                    onChanged: settings.setExamAlertPopupEnabled,
                  ),
                  _SwitchRow(
                    title: '系统通知',
                    subtitle: '不用打开 App，通知栏直接看到'
                        '（Android 13+ 还需系统通知权限）',
                    value: settings.examAlertNotificationEnabled,
                    onChanged: settings.setExamAlertNotificationEnabled,
                  ),
                  _GroupLabel('成绩'),
                  _SwitchRow(
                    title: '弹窗提醒',
                    subtitle: '打开 App 时把新成绩摆到眼前',
                    value: settings.scoreAlertPopupEnabled,
                    onChanged: settings.setScoreAlertPopupEnabled,
                  ),
                  _SwitchRow(
                    title: '系统通知',
                    subtitle: '不用打开 App，出分时通知栏直接看到'
                        '（Android 13+ 还需系统通知权限）',
                    value: settings.scoreAlertNotificationEnabled,
                    onChanged: settings.setScoreAlertNotificationEnabled,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SectionCard(
                title: '后台定期检查',
                description:
                    'App 没打开时，在系统允许的情况下替你查一次教务系统'
                    '（最快 15 分钟一次，具体由系统按电量与网络决定）。'
                    '查的是你自己的考试与成绩，数据只留在本机，'
                    '与「允许数据收集」不是一回事；关掉也不影响打开 App 时看到的内容。',
                children: [
                  _SwitchRow(
                    title: '检查考试安排',
                    subtitle: '有新增或改期时提醒你',
                    value: settings.backgroundExamCheckEnabled,
                    onChanged: (value) => _setBackgroundCheck(
                      context,
                      exam: value,
                    ),
                  ),
                  _SwitchRow(
                    title: '检查成绩',
                    subtitle: '出分时提醒你（成绩提醒相对打扰，可以只关这一项）',
                    value: settings.backgroundScoreCheckEnabled,
                    onChanged: (value) => _setBackgroundCheck(
                      context,
                      score: value,
                    ),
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
                    title: '同步记录',
                    description: '查看后台每次检查的时间与结果（只记结论，不含科目）',
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BackgroundSyncLogPage(),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(_checking ? '正在检查…' : '立即检查一次'),
                    ),
                  ),
                ],
              ),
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
      dependencies.diagnostics.addAction(
        exam ? '开启后台检查考试' : '关闭后台检查考试',
      );
      await dependencies.settings.setBackgroundExamCheckEnabled(exam);
    }
    if (score != null) {
      dependencies.diagnostics.addAction(
        score ? '开启后台检查成绩' : '关闭后台检查成绩',
      );
      await dependencies.settings.setBackgroundScoreCheckEnabled(score);
    }
    await dependencies.backgroundSyncController.sync();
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
        SnackBar(content: Text(_outcomeMessage(outcome))),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _latestLabel(BackgroundSyncRunRecord? record) {
    if (record == null) {
      return '还没有后台检查记录。打开上面任意一项后由系统安排执行，'
          '也可以点「立即检查一次」马上跑一遍。';
    }
    final time =
        '${record.at.month}月${record.at.day}日 '
        '${record.at.hour.toString().padLeft(2, '0')}:'
        '${record.at.minute.toString().padLeft(2, '0')}';
    final detail = switch (record.failure) {
      BackgroundSyncFailure.none =>
        '成功${_foundLabel(record.newExams, record.newScores)}',
      BackgroundSyncFailure.disabled => '未开启后台检查',
      BackgroundSyncFailure.signedOut => '未登录',
      BackgroundSyncFailure.sessionUnavailable => '登录态恢复失败',
      BackgroundSyncFailure.network => '网络不可用',
      BackgroundSyncFailure.server => '教务服务异常',
      BackgroundSyncFailure.parse => '页面解析失败',
      BackgroundSyncFailure.missingSemester => '缺少学期信息',
      BackgroundSyncFailure.timeout => '超时',
      BackgroundSyncFailure.unknown => '未成功',
    };
    return '最近一次：$time · $detail';
  }

  String _foundLabel(int exams, int scores) {
    if (exams == 0 && scores == 0) return '，没有新内容';
    final parts = <String>[
      if (exams > 0) '新考试 $exams',
      if (scores > 0) '新成绩 $scores',
    ];
    return '（${parts.join(' · ')}）';
  }

  String _outcomeMessage(BackgroundSyncOutcome outcome) {
    if (outcome.succeeded) {
      return outcome.newExams == 0 && outcome.newScores == 0
          ? '检查完成，没有新的考试与成绩'
          : '检查完成：${_foundLabel(outcome.newExams, outcome.newScores).replaceAll('（', '').replaceAll('）', '')}';
    }
    return switch (outcome.failure) {
      // 成功的情况在上面已经返回，这里只为让 switch 穷尽。
      BackgroundSyncFailure.none => '检查完成',
      BackgroundSyncFailure.disabled =>
        '后台检查未开启：请先打开「检查考试安排」或「检查成绩」',
      BackgroundSyncFailure.signedOut => '未登录或已退出登录',
      BackgroundSyncFailure.sessionUnavailable =>
        '无法静默恢复登录，请打开应用重新登录一次',
      BackgroundSyncFailure.network => '网络不可用，系统稍后会自动重试',
      BackgroundSyncFailure.server => '教务服务异常，已保留本地数据，稍后再试',
      BackgroundSyncFailure.parse => '教务页面结构变化，已保留本地数据',
      BackgroundSyncFailure.missingSemester => '本地还没有学期信息，请先打开一次课表',
      BackgroundSyncFailure.timeout => '本次检查超时，系统稍后会自动重试',
      BackgroundSyncFailure.unknown => '检查未成功：${outcome.message}',
    };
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
          color: AppColors.primaryDeep,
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
            activeThumbColor: AppColors.primaryDeep,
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
