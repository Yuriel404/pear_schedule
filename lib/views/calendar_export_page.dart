import '../widgets/app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../models/course_block_data.dart';
import '../services/calendar_export_service.dart';
import '../services/diagnostic_export_service.dart' show shareOriginOf;
import '../widgets/app_confirm_dialog.dart';

/// 课表导出为 .ics 日历文件。
///
/// 入口在设置页「课表显示」分组。导出的是一份标准 iCalendar 文件，
/// 优先交给系统日历应用打开；没有可用应用时回退到分享面板，
/// Web 上不支持分享文件时会自动降级为下载。
///
/// 这里只保存「本次会话」的范围与提醒选择，不写入设置：这类一次性
/// 导出选项持久化后反而容易被遗忘，下次导出时沿用旧范围更容易出错。
class CalendarExportPage extends StatefulWidget {
  const CalendarExportPage({super.key});

  @override
  State<CalendarExportPage> createState() => _CalendarExportPageState();
}

class _CalendarExportPageState extends State<CalendarExportPage> {
  static const List<int> remindOptions = [0, 10, 15, 30];

  final CalendarExportService exporter = const CalendarExportService();

  bool includeRemote = true;
  bool includeCustom = true;
  bool includeExams = true;
  int remindMinutes = 15;
  CalendarDescriptionStyle descriptionStyle = CalendarDescriptionStyle.newline;
  bool exporting = false;
  String? resultHint;

