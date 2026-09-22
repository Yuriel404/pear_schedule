import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppScope.of(context).settings,
      builder: (context, child) {
        final startDate = AppScope.of(context).settings.semesterStartDate;
        return Scaffold(
          appBar: AppBar(
            title: const Text('设置'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              Container(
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
                      '通用设置',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSettingCard(
                      context,
                      title: '学期开始日期',
                      description: '用于自动定位当前周次和课表表头显示日期',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            startDate == null
                                ? '用于同步周次，尚未设置'
                                : _formatDate(startDate),
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '建议填写该学期第 1 周周一的日期。',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: () => _pickStartDate(
                                context,
                                initialDate: startDate,
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primaryDeep,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                              child: Text(
                                startDate == null ? '选择开始日期' : '修改开始日期',
                              ),
                            ),
                          ),
                          if (startDate != null) ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: AppScope.of(
                                  context,
                                ).settings.clearSemesterStartDate,
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                ),
                                child: const Text('清除设置'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildSettingCard(
                      context,
                      title: '背景图片透明度',
                      description: '越接近 100% 越透明，0% 对应完全不透明。',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '不透明',
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${(AppScope.of(context).settings.scheduleBackgroundOpacity * 100).round()}%',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '透明',
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Slider(
                            value: AppScope.of(
                              context,
                            ).settings.scheduleBackgroundOpacity,
                            min: 0.0,
                            max: 1.0,
                            divisions: 25,
                            activeColor: AppColors.primaryDeep,
                            onChanged: (value) {
                              AppScope.of(
                                context,
                              ).settings.setScheduleBackgroundOpacity(value);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildDiagnosticsCard(context),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDiagnosticsCard(BuildContext context) {
    final diagnostics = AppScope.of(context).diagnostics;
    return ListenableBuilder(
      listenable: diagnostics,
      builder: (context, child) {
        final entries = diagnostics.entries;
        final recent = entries.length > 4
            ? entries.sublist(entries.length - 4)
            : entries;
        final textSecondary = AppColors.textSecondary(context);
        return _buildSettingCard(
          context,
          title: '诊断与反馈',
          description: '同步、登录或切换学期失败时，复制这段日志发给作者即可定位问题。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recent.isEmpty)
                Text(
                  '暂无记录，请先复现一次问题再来复制。',
                  style: TextStyle(fontSize: 13, color: textSecondary),
                )
              else
                for (final entry in recent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      entry.toLine(),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: entry.isError
                            ? const Color(0xFFB42318)
                            : textSecondary,
                      ),
                    ),
                  ),
              const SizedBox(height: 4),
              Text(
                '日志只包含操作步骤与页面结构摘要，不含密码、成绩和课表内容。',
                style: TextStyle(fontSize: 11, height: 1.4, color: textSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _copyDiagnostics(context),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('复制诊断日志'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryDeep,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: entries.isEmpty
                        ? null
                        : () => diagnostics.clear(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    child: const Text('清空'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _copyDiagnostics(BuildContext context) async {
    final dependencies = AppScope.of(context);
    final report = dependencies.diagnostics.buildReport(
      appVersion: await dependencies.about.localVersion(),
    );
    await Clipboard.setData(ClipboardData(text: report));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('诊断日志已复制，可直接粘贴发送')),
      );
  }

  Future<void> _pickStartDate(
    BuildContext context, {
    required DateTime? initialDate,
  }) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate ?? now,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      helpText: '选择学期开始日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null) {
      return;
    }
    if (!context.mounted) return;
    await AppScope.of(context).settings.setSemesterStartDate(picked);
  }

  String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Widget _buildSettingCard(
    BuildContext context, {
    required String title,
    required String description,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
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

          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
