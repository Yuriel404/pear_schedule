import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../background/background_sync_run_log.dart';
import '../background/background_sync_state.dart';
import '../widgets/bottom_safe_area.dart';

/// 后台同步的运行记录。
///
/// 后台任务跑完没有任何界面反馈，用户只能问"为什么没提醒我"。这一页就是答案：
/// 每次运行的时间、结果、耗时、有没有查出新内容——**只记结论，不记科目与账号**。
class BackgroundSyncLogPage extends StatefulWidget {
  const BackgroundSyncLogPage({super.key});

  @override
  State<BackgroundSyncLogPage> createState() => _BackgroundSyncLogPageState();
}

class _BackgroundSyncLogPageState extends State<BackgroundSyncLogPage> {
  List<BackgroundSyncRunRecord> _records = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final records = await AppScope.of(context).backgroundSyncRunLog.read();
    if (!mounted) return;
    setState(() {
      _records = records;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('同步记录'),
        backgroundColor: Colors.transparent,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _records.isEmpty
          ? _buildEmpty(context)
          : ListView.separated(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                16 + bottomSafePadding(context),
              ),
              itemCount: _records.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _buildRecord(
                context,
                _records[index],
              ),
            ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Text(
          '还没有后台检查记录。\n打开「检查考试安排」或「检查成绩」后由系统安排执行，'
          '也可以点「立即检查一次」马上跑一遍。',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildRecord(BuildContext context, BackgroundSyncRunRecord record) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                record.succeeded
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                size: 18,
                color: record.succeeded
                    ? AppColors.primaryDeep
                    : AppColors.textSecondary(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _title(record),
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${(record.durationMs / 1000).toStringAsFixed(1)}s',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _at(record.at),
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          if (record.message.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              record.message,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _title(BackgroundSyncRunRecord record) {
    if (record.succeeded) {
      if (record.newExams == 0 && record.newScores == 0) {
        return '检查完成，没有新内容';
      }
      final parts = <String>[
        if (record.newExams > 0) '新考试 ${record.newExams}',
        if (record.newScores > 0) '新成绩 ${record.newScores}',
      ];
      return '检查完成：${parts.join(' · ')}';
    }
    final reason = switch (record.failure) {
      // 成功已在上面返回，这里只为让 switch 穷尽。
      BackgroundSyncFailure.none => '完成',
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
    return '未成功：$reason';
  }

  String _at(DateTime time) =>
      '${time.year}-${_pad(time.month)}-${_pad(time.day)} '
      '${_pad(time.hour)}:${_pad(time.minute)}';

  String _pad(int value) => value.toString().padLeft(2, '0');
}
