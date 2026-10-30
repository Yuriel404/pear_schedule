import '../widgets/app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../background/background_sync_copy.dart';
import '../background/background_sync_run_log.dart';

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
    return AppPage(
      title: '检查记录',
      content: (contentPadding) => Padding(
        padding: contentPadding,
        child: _loading
            ? const Center(child: MiuixCircularProgressIndicator())
            : _records.isEmpty
            ? _buildEmpty(context)
            : ListView.separated(
                padding: EdgeInsets.fromLTRB(0, 12, 0, 16),
                itemCount: _records.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _buildRecord(context, _records[index]),
              ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: AppText(
          '尚无检查记录',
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
    return SizedBox(
      width: double.infinity,
      child: MiuixCard(
        insideMargin: const EdgeInsets.all(14),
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
                      ? AppColors.accent(context)
                      : AppColors.textSecondary(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    _title(record),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                AppText(
                  '${(record.durationMs / 1000).toStringAsFixed(1)}s',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            AppText(
              _at(record.at),
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
            ),
            if (record.message.isNotEmpty) ...[
              const SizedBox(height: 4),
              AppText(
                record.message,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 每条记录的标题。
  ///
  /// 与设置页"最近检查"那一行共用 [backgroundSyncResultText]：同一次检查在两个
  /// 页面只能有一个说法，否则用户会以为看到的是两件事。
  String _title(BackgroundSyncRunRecord record) => backgroundSyncResultText(
    record.failure,
    record.newExams,
    record.newScores,
  );

  String _at(DateTime time) =>
      '${time.year}-${_pad(time.month)}-${_pad(time.day)} '
      '${_pad(time.hour)}:${_pad(time.minute)}';

  String _pad(int value) => value.toString().padLeft(2, '0');
}
