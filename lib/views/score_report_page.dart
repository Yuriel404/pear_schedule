import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/score_entry.dart';
import '../services/export_delivery.dart';
import '../services/image_save_service.dart';
import '../viewmodels/scores_view_model.dart';
import '../widgets/course_code_link.dart';

/// 成绩单预览与图片分享。
///
/// 数据全部来自本地缓存，不联网、也不回教务校验，因此卡片底部固定带一行
/// 免责声明；分享前还有一次确认弹窗。
///
/// 图片里的课程口径跟随成绩页的「显示最高分 / 显示全部记录」开关：
/// 最高分时按课程合并，全部时原样列出正考、补考、重修的每一条。
class ScoreReportPage extends StatefulWidget {
  const ScoreReportPage({super.key});

  @override
  State<ScoreReportPage> createState() => _ScoreReportPageState();
}

class _ScoreReportPageState extends State<ScoreReportPage> {
  /// 图片卡片的绘制边界：预览时按屏宽缩放，截图时按卡片自身尺寸渲染。
  final GlobalKey _cardKey = GlobalKey();

  bool _sharing = false;

  /// 是否在成绩单里显示姓名与学号。默认显示，分享前可一键隐藏。
  bool _showIdentity = true;

  /// 固定宽度：不随屏幕变，导出的图片在不同设备上排版一致。
  static const double _cardWidth = 720;

