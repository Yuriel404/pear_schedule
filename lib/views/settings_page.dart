import 'package:flutter/material.dart';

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
                  ],
                ),
              ),
              const SizedBox(height: 16),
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
                      '课表显示',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _buildSwitchCard(
                      context,
                      title: '显示小节开始时间',
                      description: '在时间轴每小节的上方显示上课时间，例如 08:00。',
                      value: AppScope.of(context).settings.showSectionStartTime,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowSectionStartTime,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '显示小节末尾时间',
                      description: '在时间轴每小节的下方显示下课时间，例如 08:45。',
                      value: AppScope.of(context).settings.showSectionEndTime,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowSectionEndTime,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '重叠课程偏移',
                      description: '多门课时间重叠时错位几像素，避免下层课程被完全遮挡。',
                      value: AppScope.of(context).settings.overlapOffsetEnabled,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setOverlapOffsetEnabled,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '备注星标',
                      description: '有备注的课程在卡片右上角显示星标提示，方便快速识别。',
                      value: AppScope.of(context).settings.showNoteStar,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowNoteStar,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '隐藏地点中的「江阴」',
                      description: '课表卡片上移除地点里的「江阴」二字（如「江阴格物楼」显示为「格物楼」）；'
                          '课程详情仍显示完整地点。',
                      value: AppScope.of(
                        context,
                      ).settings.hideJiangyinInSchedule,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setHideJiangyinInSchedule,
                    ),
                    const SizedBox(height: 16),
                    _buildSwitchCard(
                      context,
                      title: '详情页补注教学楼',
                      description: '详情页地点含 I / II / III / IV（含罗马数字）时，'
                          '在地址后补注「（南京 第X教学楼）」，便于确认上课楼栋。',
                      value: AppScope.of(
                        context,
                      ).settings.showBuildingHintInDetail,
                      onChanged: AppScope.of(
                        context,
                      ).settings.setShowBuildingHintInDetail,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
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

  Widget _buildSwitchCard(
    BuildContext context, {
    required String title,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
                const SizedBox(height: 6),
                Text(
                  description,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 13,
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
