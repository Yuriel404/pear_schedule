import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_scope.dart';
import '../models/score_entry.dart';
import '../viewmodels/scores_view_model.dart';

/// 成绩单预览与图片分享。
///
/// 图片里的数据全部来自本地缓存，不联网、也不回教务校验，因此卡片底部固定
/// 带一行免责声明；分享前还有一次确认弹窗。
class ScoreReportPage extends StatefulWidget {
  const ScoreReportPage({super.key});

  @override
  State<ScoreReportPage> createState() => _ScoreReportPageState();
}

class _ScoreReportPageState extends State<ScoreReportPage> {
  /// 图片卡片的绘制边界：预览时按屏宽缩放，截图时按卡片自身尺寸渲染。
  final GlobalKey _cardKey = GlobalKey();

  bool _sharing = false;

  /// 固定宽度：不随屏幕变，导出的图片在不同设备上排版一致。
  static const double _cardWidth = 720;

  @override
  Widget build(BuildContext context) {
    final scores = AppScope.of(context).scores;
    // 成绩单固定按课程合并（每门课一条，取最高分），不受成绩页「显示全部」
    // 开关影响；否则补考 / 重修会在分享图里重复成好几门。
    final entries = collapseScoreEntries(scores.scores);
    final grouped = scores.groupBySemester(entries);
    final semesters = grouped.keys.toList()
      ..sort(scores.compareSemesterDescending);
    final stats = scores.buildStats(
      entries,
      cetScore: scores.isGraduateAccount ? null : scores.cetScore,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('成绩单'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '分享成绩单图片',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: _sharing ? null : _share,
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
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _share() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('分享成绩单'),
        content: const Text(
          '将导出一张 PNG 图片并打开系统分享面板。\n\n'
          '数据来自本机缓存，未经教务系统核验，可能包含被修改过的内容，仅供娱乐。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('导出并分享'),
          ),
        ],
      ),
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
      final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              data.buffer.asUint8List(),
              name: '梨课程成绩单.png',
              mimeType: 'image/png',
            ),
          ],
          fileNameOverrides: const ['梨课程成绩单.png'],
          subject: '梨课程成绩单',
          sharePositionOrigin: origin,
          downloadFallbackEnabled: true,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('生成成绩单失败：${error.toString().replaceFirst('Exception: ', '')}'),
          ),
        );
    } finally {
      if (mounted) setState(() => _sharing = false);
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
  });

  final List<ScoreEntry> entries;
  final Map<String, List<ScoreEntry>> grouped;
  final List<String> semesters;
  final SemesterStats stats;
  final DateTime now;

  static const _titleColor = Color(0xFF1D2330);
  static const _subColor = Color(0xFF6B7280);
  static const _lineColor = Color(0xFFE5E7EB);
  static const _accent = Color(0xFF7C6BD6);

  @override
  Widget build(BuildContext context) {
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
                    '梨课程 · 成绩单',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: _titleColor,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '生成于 ${now.year}-${_two(now.month)}-${_two(now.day)}',
                    style: const TextStyle(fontSize: 13, color: _subColor),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1EEFB),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'GPA ${stats.gpa?.toStringAsFixed(2) ?? '--'}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            _Stat(label: '总学分', value: _num(stats.totalCredits)),
            _Stat(
              label: '加权均分',
              value: stats.averageScore?.toStringAsFixed(2) ?? '--',
            ),
            _Stat(label: '课程数', value: '${entries.length}'),
          ],
        ),
        const SizedBox(height: 8),
        const Divider(height: 28, thickness: 1, color: _lineColor),
        for (var index = 0; index < semesters.length; index++) ...[
          if (index > 0) const SizedBox(height: 18),
          _SemesterBlock(
            semester: semesters[index],
            entries: grouped[semesters[index]] ?? const [],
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

  static String _num(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
}

class _SemesterBlock extends StatelessWidget {
  const _SemesterBlock({required this.semester, required this.entries});

  final String semester;
  final List<ScoreEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                semester,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _ReportContent._titleColor,
                ),
              ),
            ),
            Text(
              '${entries.length} 门',
              style: const TextStyle(
                fontSize: 12,
                color: _ReportContent._subColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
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
    final meta = <String>[
      if (entry.credit.isNotEmpty) '学分 ${entry.credit}',
      if (numeric != null)
        '绩点 ${gpaFromNumericScore(numeric).toStringAsFixed(1)}',
      if (entry.recordCount > 1) '含 ${entry.recordCount} 次记录',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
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
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    meta.join(' · '),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: _ReportContent._subColor,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            entry.score.isEmpty ? '—' : entry.score,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: _ReportContent._titleColor,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: _ReportContent._titleColor,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: _ReportContent._subColor,
            ),
          ),
        ],
      ),
    );
  }
}