  @override
  Widget build(BuildContext context) {
    // 课程（教务 + 自定义 + 考试）都挂在 ScheduleViewModel 上：
    // 联网刷新、增删自定义课程都要能立刻反映到这里的统计数字。
    return ListenableBuilder(
      listenable: AppScope.of(context).schedule,
      builder: (context, _) {
        final schedule = AppScope.of(context).schedule;
        final startDate = schedule.semesterStartDate;
        final scope = CalendarExportScope(
          includeRemote: includeRemote,
          includeCustom: includeCustom,
          includeExams: includeExams,
        );
        final courses = exporter.selectCourses(
          courses: schedule.scheduleCourses,
          exams: schedule.examCourses(),
          scope: scope,
        );
        final eventCount = exporter.eventCountOf(courses);
        final canExport =
            startDate != null && courses.isNotEmpty && eventCount > 0;

        final pageChildren = <Widget>[
          if (startDate == null) ...[
            _buildCard(
              context,
              title: '缺少学期开始日期',
              children: [
                _buildNote(
                  context,
                  text:
                      '课程日期由「学期开始日期」推算。请先回到设置页设置该学期'
                      '第 1 周星期一的日期，再来导出。',
                ),
                const SizedBox(height: 14),
                MiuixButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.arrow_back_rounded, size: 18),
                      const SizedBox(width: 8),
                      const AppText('返回设置'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          _buildCard(
            context,
            title: '导出范围',
            subtitle: '教务课程、自定义课程与考试可分别取舍',
            children: [
              _buildSwitchRow(
                context,
                title: '教务课程',
                description: '从教务系统拉取的课表（含本地调整）',
                value: includeRemote,
                onChanged: (value) => setState(() => includeRemote = value),
              ),
              const SizedBox(height: 16),
              _buildSwitchRow(
                context,
                title: '自定义课程',
                description: '自己添加的课程与事务',
                value: includeCustom,
                onChanged: (value) => setState(() => includeCustom = value),
              ),
              const SizedBox(height: 16),
              _buildSwitchRow(
                context,
                title: '考试安排',
                description: '考试时间与考场',
                value: includeExams,
                onChanged: (value) => setState(() => includeExams = value),
              ),
              const SizedBox(height: 14),
              AppText(
                courses.isEmpty
                    ? '暂无可导出的课程'
                    : '已选 ${courses.length} 门课程，将生成 $eventCount 个日程',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildCard(
            context,
            title: '上课提醒',
            subtitle: '日程自带的闹钟，导入后由日历应用触发',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final minutes in remindOptions)
                    MiuixButton(
                      minHeight: 32,
                      minWidth: 0,
                      insideMargin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      colors: remindMinutes == minutes
                          ? MiuixButtonDefaults.buttonColorsPrimary(context)
                          : MiuixButtonDefaults.buttonColors(context),
                      onPressed: () =>
                          ((_) =>
                              setState(() => remindMinutes = minutes))(true),
                      child: AppText(minutes == 0 ? '不提醒' : '提前 $minutes 分钟'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildCard(
            context,
            title: '描述格式',
            subtitle: '日程详情里多条信息的排布方式',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  MiuixButton(
                    minHeight: 32,
                    minWidth: 0,
                    insideMargin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    colors: descriptionStyle == CalendarDescriptionStyle.newline
                        ? MiuixButtonDefaults.buttonColorsPrimary(context)
                        : MiuixButtonDefaults.buttonColors(context),
                    onPressed: () => ((_) => setState(
                      () => descriptionStyle = CalendarDescriptionStyle.newline,
                    ))(true),
                    child: const AppText('每条一行'),
                  ),
                  MiuixButton(
                    minHeight: 32,
                    minWidth: 0,
                    insideMargin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    colors: descriptionStyle == CalendarDescriptionStyle.inline
                        ? MiuixButtonDefaults.buttonColorsPrimary(context)
                        : MiuixButtonDefaults.buttonColors(context),
                    onPressed: () => ((_) => setState(
                      () => descriptionStyle = CalendarDescriptionStyle.inline,
                    ))(true),
                    child: const AppText('单行 · 分隔'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildNote(
                context,
                text: descriptionStyle == CalendarDescriptionStyle.newline
                    ? '周次、节次、教师、地点、备注各占一行。华为、Google、'
                          'Apple 日历等大多数应用都能显示换行。'
                    : '全部并成一行、用「·」分隔。若你的日历把换行显示成字面量'
                          ' \\n，改用这个。',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildCard(
            context,
            title: '导出',
            subtitle: '生成 .ics 文件，优先用日历应用打开',
            children: [
              _buildNote(
                context,
                text:
                    '会先尝试唤起系统日历打开；没有可用的日历应用时，'
                    '再回退到分享面板（可发给 QQ / 微信 / 文件管理）。'
                    '重复导入同一份课表会覆盖旧日程，不会叠出重复课表。',
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (buttonContext) {
                  return SizedBox(
                    width: double.infinity,
                    child: MiuixButton(
                      onPressed: canExport && !exporting
                          ? () => _export(
                              buttonContext,
                              courses: courses,
                              startDate: startDate,
                              eventCount: eventCount,
                            )
                          : null,
                      colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            exporting
                                ? Icons.hourglass_top_rounded
                                : Icons.event_available_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          AppText(exporting ? '正在导出…' : '导出并打开'),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (resultHint != null) ...[
                const SizedBox(height: 12),
                AppText(
                  resultHint!,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ];

        return AppPage(
          title: '导出到日历',
          scrollable: true,
          content: (contentPadding) => ListView(
            // 底部是主操作按钮，必须给三键导航的系统栏留位置。
            padding: contentPadding + EdgeInsets.fromLTRB(0, 12, 0, 16),
            children: pageChildren,
          ),
        );
      },
    );
  }

  Future<void> _export(
    BuildContext context, {
    required List<CourseBlockData> courses,
    required DateTime startDate,
    required int eventCount,
  }) async {
    final schedule = AppScope.of(context).schedule;
    // 分享面板的锚点在点击那一刻取：await 之后这个 context 可能已经失效。
    final shareOrigin = shareOriginOf(context);
    final confirmed = await showAppConfirmDialog(
      context,
      title: '导出到日历',
      message:
          '将生成包含 $eventCount 个日程的 .ics 文件，并优先用系统日历打开。\n\n'
          '文件内容包含课程名、教师、上课地点等课表信息，请谨慎分享。',
      confirmLabel: '导出',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      exporting = true;
      resultHint = '正在生成日历文件…';
    });

    final fileName = CalendarExportService.fileNameFor();
    try {
      final content = exporter.buildIcs(
        courses: courses,
        semesterStart: startDate,
        remindBeforeMinutes: remindMinutes,
        descriptionStyle: descriptionStyle,
        calendarName: _calendarName(schedule.semesterName),
        // 每周都要用当周的真实形态：局部调整过时间/地点的课程才不会导错。
        resolve: (course, week) => schedule.effectiveCourse(course, week: week),
      );
      final opened = await exporter.tryOpenIcsFile(content, fileName: fileName);
      final String hint;
      if (opened) {
        hint = '已打开日历文件：$fileName，请在日历应用中确认导入';
      } else {
        final result = await exporter.shareIcsFile(
          content,
          fileName: fileName,
          sharePositionOrigin: shareOrigin,
        );
        hint = CalendarExportService.describeResult(result, fileName);
      }
      if (!mounted) return;
      setState(() {
        exporting = false;
        resultHint = hint;
      });
      _notify('导出日历 · 完成', detail: hint);
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      setState(() {
        exporting = false;
        resultHint = '导出失败：$message';
      });
      _notify('导出日历 · 失败', detail: message);
    }
  }

  String _calendarName(String? semesterName) {
    final semester = semesterName?.trim() ?? '';
    return semester.isEmpty ? '梨课程课表' : '梨课程课表 $semester';
  }

  void _notify(String action, {String? detail}) {
    if (!mounted) return;
    AppScope.maybeOf(
      context,
    )?.diagnostics.addAction(action, detail: detail ?? '');
  }

  Widget _buildCard(
    BuildContext context, {
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return SizedBox(
      width: double.infinity,
      child: MiuixCard(
        insideMargin: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(
              title,
              style: AppTypography.headline.copyWith(
                color: AppColors.textPrimary(context),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              AppText(
                subtitle,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 20),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchRow(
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
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  title,
                  style: AppTypography.headline.copyWith(
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 6),
                AppText(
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
          MiuixSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _buildNote(BuildContext context, {required String text}) {
    return AppText(
      text,
      style: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 13,
        height: 1.5,
      ),
    );
  }
}
