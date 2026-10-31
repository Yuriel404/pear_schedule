import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/semester_report.dart';

/// 学期报告：分数 + 评级 + 四维星级，可导出竖版海报分享。
///
/// 全部数据来自本地课表，不发请求、不涉及成绩、不做「击败全校 x%」
/// 这类没有数据支撑的对比。
class SemesterReportPage extends StatefulWidget {
  const SemesterReportPage({super.key});

  @override
  State<SemesterReportPage> createState() => _SemesterReportPageState();
}

class _SemesterReportPageState extends State<SemesterReportPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  /// 海报底部的引导二维码：指向移动端落地页。
  static const _promoUrl = 'https://m.njust.store';

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || !mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              data.buffer.asUint8List(),
              name: '梨课程学期报告.png',
              mimeType: 'image/png',
            ),
          ],
          subject: '我的学期报告',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      // 分享失败不打断浏览。
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = SemesterReport.fromCourses(
      AppScope.of(context).schedule.scheduleCourses,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('学期报告')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          RepaintBoundary(
            key: _cardKey,
            child: AspectRatio(
              // 竖版海报，接近手机屏幕比例，适合直接发到聊天里看。
              aspectRatio: 9 / 18,
              child: _ReportPoster(report: report, promoUrl: _promoUrl),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _sharing || report.isEmpty
                  ? null
                  : () => unawaited(_share()),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryDeep,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(_sharing ? '正在生成图片…' : '分享报告'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportPoster extends StatelessWidget {
  const _ReportPoster({required this.report, required this.promoUrl});

  final SemesterReport report;
  final String promoUrl;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.primaryDeep;
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final divider = AppColors.divider(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '梨课程 · 学期课表评测',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text(
              '${report.score}',
              style: TextStyle(
                fontSize: 64,
                height: 1,
                fontWeight: FontWeight.w900,
                color: primary,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              '分',
              style: TextStyle(fontSize: 12, color: textSecondary),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              '评级 ${report.grade} · ${report.gradeAlias}',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              report.comment,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: Divider(height: 1, thickness: 1, color: divider)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  '四维受苦指标',
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ),
              Expanded(child: Divider(height: 1, thickness: 1, color: divider)),
            ],
          ),
          const SizedBox(height: 14),
          for (final metric in report.metrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 62,
                    child: Text(
                      metric.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  _Stars(stars: metric.stars, color: primary),
                  const Spacer(),
                  Text(
                    metric.value,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            '最忙的一天：${report.busiestDayName}（${report.busiestDaySessions} 节）',
            style: TextStyle(fontSize: 12, height: 1.8, color: textSecondary),
          ),
          Text(
            '常驻据点：${report.favoriteRoom}',
            style: TextStyle(fontSize: 12, height: 1.8, color: textSecondary),
          ),
          if (report.weekendCourseNames.isNotEmpty)
            Text(
              '周末课来自：${report.weekendCourseNames.join('、')}',
              style: TextStyle(fontSize: 11, height: 1.6, color: textSecondary),
            ),
          const Spacer(),
          Center(
            child: Column(
              children: [
                Text(
                  '长按识别，测测你的这学期有多硬核',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                QrImageView(
                  data: promoUrl,
                  size: 84,
                  backgroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.stars, required this.color});

  final int stars;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final dim = AppColors.divider(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i += 1)
          Icon(
            i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 14,
            color: i < stars ? color : dim,
          ),
      ],
    );
  }
}
