import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_block_data.dart';
import '../services/calendar_export_service.dart';
import '../services/diagnostic_export_service.dart' show shareOriginOf;
import '../services/file_save_service.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';

/// 课表导出为 .ics 日历文件。
///
/// 入口在设置页「课表显示」分组。导出的是一份标准 iCalendar 文件，
/// 可以另存到用户选择的位置，也可以交给系统日历打开；没有可用应用时
/// 回退到分享面板。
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

        return Scaffold(
          appBar: AppBar(
            title: const Text('导出到日历'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            // 底部是主操作按钮，必须给三键导航的系统栏留位置。
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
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
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('返回设置'),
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
                  Text(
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
                        ChoiceChip(
                          label: Text(minutes == 0 ? '不提醒' : '提前 $minutes 分钟'),
                          selected: remindMinutes == minutes,
                          onSelected: (_) =>
                              setState(() => remindMinutes = minutes),
                          selectedColor: AppColors.accentDeep(
                            context,
                          ).withValues(alpha: 0.18),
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
                      ChoiceChip(
                        label: const Text('每条一行'),
                        selected:
                            descriptionStyle ==
                            CalendarDescriptionStyle.newline,
                        onSelected: (_) => setState(
                          () => descriptionStyle =
                              CalendarDescriptionStyle.newline,
                        ),
                        selectedColor: AppColors.accentDeep(
                          context,
                        ).withValues(alpha: 0.18),
                      ),
                      ChoiceChip(
                        label: const Text('单行分隔'),
                        selected:
                            descriptionStyle == CalendarDescriptionStyle.inline,
                        onSelected: (_) => setState(
                          () => descriptionStyle =
                              CalendarDescriptionStyle.inline,
                        ),
                        selectedColor: AppColors.accentDeep(
                          context,
                        ).withValues(alpha: 0.18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildNote(
                    context,
                    text: descriptionStyle == CalendarDescriptionStyle.newline
                        ? '周次、节次、教师、地点、备注各占一行。华为、Google、'
                              'Apple 日历等大多数应用都能显示换行。'
                        : '全部并成一行、用空格分隔。若你的日历把换行显示成字面量'
                              ' \\n，改用这个。',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildCard(
                context,
                title: '导出',
                subtitle: '生成 .ics 文件，可保存或交给日历应用',
                children: [
                  _buildNote(
                    context,
                    text:
                        '“保存 .ics 文件”可选择保存位置；“用日历打开 / 分享”会先尝试'
                        '唤起系统日历，没有可用的日历应用时再回退到分享面板。'
                        '重复导入同一份课表会覆盖旧日程，不会叠出重复课表。',
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: Builder(
                      builder: (buttonContext) {
                        return FilledButton.icon(
                          onPressed: canExport && !exporting
                              ? () => _export(
                                  buttonContext,
                                  courses: courses,
                                  startDate: startDate,
                                  eventCount: eventCount,
                                  save: true,
                                )
                              : null,
                          icon: Icon(
                            exporting
                                ? Icons.hourglass_top_rounded
                                : Icons.download_rounded,
                            size: 18,
                          ),
                          label: Text(exporting ? '正在导出…' : '保存 .ics 文件'),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: Builder(
                      builder: (buttonContext) {
                        return OutlinedButton.icon(
                          onPressed: canExport && !exporting
                              ? () => _export(
                                  buttonContext,
                                  courses: courses,
                                  startDate: startDate,
                                  eventCount: eventCount,
                                )
                              : null,
                          icon: Icon(
                            exporting
                                ? Icons.hourglass_top_rounded
                                : Icons.event_available_rounded,
                            size: 18,
                          ),
                          label: Text(exporting ? '正在导出…' : '用日历打开 / 分享'),
                        );
                      },
                    ),
                  ),
                  if (resultHint != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      resultHint!,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _export(
    BuildContext buttonContext, {
    required List<CourseBlockData> courses,
    required DateTime startDate,
    required int eventCount,
    bool save = false,
  }) async {
    final schedule = AppScope.of(context).schedule;
    // 分享面板的锚点在点击那一刻取：await 之后这个 context 可能已经失效。
    final shareOrigin = shareOriginOf(buttonContext);
    final confirmed = await showAppConfirmDialog(
      buttonContext,
      title: save ? '保存日历文件' : '生成日历文件',
      message: save
          ? '将生成包含 $eventCount 个日程的 .ics 文件，并让你选择保存位置。\n\n'
                '文件内容包含课程名、教师、上课地点等课表信息，请谨慎分享。'
          : '将生成包含 $eventCount 个日程的 .ics 文件，并优先用系统日历打开。\n\n'
                '文件内容包含课程名、教师、上课地点等课表信息，请谨慎分享。',
      confirmLabel: save ? '保存' : '导出',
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
      final opened = save
          ? false
          : await exporter.tryOpenIcsFile(content, fileName: fileName);
      final String hint;
      if (save) {
        final saved = await saveFileBytes(
          Uint8List.fromList(utf8.encode(content)),
          fileName: fileName,
          mimeType: 'text/calendar',
          dialogTitle: '保存日历文件',
        );
        hint = saved.message;
        if (mounted) {
          AppToast.show(
            context,
            saved.message,
            duration: const Duration(seconds: 5),
            action: saved.saved
                ? SnackBarAction(
                    label: '分享',
                    onPressed: () => unawaited(
                      _shareSavedIcs(content, fileName, shareOrigin),
                    ),
                  )
                : null,
          );
        }
        if (!saved.saved) {
          if (!mounted) return;
          setState(() {
            exporting = false;
            resultHint = hint;
          });
          _notify('保存日历文件  失败', detail: hint);
          return;
        }
      } else if (opened) {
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
      _notify(save ? '保存日历文件  完成' : '导出日历  完成', detail: hint);
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      setState(() {
        exporting = false;
        resultHint = '${save ? '保存' : '导出'}失败：$message';
      });
      _notify(save ? '保存日历文件  失败' : '导出日历  失败', detail: message);
    }
  }

  String _calendarName(String? semesterName) {
    final semester = semesterName?.trim() ?? '';
    return semester.isEmpty ? '梨课程课表' : '梨课程课表 $semester';
  }

  Future<void> _shareSavedIcs(
    String content,
    String fileName,
    Rect? shareOrigin,
  ) async {
    try {
      final result = await exporter.shareIcsFile(
        content,
        fileName: fileName,
        sharePositionOrigin: shareOrigin,
      );
      if (!mounted) return;
      final hint = CalendarExportService.describeResult(result, fileName);
      setState(() => resultHint = hint);
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        '分享失败：${error.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    }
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
    return AppSectionCard(
      title: title,
      description: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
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
            activeThumbColor: AppColors.accentDeep(context),
          ),
        ],
      ),
    );
  }

  Widget _buildNote(BuildContext context, {required String text}) {
    return Text(
      text,
      style: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 13,
        height: 1.5,
      ),
    );
  }
}
