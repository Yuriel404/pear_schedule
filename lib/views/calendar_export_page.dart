import '../app/app_typography.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_menu.dart';
import '../widgets/query_form_fields.dart';
import '../widgets/app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'package:flutter/widgets.dart';

import '../app/app_colors.dart';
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
            const MiuixSmallTitle('缺少学期开始日期'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildNote(
                context,
                text: '课程日期由「学期开始日期」推算。请回到设置页设置第 1 周星期一的日期。',
              ),
            ),
            MiuixTextButton(
              '返回设置',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: 20),
          ],
          const MiuixSmallTitle('导出范围'),
          AppPreferenceGroup(
            children: [
              MiuixSwitchPreference(
                title: '教务课程',
                value: includeRemote,
                onChanged: (value) => setState(() => includeRemote = value),
              ),
              MiuixSwitchPreference(
                title: '自定义课程',
                value: includeCustom,
                onChanged: (value) => setState(() => includeCustom = value),
              ),
              MiuixSwitchPreference(
                title: '考试安排',
                value: includeExams,
                onChanged: (value) => setState(() => includeExams = value),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: _buildNote(
              context,
              text: courses.isEmpty
                  ? '暂无可导出的课程'
                  : '已选 ${courses.length} 门课程，将生成 $eventCount 个日程',
            ),
          ),
          const MiuixSmallTitle('上课提醒'),
          AppPreferenceGroup(
            children: [
              AppMenu(
                title: '提醒时间',
                value: remindMinutes == 0 ? '不提醒' : '提前 $remindMinutes 分钟',
                items: [
                  for (final minutes in remindOptions)
                    MiuixDropdownItem(
                      text: minutes == 0 ? '不提醒' : '提前 $minutes 分钟',
                      selected: remindMinutes == minutes,
                      onClick: () => setState(() => remindMinutes = minutes),
                    ),
                ],
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: _buildNote(context, text: '日程自带的闹钟，导入后由日历应用触发'),
          ),
          AppPreferenceGroup(
            children: [
              QueryDropdownField<CalendarDescriptionStyle>(
                label: '描述格式',
                value: descriptionStyle,
                items: const [
                  (CalendarDescriptionStyle.newline, '每条一行'),
                  (CalendarDescriptionStyle.inline, '单行分隔'),
                ],
                onChanged: (value) => setState(() => descriptionStyle = value!),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: _buildNote(
              context,
              text: descriptionStyle == CalendarDescriptionStyle.newline
                  ? '周次、节次、教师、地点、备注各占一行。'
                  : '周次、节次、教师、地点、备注用「·」分隔。',
            ),
          ),
          Builder(
            builder: (buttonContext) => MiuixButton(
              onPressed: canExport && !exporting
                  ? () => _export(
                      buttonContext,
                      courses: courses,
                      startDate: startDate,
                      eventCount: eventCount,
                    )
                  : null,
              colors: MiuixButtonDefaults.buttonColorsPrimary(context),
              child: AppText(exporting ? '正在导出…' : '导出并打开'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _buildNote(
              context,
              text: resultHint ?? '生成 .ics 文件，交给系统日历打开或分享。重复导入同一份课表会覆盖旧日程。',
            ),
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

  Widget _buildNote(BuildContext context, {required String text}) {
    return AppText(
      text,
      style: AppTypography.footnote.copyWith(
        color: AppColors.textSecondary(context),
      ),
    );
  }
}
