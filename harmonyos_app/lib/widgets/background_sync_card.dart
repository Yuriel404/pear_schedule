import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../background/background_sync_run_log.dart';
import '../background/background_sync_service.dart';
import '../background/background_sync_state.dart';
import '../views/background_sync_log_page.dart';

/// 「后台检查」设置卡片：总开关 + 考试 / 成绩两个子开关 + 运行记录。
///
/// 单独抽成一个 StatefulWidget 是因为这里有两件 StatelessWidget 做不好的事：
/// 「最近一次同步」要读一次本地记录（不能在 build 里反复读），「立即检查一次」
/// 要一个进行中的状态。
class BackgroundSyncCard extends StatefulWidget {
  const BackgroundSyncCard({super.key});

  @override
  State<BackgroundSyncCard> createState() => _BackgroundSyncCardState();
}

class _BackgroundSyncCardState extends State<BackgroundSyncCard> {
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
    final settings = AppScope.of(context).settings;
    final enabled = settings.backgroundSyncEnabled;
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
            '后台检查',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'App 没打开时，在系统允许的情况下定期检查新的考试与成绩，'
            '有更新时发通知。查询的是你自己的教务数据，只保存在本机，'
            '与上面的「允许数据收集」不是同一件事。',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          _buildSwitchRow(
            context,
            title: '允许后台检查',
            value: enabled,
            onChanged: (value) => _setBackgroundSync(context, value),
          ),
          if (enabled) ...[
            const SizedBox(height: 12),
            _buildSwitchRow(
              context,
              title: '检查新考试',
              value: settings.backgroundExamCheckEnabled,
              onChanged: (value) => _setExamCheck(context, value),
            ),
            const SizedBox(height: 8),
            _buildSwitchRow(
              context,
              title: '检查新成绩',
              value: settings.backgroundScoreCheckEnabled,
              onChanged: (value) => _setScoreCheck(context, value),
            ),
            const SizedBox(height: 8),
            Text(
              '两项可以分别关掉：只想被提醒考试的人可以只关成绩。'
              '关掉之后后台不再查这一项，打开 App 时考试 / 成绩页面照常可用。',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            _latestLabel(_latest),
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          _buildNavRow(
            context,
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
    );
  }

  Widget _buildSwitchRow(
    BuildContext context, {
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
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

  Widget _buildNavRow(
    BuildContext context, {
    required String title,
    required String description,
    required VoidCallback onTap,
  }) {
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

  String _latestLabel(BackgroundSyncRunRecord? record) {
    if (record == null) {
      return '还没有后台检查记录。打开开关后由系统安排，也可以点「立即检查一次」马上跑一遍。';
    }
    final time =
        '${record.at.month}月${record.at.day}日 '
        '${record.at.hour.toString().padLeft(2, '0')}:'
        '${record.at.minute.toString().padLeft(2, '0')}';
    final detail = switch (record.failure) {
      BackgroundSyncFailure.none =>
        '成功${_foundLabel(record.newExams, record.newScores)}',
      BackgroundSyncFailure.disabled => '已关闭，未发起请求',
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

  String _outcomeMessage(BackgroundSyncOutcome outcome) {
    if (outcome.succeeded) {
      return outcome.newExams == 0 && outcome.newScores == 0
          ? '检查完成，没有新的考试与成绩'
          : '检查完成：${_foundLabel(outcome.newExams, outcome.newScores).replaceAll('（', '').replaceAll('）', '')}';
    }
    return switch (outcome.failure) {
      // 成功的情况在上面已经返回，这里只为让 switch 穷尽。
      BackgroundSyncFailure.none => '检查完成',
      BackgroundSyncFailure.disabled => '后台检查已关闭，未发起请求',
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

  void _setBackgroundSync(BuildContext context, bool value) {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction(
      value ? '开启后台检查' : '关闭后台检查',
    );
    dependencies.settings.setBackgroundSyncEnabled(value);
    unawaited(dependencies.backgroundSyncController.sync());
  }

  void _setExamCheck(BuildContext context, bool value) {
    final dependencies = AppScope.of(context);
    dependencies.settings.setBackgroundExamCheckEnabled(value);
    unawaited(dependencies.backgroundSyncController.sync());
  }

  void _setScoreCheck(BuildContext context, bool value) {
    final dependencies = AppScope.of(context);
    dependencies.settings.setBackgroundScoreCheckEnabled(value);
    unawaited(dependencies.backgroundSyncController.sync());
  }
}