  @override
  Widget build(BuildContext context) {
    final scores = AppScope.of(context).scores;
    // 与成绩页同一口径、同一套记录身份：一门课只显示勾选的那条（默认最高分），
    // 「显示全部记录」时逐条列出。用 officialScores 而不是 displayScores，
    // 是为了不把「模拟成绩」印进要分享的图片里。
    final entries = scores.officialScores;
    final grouped = scores.groupBySemester(entries);
    final semesters = grouped.keys.toList()
      ..sort(scores.compareSemesterDescending);
    final stats = scores.buildStats(
      entries,
      cetScore: scores.isGraduateAccount ? null : scores.cetScore,
    );
    final scope = AppScope.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('成绩单'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: _showIdentity ? '隐藏姓名与学号' : '显示姓名与学号',
            icon: Icon(
              _showIdentity
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
            ),
            onPressed: () => setState(() => _showIdentity = !_showIdentity),
          ),
          IconButton(
            tooltip: '保存成绩单图片',
            icon: const Hero(
              tag: 'score-report-save',
              child: Icon(Icons.download_rounded),
            ),
            onPressed: _sharing
                ? null
                : () => unawaited(_export(ExportDelivery.save)),
          ),
          IconButton(
            tooltip: '分享成绩单图片',
            icon: const Hero(
              tag: 'score-report-share',
              child: Icon(Icons.ios_share_rounded),
            ),
            onPressed: _sharing
                ? null
                : () => unawaited(_export(ExportDelivery.share)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '图片由本机缓存生成，未经教务系统校验；如被修改过，分享前请自行确认。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            // 卡片按 720 逻辑宽排版，预览时整体缩放到屏幕宽度。
            FittedBox(
              fit: BoxFit.fitWidth,
              child: RepaintBoundary(
                key: _cardKey,
                child: Container(
                  width: _cardWidth,
                  color: const Color(0xFFFFFFFF),
                  padding: const EdgeInsets.fromLTRB(40, 36, 40, 32),
                  child: _ReportContent(
                    entries: entries,
                    grouped: grouped,
                    semesters: semesters,
                    stats: stats,
                    now: DateTime.now(),
                    studentName: scope.schedule.studentName,
                    studentId: scope.account.lastLoginStudentId,
                    showIdentity: _showIdentity,
                    showAllRecords: scores.showAllScoreRecords,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export(ExportDelivery delivery) async {
    final identityNote = _showIdentity ? '图片中会包含姓名与学号。' : '图片中已隐藏姓名与学号。';
    final saving = delivery == ExportDelivery.save;
    // 与全应用其它弹窗共用 AppDialog：圆角、标题、按钮层级和遮罩一致。
    final confirmed = await showAppDialog<bool>(
      context: context,
      icon: saving ? Icons.download_rounded : Icons.ios_share_rounded,
      title: saving ? '保存成绩单' : '分享成绩单',
      barrierDismissible: true,
      content: Text(
        '${saving ? '将导出一张 PNG 图片并让你选择保存位置。' : '将导出一张 PNG 图片并打开系统分享面板。'}\n\n'
        '$identityNote\n'
        '数据来自本机缓存，未经教务系统核验，可能包含被修改过的内容，仅供娱乐。',
        style: const TextStyle(fontSize: 13.5, height: 1.6),
      ),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: saving ? '导出并保存' : '导出并分享',
          variant: AppDialogActionVariant.primary,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;

    setState(() => _sharing = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('成绩单尚未完成布局');
      }
      // 长成绩单会很高：限制物理高度，宁可牺牲一点清晰度，也不要让
      // toImage 申请到上百 MB 的位图。
      const maxPixelHeight = 12000.0;
      final ratio = (maxPixelHeight / boundary.size.height).clamp(1.0, 2.0);
      final image = await boundary.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) {
        throw StateError('图片编码失败');
      }
      if (!mounted) return;
      final bytes = data.buffer.asUint8List();
      if (delivery == ExportDelivery.save) {
        final saved = await saveImageToGallery(
          bytes: bytes,
          fileName: '梨课程成绩单.png',
          sourceUrl: '',
          mimeType: 'image/png',
        );
        if (!mounted) return;
        AppToast.show(
          context,
          saved.message,
          duration: const Duration(seconds: 5),
          action: saved.saved
              ? SnackBarAction(
                  label: '分享',
                  onPressed: () => unawaited(_shareBytes(bytes)),
                )
              : null,
        );
      } else {
        await _shareBytes(bytes);
      }
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        '生成成绩单失败：${error.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _shareBytes(Uint8List bytes) async {
    if (!mounted) return;
    try {
      final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes, name: '梨课程成绩单.png', mimeType: 'image/png'),
          ],
          fileNameOverrides: const ['梨课程成绩单.png'],
          subject: '梨课程成绩单',
          sharePositionOrigin: origin,
          downloadFallbackEnabled: true,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.show(
        context,
        '分享失败：${error.toString().replaceFirst('Exception: ', '')}',
        error: true,
      );
    }
  }
}

class _ReportContent extends StatelessWidget {
  const _ReportContent({
    required this.entries,
    required this.grouped,
    required this.semesters,
    required this.stats,
    required this.now,
    required this.studentName,
    required this.studentId,
    required this.showIdentity,
    required this.showAllRecords,
  });

  final List<ScoreEntry> entries;
  final Map<String, List<ScoreEntry>> grouped;
  final List<String> semesters;
  final SemesterStats stats;
  final DateTime now;
  final String? studentName;
  final String? studentId;
  final bool showIdentity;
  final bool showAllRecords;

  static const _titleColor = Color(0xFF1D2330);
  static const _subColor = Color(0xFF6B7280);
  static const _lineColor = Color(0xFFE9EAF0);
  static const _softFill = Color(0xFFF7F7FB);

  /// 成绩单强调色跟随当前主题色。
  ///
  /// 分享图片会被转发，强调色若写死紫会和用户的主题色不一致。
  static Color accent(BuildContext context) => AppColors.accentDeep(context);

  static Color accentSoft(BuildContext context) =>
      AppColors.accentTint(context);

  @override
  Widget build(BuildContext context) {
    final name = (studentName ?? '').trim();
    final id = (studentId ?? '').trim();
    final identity = <String>[
      if (name.isNotEmpty) name,
      if (id.isNotEmpty) '学号 $id',
    ].join('    ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '梨课程  成绩单',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: _titleColor,
                      height: 1.15,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        width: 18,
                        height: 3,
                        decoration: BoxDecoration(
                          color: accent(context),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        showIdentity
                            ? (identity.isEmpty ? '姓名 / 学号未获取' : identity)
                            : '姓名与学号已隐藏',
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: _subColor,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '生成于 ${now.year}-${_two(now.month)}-${_two(now.day)}',
                    style: const TextStyle(fontSize: 12, color: _subColor),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: accentSoft(context),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    stats.gpa?.toStringAsFixed(2) ?? '--',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: accent(context),
                      height: 1.0,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'GPA',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accent(context),
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            _Stat(
              label: '加权均分',
              value: stats.averageScore?.toStringAsFixed(2) ?? '--',
            ),
            _Stat(label: '总学分', value: _trimNumber(stats.totalCredits)),
            _Stat(label: '总学时', value: _trimNumber(_totalHoursOf(entries))),
            _Stat(
              label: showAllRecords ? '记录数' : '课程数',
              value: '${entries.length}',
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Divider(height: 26, thickness: 1, color: _lineColor),
        for (var index = 0; index < semesters.length; index++) ...[
          if (index > 0) const SizedBox(height: 16),
          _SemesterBlock(
            semester: semesters[index],
            entries: grouped[semesters[index]] ?? const [],
            showAllRecords: showAllRecords,
          ),
        ],
        const SizedBox(height: 26),
        const Divider(height: 1, thickness: 1, color: _lineColor),
        const SizedBox(height: 12),
        const Text(
          '本成绩单由梨课程客户端根据本机缓存生成，未经教务系统校验，'
          '数据可能被修改，仅供娱乐分享。',
          style: TextStyle(fontSize: 11, height: 1.5, color: _subColor),
        ),
      ],
    );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _trimNumber(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

  /// 同一门课的多条记录学时可能不同（重修那条常为 0），按课程取最大的
  /// 非零学时再求和，避免重复累加或整门课被 0 抵消。
  static double _totalHoursOf(Iterable<ScoreEntry> entries) {
    final byCourse = <String, double>{};
    for (final entry in entries) {
      final hours = double.tryParse(
        entry.totalHours.trim().replaceAll(',', '.'),
      );
      if (hours == null || hours <= 0) continue;
      final current = byCourse[entry.groupKey] ?? 0;
      if (hours > current) {
        byCourse[entry.groupKey] = hours;
      }
    }
    return byCourse.values.fold(0, (sum, value) => sum + value);
  }
}

class _SemesterBlock extends StatelessWidget {
  const _SemesterBlock({
    required this.semester,
    required this.entries,
    required this.showAllRecords,
  });

  final String semester;
  final List<ScoreEntry> entries;
  final bool showAllRecords;

  @override
  Widget build(BuildContext context) {
    final scores = AppScope.of(context).scores;
    final stats = scores.buildStats(entries);
    final summary = <String>[
      if (stats.gpa != null) 'GPA ${stats.gpa!.toStringAsFixed(2)}',
      if (stats.averageScore != null)
        '均分 ${stats.averageScore!.toStringAsFixed(2)}',
      if (stats.totalCredits > 0)
        '学分 ${_ReportContent._trimNumber(stats.totalCredits)}',
      '${entries.length} ${showAllRecords ? '条' : '门'}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                semester,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: _ReportContent._titleColor,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              summary.join('  '),
              style: const TextStyle(
                fontSize: 11.5,
                color: _ReportContent._subColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(height: 1, color: _ReportContent._lineColor),
        const SizedBox(height: 2),
        for (final entry in entries) _CourseLine(entry: entry),
      ],
    );
  }
}

class _CourseLine extends StatelessWidget {
  const _CourseLine({required this.entry});

  final ScoreEntry entry;

  @override
  Widget build(BuildContext context) {
    final numeric = parseScoreNumber(entry.score);
    // 与成绩页同一来源：教务表没有教师列时，用课表同步来的课程号对照表兜底。
    final teacher = AppScope.of(context).scores.teacherOf(entry)?.trim() ?? '';
    final meta = <String>[
      if (teacher.isNotEmpty) teacher,
      if (entry.credit.isNotEmpty) '学分 ${entry.credit}',
      if (numeric != null)
        '绩点 ${gpaFromNumericScore(numeric).toStringAsFixed(1)}',
      if (entry.courseAttribute.isNotEmpty) entry.courseAttribute,
      if (entry.courseNature.isNotEmpty) entry.courseNature,
      if (entry.recordCount > 1) '含 ${entry.recordCount} 次记录',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: _ReportContent._titleColor,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                CourseCodeLink(
                  courseCode: entry.courseCode,
                  courseName: entry.title,
                  compact: true,
                  color: _ReportContent.accent(context),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    meta.join('    '),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: _ReportContent._subColor,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _ReportContent.accentSoft(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              entry.score.isEmpty ? '—' : entry.score,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _ReportContent.accent(context),
                height: 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: _ReportContent._softFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: _ReportContent._titleColor,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                color: _ReportContent._subColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
