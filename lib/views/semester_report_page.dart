import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../services/semester_report.dart';

/// 学期报告：分数 + 评级 + 六维指标 + 徽章，可导出长图或 9:18 卡片分享。
///
/// 全部数据来自本地课表，不发请求、不涉及成绩、不做「击败全校 x%」
/// 这类没有数据支撑的对比。
class SemesterReportPage extends StatefulWidget {
  const SemesterReportPage({super.key});

  @override
  State<SemesterReportPage> createState() => _SemesterReportPageState();
}

/// 两个导出画布的宽度都是 360（逻辑像素），导出时按 3 倍放大即 1080 宽。
const double _posterWidth = 360;
const double _posterHeight = 720;

class _SemesterReportPageState extends State<SemesterReportPage> {
  /// 整页内容的截图边界（导出长图用）。
  final GlobalKey _longKey = GlobalKey();

  /// 9:18 卡片版的截图边界。
  final GlobalKey _cardKey = GlobalKey();
  bool _sharingLong = false;
  bool _sharingCard = false;

  /// 海报底部的引导二维码：指向移动端落地页。
  static const _promoUrl = 'https://m.njust.store';

  bool get _busy => _sharingLong || _sharingCard;

  /// 把某个 RepaintBoundary 截成 PNG 并系统分享。
  Future<void> _exportAndShare(
    GlobalKey key, {
    required String fileName,
  }) async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    // 长图可能有 2600+ 逻辑像素高，3 倍就是 8000 左右。部分 GPU 的最大
    // 纹理边长只有 8192，超了整个导出会直接失败，所以按最长边收口。
    final ratio = (8192 / boundary.size.longestSide).clamp(1.0, 3.0);
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            data.buffer.asUint8List(),
            name: fileName,
            mimeType: 'image/png',
          ),
        ],
        subject: '我的学期报告',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  /// 导出全量长图：把整份报告（含全部徽章）一次画完，而不是只截一屏。
  ///
  /// 做法是让页面本身就是一个 SingleChildScrollView + RepaintBoundary：
  /// 里面的内容是一个整体的 RenderBox，即使大半在视口外也会被完整绘制，
  /// 因此直接对 boundary 调 toImage 就能拿到整张长图。
  /// （放在 ListView 里不行：列表是懒构建的，视口外的分节根本没画。）
  Future<void> _shareLong() async {
    if (_busy) return;
    setState(() => _sharingLong = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await _exportAndShare(_longKey, fileName: '梨课程学期报告.png');
    } catch (_) {
      // 分享失败不打断浏览。
    } finally {
      if (mounted) setState(() => _sharingLong = false);
    }
  }

  Future<void> _shareCard() async {
    if (_busy) return;
    setState(() => _sharingCard = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await _exportAndShare(_cardKey, fileName: '梨课程学期报告卡片.png');
    } catch (_) {
      // 分享失败不打断浏览。
    } finally {
      if (mounted) setState(() => _sharingCard = false);
    }
  }

  Future<void> _copyText(SemesterReport report) async {
    await Clipboard.setData(ClipboardData(text: _plainText(report)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('文字版已复制，可直接粘贴到聊天里')),
    );
  }

  /// 纯文字版：发给不方便看图的地方（论坛、群公告、邮件）。
  String _plainText(SemesterReport report) {
    final buffer = StringBuffer()
      ..writeln('梨课程 · 我的学期课表评测')
      ..writeln('分数 ${report.score} ｜ 评级 ${report.grade} ${report.gradeAlias}'
          ' ｜ ${report.title}')
      ..writeln(report.comment)
      ..writeln('————')
      ..writeln('课程 ${report.courseCount} 门 ｜ 课节 ${report.totalSessions} 节'
          ' ｜ 学时 ${report.totalHoursText} 小时 ｜ ${report.weekCount} 周');
    for (final metric in report.metrics) {
      buffer.writeln(
        '${metric.label}：${metric.displayValue}（${metric.levelLabel}）',
      );
    }
    if (report.weekendCourseNames.isNotEmpty) {
      buffer.writeln('周末课来自：${report.weekendCourseNames.join('、')}');
    }
    buffer
      ..writeln('最忙一天：${report.busiestDayName}（${report.busiestDaySessions} 节）')
      ..writeln('常驻据点：${report.favoriteRoom}')
      ..writeln('————')
      ..writeln(
        '在梨课程「学期报告」里可以生成你自己的版本：https://m.njust.store',
      );
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final report = SemesterReport.fromCourses(
      AppScope.of(context).schedule.scheduleCourses,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('学期报告')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: RepaintBoundary(
          key: _longKey,
          child: Container(
            // 导出长图时这张画布就是最终图片，必须有不透明底色，
            // 否则 PNG 的背景是透明的，在部分相册里会显示成黑色。
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HeroCard(report: report),
                const SizedBox(height: 12),
                _StatGrid(report: report),
                const SizedBox(height: 12),
                _MetricCard(report: report),
                const SizedBox(height: 12),
                _WeekRhythmCard(report: report),
                const SizedBox(height: 12),
                _DayPartsCard(report: report),
                const SizedBox(height: 12),
                _WeeklyLoadCard(report: report),
                const SizedBox(height: 12),
                _PlaceCard(report: report),
                const SizedBox(height: 12),
                _CategoryCard(report: report),
                const SizedBox(height: 12),
                _BadgeCard(report: report),
                const SizedBox(height: 12),
                _FactCard(report: report),
                const SizedBox(height: 12),
                _CareCard(report: report),
                const SizedBox(height: 20),
                Text(
                  '卡片版预览',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 8),
                RepaintBoundary(
                  key: _cardKey,
                  child: AspectRatio(
                    // 竖版卡片，接近手机屏幕比例，适合直接发到聊天里看。
                    aspectRatio: 9 / 18,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: _posterWidth,
                        height: _posterHeight,
                        child: MediaQuery(
                          // 卡片是固定画布，跟随系统字号会直接溢出；这里锁死
                          // 缩放，保证 360×720 里排下的东西在哪台设备上都一样。
                          data: MediaQuery.of(context).copyWith(
                            textScaler: TextScaler.noScaling,
                          ),
                          child: _ReportPoster(
                            report: report,
                            promoUrl: _promoUrl,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '「导出长图」会把上面所有分节和全部徽章一次导出；'
                  '「卡片」是 1080×2160 的竖版海报。长按图片都能识别底部二维码。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: 16),
                _LongFooter(promoUrl: _promoUrl),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: report.isEmpty || _busy
                    ? null
                    : () => unawaited(_shareLong()),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accentDeep(context),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(_sharingLong ? '正在生成…' : '导出长图'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: report.isEmpty || _busy
                  ? null
                  : () => unawaited(_shareCard()),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 12,
                ),
              ),
              icon: const Icon(Icons.crop_portrait_rounded, size: 18),
              label: const Text('卡片'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed:
                  report.isEmpty ? null : () => unawaited(_copyText(report)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              ),
              child: const Icon(Icons.copy_all_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// 通用分节卡片。
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const Spacer(),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary(context),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// 顶部：分数、评级、称号、总评。
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${report.score}',
                style: TextStyle(
                  fontSize: 56,
                  height: 0.95,
                  fontWeight: FontWeight.w900,
                  color: primary,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '分',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${report.grade} · ${report.gradeAlias}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            report.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            report.titleNote,
            style: TextStyle(fontSize: 11.5, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            report.comment,
            style: TextStyle(fontSize: 12.5, height: 1.6, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 四个核心数字。
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[
      ('课程', '${report.courseCount} 门'),
      ('课节', '${report.totalSessions} 节'),
      ('学时', '${report.totalHoursText} h'),
      ('学期', '${report.weekCount} 周'),
    ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i += 1) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Text(
                    items[i].$2,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    items[i].$1,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 六维受苦指标。
class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return _SectionCard(
      title: '六维受苦指标',
      subtitle: '共 ${report.levelTotal}/18',
      child: Column(
        children: [
          for (final metric in report.metrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(
                          metric.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      _Stars(stars: metric.stars, color: primary),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          metric.levelLabel,
                          style: TextStyle(fontSize: 10, color: primary),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        metric.displayValue,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    metric.detail,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 一周的节奏：周一到周日各自的课节数。
class _WeekRhythmCard extends StatelessWidget {
  const _WeekRhythmCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textSecondary = AppColors.textSecondary(context);
    final empty = report.emptyWeekdayNames;
    final points = report.dayLoad;
    final maxSessions = points.isEmpty
        ? 0
        : points
            .map((point) => point.sessions)
            .reduce((a, b) => a > b ? a : b);
    return _SectionCard(
      title: '一周的节奏',
      subtitle: '有课 ${report.activeDayCount} 天',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 76,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final point in points)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            point.sessions == 0 ? '' : '${point.sessions}',
                            style: TextStyle(fontSize: 9, color: textSecondary),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            height: maxSessions == 0
                                ? 2
                                : (point.sessions / maxSessions) * 48 + 2,
                            decoration: BoxDecoration(
                              color: point.isWeekend
                                  ? primary.withValues(alpha: 0.35)
                                  : primary,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final point in points)
                Expanded(
                  child: Text(
                    point.name.replaceFirst('周', ''),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      color: point.isWeekend ? primary : textSecondary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            empty.isEmpty
                ? '周一到周五每天都有课，工作日没有整块的空白。'
                : '${empty.join('、')}整天没课，这一周被切出一块整休。',
            style: TextStyle(fontSize: 11.5, height: 1.45, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 一天的分布：上午 / 下午 / 晚上。
class _DayPartsCard extends StatelessWidget {
  const _DayPartsCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final total = report.morningSessions +
        report.afternoonSessions +
        report.nightSessions;
    return _SectionCard(
      title: '一天怎么过',
      subtitle: '${report.earliestStartText} → ${report.latestEndText}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Row(
              children: [
                for (final (count, alpha) in [
                  (report.morningSessions, 1.0),
                  (report.afternoonSessions, 0.65),
                  (report.nightSessions, 0.35),
                ])
                  if (total > 0 && count > 0)
                    Expanded(
                      flex: count,
                      child: Container(
                        height: 10,
                        color: primary.withValues(alpha: alpha),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MiniStat(label: '上午', value: '${report.morningSessions} 节'),
              ),
              Expanded(
                child: _MiniStat(label: '下午', value: '${report.afternoonSessions} 节'),
              ),
              Expanded(
                child: _MiniStat(label: '晚上', value: '${report.nightSessions} 节'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '最常上课的是${report.peakSectionText}，'
            '${report.earliestStartText == '—' ? '整学期没有早课。' : '最早 ${report.earliestStartText} 就要到教室。'}',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 每周强度曲线。
class _WeeklyLoadCard extends StatelessWidget {
  const _WeeklyLoadCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final dim = AppColors.divider(context);
    final points = report.weeklyLoad;
    final maxSessions = points.isEmpty
        ? 0
        : points
            .map((point) => point.sessions)
            .reduce((a, b) => a > b ? a : b);
    return _SectionCard(
      title: '每周强度',
      subtitle: points.isEmpty
          ? ''
          : '最忙第 ${report.busiestWeek} 周 · ${report.busiestWeekSessions} 节',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 84,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final point in points)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Container(
                        height: maxSessions == 0
                            ? 2
                            : (point.sessions / maxSessions) * 76 + 2,
                        decoration: BoxDecoration(
                          color: point.week == report.busiestWeek
                              ? primary
                              : primary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '第 1 周',
                style: TextStyle(fontSize: 10, color: dim),
              ),
              const Spacer(),
              Text(
                '第 ${report.weekCount} 周',
                style: TextStyle(fontSize: 10, color: dim),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '最轻的是第 ${report.lightestWeek} 周（${report.lightestWeekSessions} 节）；'
            '柱子高低差得越多，说明学期节奏越不均匀。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 据点与奔波。
class _PlaceCard extends StatelessWidget {
  const _PlaceCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textSecondary = AppColors.textSecondary(context);
    return _SectionCard(
      title: '据点与奔波',
      subtitle: '${report.buildingCount} 栋楼 · 换楼 ${report.crossBuildingCount} 次',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final room in report.topRooms)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 108,
                    child: Text(
                      room.room,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: room.share.clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: AppColors.divider(context),
                        valueColor: AlwaysStoppedAnimation<Color>(primary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${(room.share * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            report.topRooms.isEmpty
                ? '课表里没有填上课地点，无法统计据点。'
                : '${report.topRooms.first.room} 是你待得最久的地方，占了 '
                    '${(report.topRooms.first.share * 100).round()}% 的课。',
            style: TextStyle(fontSize: 11.5, height: 1.45, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 课程构成。
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    return _SectionCard(
      title: '课程成分',
      subtitle: '${report.categories.length} 类 · ${report.teacherCount} 位老师',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final category in report.categories)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      category.name,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: category.share.clamp(0.0, 1.0),
                        minHeight: 6,
                        backgroundColor: AppColors.divider(context),
                        valueColor: AlwaysStoppedAnimation<Color>(primary),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${category.sessions} 节',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 徽章墙。
class _BadgeCard extends StatelessWidget {
  const _BadgeCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    return _SectionCard(
      title: '称号墙',
      subtitle: '${report.badges.length} 枚',
      child: Column(
        children: [
          for (final badge in report.badges)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      _badgeIcon(badge.icon),
                      size: 16,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          badge.name,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          badge.detail,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 数字冷知识。
class _FactCard extends StatelessWidget {
  const _FactCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    return _SectionCard(
      title: '换算一下',
      subtitle: '全部按自己的课表算',
      child: Column(
        children: [
          for (final fact in report.facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 58,
                    child: Text(
                      fact.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fact.value,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          fact.note,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 结尾几句话：不是建议，只是说两句人话。
class _CareCard extends StatelessWidget {
  const _CareCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final care in report.care)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    care.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    care.body,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.65,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 海报画布：固定 360×720，内容随数据变化，缺项自动消失。
class _ReportPoster extends StatelessWidget {
  const _ReportPoster({required this.report, required this.promoUrl});

  final SemesterReport report;
  final String promoUrl;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final divider = AppColors.divider(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(24),
      ),
      child: FittedBox(
        // 徽章是「有多少放多少」，条数一多会把固定画布撑高；这里兜底缩放，
        // 宁可整体小一点，也不让内容被裁掉或溢出。
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: _posterWidth - 40,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(
            children: [
              Text(
                '梨课程 · 学期课表评测',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${report.weekCount} 周',
                style: TextStyle(fontSize: 11, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${report.score}',
                style: TextStyle(
                  fontSize: 58,
                  height: 0.9,
                  fontWeight: FontWeight.w900,
                  color: primary,
                ),
              ),
              const SizedBox(width: 3),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '分',
                  style: TextStyle(fontSize: 11, color: textSecondary),
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    report.grade,
                    style: TextStyle(
                      fontSize: 26,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    report.gradeAlias,
                    style: TextStyle(fontSize: 10.5, color: textSecondary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            report.title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            report.comment,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Divider(height: 1, thickness: 1, color: divider)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '六维受苦指数',
                  style: TextStyle(fontSize: 10, color: textSecondary),
                ),
              ),
              Expanded(child: Divider(height: 1, thickness: 1, color: divider)),
            ],
          ),
          const SizedBox(height: 10),
          for (final metric in report.metrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(
                      metric.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  _Stars(stars: metric.stars, color: primary, size: 11),
                  const Spacer(),
                  Text(
                    metric.displayValue,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              // 徽章有多少放多少，不做截断。
              for (final badge in report.badges)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge.name,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${report.busiestDayName}最忙（${report.busiestDaySessions} 节）'
            ' · 常驻 ${report.favoriteRoom}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: textSecondary),
          ),
          const SizedBox(height: 14),
          Center(
            child: Column(
              children: [
                Text(
                  '长按识别，测测你的这学期有多硬核',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                QrImageView(
                  data: promoUrl,
                  size: 74,
                  backgroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 长图底部：引导二维码。
class _LongFooter extends StatelessWidget {
  const _LongFooter({required this.promoUrl});

  final String promoUrl;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            '长按识别，测测你的这学期有多硬核',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          QrImageView(
            data: promoUrl,
            size: 92,
            backgroundColor: Colors.white,
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 8),
          Text(
            '梨课程 · 学期报告',
            style: TextStyle(fontSize: 10, color: textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.stars, required this.color, this.size = 13});

  final int stars;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dim = AppColors.divider(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i += 1)
          Icon(
            i < stars ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i < stars ? color : dim,
          ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(context),
          ),
        ),
      ],
    );
  }
}

IconData _badgeIcon(ReportBadgeIcon icon) {
  return switch (icon) {
    ReportBadgeIcon.alarm => Icons.alarm_rounded,
    ReportBadgeIcon.link => Icons.link_rounded,
    ReportBadgeIcon.stairs => Icons.stairs_rounded,
    ReportBadgeIcon.calendar => Icons.calendar_month_rounded,
    ReportBadgeIcon.moon => Icons.nightlight_round,
    ReportBadgeIcon.coffee => Icons.local_cafe_rounded,
    ReportBadgeIcon.seat => Icons.event_seat_rounded,
    ReportBadgeIcon.bolt => Icons.bolt_rounded,
    ReportBadgeIcon.cake => Icons.cake_rounded,
    ReportBadgeIcon.sword => Icons.gavel_rounded,
  };
}
