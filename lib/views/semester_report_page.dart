import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_block_data.dart';
import '../services/course_category_catalog.dart';
import '../services/export_delivery.dart';
import '../services/image_save_service.dart';
import '../services/semester_report.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';

/// 学期报告：分数 + 评级 + 六维指标 + 徽章，可导出整页长图分享。
///
/// 全部数据来自本地课表，不发请求、不涉及成绩、不做「击败全校 x%」
/// 这类没有数据支撑的对比。
class SemesterReportPage extends StatefulWidget {
  const SemesterReportPage({super.key});

  @override
  State<SemesterReportPage> createState() => _SemesterReportPageState();
}

/// 报告里的一个可导出区块。
///
/// 顺序即页面与导出图的顺序；「称号墙」是简短版默认带的亮点区块，
/// 所以它虽然排在第八，却属于默认勾选。
enum _ReportSection {
  hero('学期总评'),
  stats('课程节次统计'),
  dependency('上课重度依赖'),
  weekRhythm('一周的节奏'),
  dayParts('一天怎么过'),
  weeklyLoad('每周强度'),
  places('据点与奔波'),
  categories('课程成分'),
  badges('称号墙'),
  facts('换算一下'),
  care('关心提示');

  const _ReportSection(this.label);

  final String label;

  /// 简短版默认导出这四块：顶部总评、四格统计、六维指标、称号墙。
  static const defaultSelection = <_ReportSection>{
    hero,
    stats,
    dependency,
    badges,
  };
}

/// 导出面板的选择结果。
class _ExportChoice {
  const _ExportChoice({
    required this.sections,
    required this.showIdentity,
    required this.delivery,
  });

  final Set<_ReportSection> sections;
  final bool showIdentity;
  final ExportDelivery delivery;
}

class _SemesterReportPageState extends State<SemesterReportPage> {
  /// 整页内容的截图边界（导出长图用）。
  final GlobalKey _longKey = GlobalKey();

  /// 正文滚动位置。
  ///
  /// 导出时正文会临时变短（只剩所选区块），框架会把 offset 收窄；
  /// 结束时靠它把用户原来看到的位置放回去，避免导出完页面莫名其妙跳走。
  final ScrollController _scroll = ScrollController();

  bool _sharingLong = false;

  /// 导出期间只渲染这些区块；null 表示正常浏览（渲染全部）。
  ///
  /// 做法是让同一个 [RepaintBoundary] 临时换成「只含所选区块」的内容再截图，
  /// 而不是另建离屏视图：离屏布局在滚动容器里不可靠，截出来容易是空白。
  Set<_ReportSection>? _exportSections;

  /// 导出时是否带姓名与学号；取面板里的选择，与页面上的显示开关互不影响。
  bool _exportShowIdentity = true;

  /// 页面底部的引导二维码：指向移动端落地页。
  static const _promoUrl = 'https://m.njust.store';

  /// 课程类别映射库；加载完成前为 null，报告先按关键词规则出结果。
  CourseCategoryCatalog? _catalog;

  /// 姓名与学号是否出现在报告与导出图里。
  ///
  /// 「隐藏」是**整行消失**，不做 `张*` / `2021****1234` 这类遮罩：遮罩本身
  /// 仍然暴露长度、学校和班级信息，截图被转发时用户要的是「一点看不见」。
  bool _showIdentity = true;

  /// 正在查看的学期；null 表示跟随 App 当前学期。
  ///
  /// 学期切换**只作用于这份报告**——课表页、桌面小组件、课前提醒继续用当前
  /// 学期的数据。用户可能正在上课，不能因为看一眼往期报告就把全局切走。
  String? _viewSemester;

  /// [_viewSemester] 对应的课程（从教务单独拉取，不写回全局缓存）。
  List<CourseBlockData>? _viewCourses;

  /// 已拉取过的学期课表，来回切换不必重复请求。
  final Map<String, List<CourseBlockData>> _semesterCache = {};
  bool _loadingSemester = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCatalog());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    final catalog = await CourseCategoryCatalog.load();
    if (!mounted) return;
    setState(() => _catalog = catalog);
  }

  bool get _busy => _sharingLong;

  /// 等画布真正画完一帧。
  ///
  /// `endOfFrame` 只保证「这一帧结束」；对一个还在 `debugNeedsPaint` 的边界调
  /// `toImage` 会拿到空层（debug 下直接断言失败）。最多等三帧，正常情况第一次
  /// 就够。
  Future<void> _waitPainted(GlobalKey key) async {
    for (var i = 0; i < 3; i += 1) {
      await WidgetsBinding.instance.endOfFrame;
      final object = key.currentContext?.findRenderObject();
      if (object is RenderRepaintBoundary && !object.debugNeedsPaint) return;
    }
  }

  /// 把整页截成 PNG，再按面板里的选择保存或系统分享。
  Future<void> _exportAndDeliver(
    GlobalKey key, {
    required String fileName,
    required ExportDelivery delivery,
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
    final bytes = data.buffer.asUint8List();
    if (delivery == ExportDelivery.save) {
      final saved = await saveImageToGallery(
        bytes: bytes,
        fileName: fileName,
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
                onPressed: () => unawaited(_shareBytes(bytes, fileName)),
              )
            : null,
      );
    } else {
      await _shareBytes(bytes, fileName);
    }
  }

  Future<void> _shareBytes(Uint8List bytes, String fileName) async {
    if (!mounted) return;
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, name: fileName, mimeType: 'image/png')],
          fileNameOverrides: [fileName],
          subject: '我的学期报告',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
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

  /// 导出整页长图：把整份报告（含全部徽章）一次画完，而不是只截一屏。
  ///
  /// 做法是让页面本身就是一个 SingleChildScrollView + RepaintBoundary：
  /// 里面的内容是一个整体的 RenderBox，即使大半在视口外也会被完整绘制，
  /// 因此直接对 boundary 调 toImage 就能拿到整张图。
  /// （放在 ListView 里不行：列表是懒构建的，视口外的分节根本没画。）
  /// 导出图片：先让用户挑区块与是否带姓名学号，再按选择重排正文截图。
  ///
  /// 简短版只是「少画几块」，仍复用整页那一次截图：临时把正文换成所选区块，
  /// 等一帧画完就截图，随后恢复。用户全程看到的是遮罩，不会看到页面塌下去。
  Future<void> _shareLong() async {
    if (_busy) return;
    final choice = await showAppSheet<_ExportChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.card(context),
      builder: (_) => _ExportSheet(showIdentity: _showIdentity),
    );
    if (choice == null || !mounted) return;
    final savedOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    setState(() {
      _sharingLong = true;
      _exportSections = choice.sections;
      _exportShowIdentity = choice.showIdentity;
    });
    try {
      await _waitPainted(_longKey);
      await _exportAndDeliver(
        _longKey,
        fileName: '梨课程学期报告.png',
        delivery: choice.delivery,
      );
    } catch (error) {
      if (mounted) {
        AppToast.show(
          context,
          choice.delivery == ExportDelivery.save
              ? '保存图片失败：$error'
              : '分享图片失败：$error',
          error: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _sharingLong = false;
          _exportSections = null;
        });
        // 正文变短时 offset 可能已被收窄，下一帧把浏览位置放回去。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          final target = savedOffset.clamp(
            0.0,
            _scroll.position.maxScrollExtent,
          );
          if ((_scroll.offset - target).abs() > 1) {
            _scroll.jumpTo(target);
          }
        });
      }
    }
  }

  /// 切换**这份报告**查看的学期。
  ///
  /// 不碰 App 的当前学期：用户可能正在上课，课表页、桌面小组件、课前提醒都
  /// 必须继续按当前学期走。实现上是单独向教务要一次该学期的课表，拉完立刻
  /// 把教务会话的学期切回去（见 [ScheduleRepository.fetchSemesterForReport]）。
  Future<void> _pickSemester() async {
    final scope = AppScope.of(context);
    if (!scope.schedule.isLoggedIn) {
      _snack('登录教务后才能查看其他学期的报告');
      return;
    }
    final names = scope.schedule.semesterNames;
    if (names.length <= 1) {
      _snack('教务只返回了一个学期，暂无可切换项');
      return;
    }
    final picked = await showAppSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.card(context),
      builder: (_) => _SemesterSheet(
        names: names,
        current: _viewSemester ?? scope.schedule.semesterName,
      ),
    );
    if (picked == null || !mounted) return;
    await _showSemester(scope, picked);
  }

  /// 把报告切到 [semester]。当前学期直接用全局数据，往期先查本次会话的缓存。
  Future<void> _showSemester(AppDependencies scope, String semester) async {
    final current = scope.schedule.semesterName;
    if (semester == (_viewSemester ?? current)) return;

    if (semester == current) {
      setState(() {
        _viewSemester = null;
        _viewCourses = null;
      });
      return;
    }

    final cached = _semesterCache[semester];
    if (cached != null) {
      setState(() {
        _viewSemester = semester;
        _viewCourses = cached;
      });
      return;
    }

    setState(() => _loadingSemester = true);
    try {
      final courses = await scope.schedule.fetchSemesterForReport(semester);
      if (!mounted) return;
      _semesterCache[semester] = courses;
      setState(() {
        _viewSemester = semester;
        _viewCourses = courses;
      });
    } catch (error) {
      if (!mounted) return;
      _snack(
        '读取 $semester 失败：'
        '${error.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _loadingSemester = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    // 课表或登录态一变（例如切换学期、同步完成），整页要跟着重算。
    return ListenableBuilder(
      listenable: Listenable.merge([scope.schedule, scope.session]),
      builder: (context, _) {
        final currentSemester = scope.schedule.semesterName;
        final viewingOther =
            _viewSemester != null && _viewSemester != currentSemester;
        final report = SemesterReport.fromCourses(
          viewingOther
              ? (_viewCourses ?? const <CourseBlockData>[])
              : scope.schedule.scheduleCourses,
          categoryCatalog: _catalog,
        );
        final identity = _ReportIdentity(
          name: scope.schedule.studentName,
          studentId: scope.account.lastLoginStudentId,
          semester: _viewSemester ?? currentSemester,
          showPerson: _showIdentity,
        );
        return _buildScaffold(context, report, identity);
      },
    );
  }

  /// 导出时按面板里的选择决定是否露姓名；正常浏览按页面上的开关。
  _ReportIdentity _exportIdentity(_ReportIdentity identity) {
    if (!_sharingLong || identity.showPerson == _exportShowIdentity) {
      return identity;
    }
    return _ReportIdentity(
      name: identity.name,
      studentId: identity.studentId,
      semester: identity.semester,
      showPerson: _exportShowIdentity,
    );
  }

  /// 按 [sections] 组装正文。正常浏览传全部；导出时传面板里勾选的那些。
  List<Widget> _buildSections(
    SemesterReport report,
    _ReportIdentity identity,
    Set<_ReportSection> sections,
  ) {
    final items = <Widget>[];
    void add(Widget widget) {
      if (items.isNotEmpty) items.add(const SizedBox(height: 12));
      items.add(widget);
    }

    if (sections.contains(_ReportSection.hero)) {
      add(
        _HeroCard(
          report: report,
          identity: identity,
          onSwitchSemester: () => unawaited(_pickSemester()),
        ),
      );
    }
    // 空课表时只留顶部卡 + 一句「先去同步课表」，其余分节全部跳过：
    // 六维、节奏、据点这些卡片在没有课时会算出「周一到周五每天都有课」
    // 「无法统计据点」这类与事实相反的话。
    if (!report.isEmpty) {
      if (sections.contains(_ReportSection.stats)) {
        add(_StatGrid(report: report));
      }
      if (sections.contains(_ReportSection.dependency)) {
        add(_MetricCard(report: report));
      }
      if (sections.contains(_ReportSection.weekRhythm)) {
        add(_WeekRhythmCard(report: report));
      }
      if (sections.contains(_ReportSection.dayParts)) {
        add(_DayPartsCard(report: report));
      }
      if (sections.contains(_ReportSection.weeklyLoad)) {
        add(_WeeklyLoadCard(report: report));
      }
      if (sections.contains(_ReportSection.places)) {
        add(_PlaceCard(report: report));
      }
      if (sections.contains(_ReportSection.categories)) {
        add(_CategoryCard(report: report));
      }
      if (sections.contains(_ReportSection.badges)) {
        add(_BadgeCard(report: report));
      }
      if (sections.contains(_ReportSection.facts)) {
        add(_FactCard(report: report));
      }
    }
    if (sections.contains(_ReportSection.care)) {
      add(_CareCard(report: report));
    }
    // 落款不是内容，不进勾选项：无论导出哪几块，末尾都带上。
    if (items.isNotEmpty) items.add(const SizedBox(height: 16));
    items.add(_LongFooter(promoUrl: _promoUrl));
    return items;
  }

  Widget _buildScaffold(
    BuildContext context,
    SemesterReport report,
    _ReportIdentity identity,
  ) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('学期报告'),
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
        ],
      ),
      // 切换学期要等一次教务往返（几秒），期间先摆一份同形状的骨架，
      // 和失物招领 / 师生服务平台的做法一致，不让页面看起来是空的。
      body: _loadingSemester
          ? const _ReportSkeleton()
          : Stack(
              children: [
                SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: RepaintBoundary(
                    key: _longKey,
                    child: Container(
                      // 导出长图时这张画布就是最终图片，必须有不透明底色，
                      // 否则 PNG 的背景是透明的，在部分相册里会显示成黑色。
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _buildSections(
                          report,
                          _exportIdentity(identity),
                          _exportSections ?? _ReportSection.values.toSet(),
                        ),
                      ),
                    ),
                  ),
                ),
                // 遮罩在截图边界之外：不会被截进图里，同时挡住正文临时变短的闪动。
                if (_sharingLong)
                  const Positioned.fill(child: _ExportingOverlay()),
              ],
            ),
      // 导出入口只有这一处：全宽主按钮，和发布页 / 提交页的底部按钮同一套样式。
      // 之前这里是「导出 + 复制图标」两个按钮、AppBar 右上还挂了一个分享图标，
      // 同一个动作三个入口，反而让人不知道点哪个。
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: report.isEmpty || _busy || _loadingSemester
                ? null
                : () => unawaited(_shareLong()),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentButtonSurface(context),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('导出图片'),
          ),
        ),
      ),
    );
  }
}

/// 报告抬头：姓名（含学号）、学期。
///
/// 姓名与学号可以被整行关掉（见 [_SemesterReportPageState._showIdentity]）；
/// 学期不参与隐藏——它不是个人隐私，反而是这份报告的解释前提。
class _ReportIdentity {
  const _ReportIdentity({
    required this.name,
    required this.studentId,
    required this.semester,
    required this.showPerson,
  });

  final String? name;
  final String? studentId;
  final String? semester;

  /// 姓名与学号是否出现。
  final bool showPerson;

  String get personName => (name ?? '').trim();

  String get personId => (studentId ?? '').trim();

  /// 抬头里真正显示的那一段。
  ///
  /// 教务顶部菜单返回的姓名本身就带学号（`张三（2021123456）`），所以**不再**
  /// 额外拼「学号 xxx」——以前两处并列显示，同一个号码出现两遍。姓名取不到时
  /// 才退回学号，避免整行空着。
  String get personLabel => personName.isNotEmpty ? personName : personId;

  /// 两者都空或者用户关掉了显示 —— 这一行整体不渲染，不留占位。
  bool get hasPerson => showPerson && personLabel.isNotEmpty;

  String get semesterLabel {
    final value = (semester ?? '').trim();
    return value.isEmpty ? '当前学期' : value;
  }
}

/// 学期胶囊：点开切换学期。
class _SemesterChip extends StatelessWidget {
  const _SemesterChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    // Ink 而不是 Container：水波纹要画在底色之上，否则被不透明底盖住看不见。
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_note_rounded, size: 13, color: primary),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.expand_more_rounded, size: 15, color: primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 学期选择面板。
class _SemesterSheet extends StatelessWidget {
  const _SemesterSheet({required this.names, required this.current});

  final List<String> names;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '选择学期',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '切换只影响这份报告：课表页、桌面小组件与课前提醒都不会变。',
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: names.length,
              itemBuilder: (context, index) {
                final name = names[index];
                final selected = name == current;
                return ListTile(
                  dense: true,
                  title: Text(
                    name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? primary : textPrimary,
                    ),
                  ),
                  trailing: selected
                      ? Icon(Icons.check_rounded, size: 18, color: primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(name),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// 通用分节卡片。
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, this.subtitle, required this.child});

  final String title;
  final String? subtitle;
  final Widget child;

  /// 卡片标题右侧的副标题可能很长（「共 12/18 · 2026-11 规则」），系统字号放大后
  /// 一行放不下；[Flexible] 让它可压缩并省略，而不是让整行溢出。外层 [Row] 由
  /// [AppSectionCard] 提供，`Flexible` 必须是它的直接子节点。
  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return AppSectionCard(
      title: title,
      density: AppSectionDensity.compact,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      trailing: subtitle == null
          ? null
          : Flexible(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
      child: child,
    );
  }
}

/// 顶部：分数、评级、称号、总评。
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.report,
    required this.identity,
    required this.onSwitchSemester,
  });

  final SemesterReport report;
  final _ReportIdentity identity;
  final VoidCallback onSwitchSemester;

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
          // 抬头：姓名 + 学号（可整行隐藏），下面一行是学期。
          if (identity.hasPerson) ...[
            Row(
              children: [
                // 姓名没取到就留空，不编「同学」这种占位——报告是要发出去的。
                // 教务返回的姓名自带学号（`张三（2021123456）`），这里只显示
                // 这一段，不再另起一行拼「学号 xxx」把号码说两遍。
                Expanded(
                  child: identity.personLabel.isEmpty
                      ? const SizedBox.shrink()
                      : Text(
                          identity.personLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          _SemesterChip(label: identity.semesterLabel, onTap: onSwitchSemester),
          const SizedBox(height: 14),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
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
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: textSecondary,
            ),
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
///
/// 一整张卡片包住四个格子，而不是四块各自为政的小色块：格子底色以前用的是
/// `cardSoft`（#F7F4FF），和页面底色（#F8F4FF）几乎同色，看起来就是「14 门
/// 278 节」这行数字直接飘在背景上、没有卡片包裹。现在和上下分节共用
/// `AppColors.card` + 同款圆角，格与格之间用分隔线断开。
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
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i += 1) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 26,
                color: AppColors.divider(context),
              ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    items[i].$2,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 3),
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
          ],
        ],
      ),
    );
  }
}

/// 上课重度依赖。
class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.report});

  final SemesterReport report;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return _SectionCard(
      title: '上课重度依赖',
      subtitle: '共 ${report.levelTotal}/18 · ${SemesterReport.rulesVersion} 规则',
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
        : points.map((point) => point.sessions).reduce((a, b) => a > b ? a : b);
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
                : '${empty.join('、')}整天没课，这一周留出了一整段空闲。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: textSecondary,
            ),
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
    final total =
        report.morningSessions +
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
                child: _MiniStat(
                  label: '上午',
                  value: '${report.morningSessions} 节',
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: '下午',
                  value: '${report.afternoonSessions} 节',
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: '晚上',
                  value: '${report.nightSessions} 节',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '最常上课的是${report.peakSectionText}，'
            '${report.earliestStartText == '—' ? '整学期没有早课。' : '最早 ${report.earliestStartText} 就要进教室。'}',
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
        : points.map((point) => point.sessions).reduce((a, b) => a > b ? a : b);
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
              Text('第 1 周', style: TextStyle(fontSize: 10, color: dim)),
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
            '柱子高低差得越大，说明这学期忙碌的节奏越不均匀。',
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
      subtitle:
          '${report.buildingCount} 栋楼 · 换楼 ${report.crossBuildingCount} 次',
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
                ? '课表里没有填上课地点，暂时统计不到常去教室。'
                : '${report.topRooms.first.room} 是你待得最久的地方，占了 '
                      '${(report.topRooms.first.share * 100).round()}% 的课。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: textSecondary,
            ),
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
            '扫码下载梨课程，看看你这学期的课表有多硬核',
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
            size: 13,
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

/// 切换学期时的骨架。
///
/// 换学期要等一次教务往返（几秒），期间如果把上一份报告继续摆着，用户会以为
/// 切换没生效；整页清空又显得像坏了。这里按真实分节的形状铺一层灰块
/// （顶部大卡 + 四个数字 + 三张分节卡），和失物招领 / 师生服务平台的
/// `ListSkeleton` 同一套做法：静态、不闪、深色下同样可读。
class _ReportSkeleton extends StatelessWidget {
  const _ReportSkeleton();

  @override
  Widget build(BuildContext context) {
    // 骨架只是装饰：读屏时合成一句「正在加载」，别把每条灰块都念出来。
    return Semantics(
      label: '正在加载',
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: const [
              _SkeletonBlock(
                height: 158,
                radius: 20,
                lines: [
                  _SkeletonLine(width: 96, height: 16, radius: 5),
                  _SkeletonLine(
                    width: 92,
                    height: 26,
                    radius: 999,
                    gapBefore: 8,
                  ),
                  _SkeletonLine(
                    width: 132,
                    height: 50,
                    radius: 10,
                    gapBefore: 16,
                  ),
                  _SkeletonLine(width: 200, height: 14, gapBefore: 14),
                  _SkeletonLine(width: 148, height: 12, gapBefore: 8),
                ],
              ),
              SizedBox(height: 12),
              _SkeletonBlock(
                height: 70,
                radius: 18,
                lines: [
                  _SkeletonLine(width: double.infinity, height: 40, radius: 8),
                ],
              ),
              SizedBox(height: 12),
              _SkeletonBlock(
                height: 150,
                radius: 18,
                lines: [
                  _SkeletonLine(width: 96, height: 14, radius: 5),
                  _SkeletonLine(
                    width: double.infinity,
                    height: 12,
                    gapBefore: 14,
                  ),
                  _SkeletonLine(width: 232, height: 12, gapBefore: 8),
                  _SkeletonLine(width: 176, height: 12, gapBefore: 8),
                  _SkeletonLine(width: 208, height: 12, gapBefore: 8),
                ],
              ),
              SizedBox(height: 12),
              _SkeletonBlock(
                height: 132,
                radius: 18,
                lines: [
                  _SkeletonLine(width: 88, height: 14, radius: 5),
                  _SkeletonLine(
                    width: double.infinity,
                    height: 12,
                    gapBefore: 14,
                  ),
                  _SkeletonLine(width: 196, height: 12, gapBefore: 8),
                  _SkeletonLine(width: 240, height: 12, gapBefore: 8),
                ],
              ),
              SizedBox(height: 12),
              _SkeletonBlock(
                height: 120,
                radius: 18,
                lines: [
                  _SkeletonLine(width: 104, height: 14, radius: 5),
                  _SkeletonLine(
                    width: double.infinity,
                    height: 12,
                    gapBefore: 14,
                  ),
                  _SkeletonLine(width: 216, height: 12, gapBefore: 8),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 骨架里的一张卡片：白底 + 圆角，里面按 [_SkeletonLine] 堆灰条。
class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    required this.height,
    required this.radius,
    required this.lines,
  });

  final double height;
  final double radius;
  final List<_SkeletonLine> lines;

  @override
  Widget build(BuildContext context) {
    final barColor = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.12);
    return Container(
      // 高度只作下限：灰条加起来比它高就自然长高，不会撑破卡片。
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: EdgeInsets.only(top: line.gapBefore),
              child: Container(
                width: line.width,
                height: line.height,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(line.radius),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 一根灰条。宽度给 `double.infinity` 时铺满卡片内容宽度。
class _SkeletonLine {
  const _SkeletonLine({
    required this.width,
    required this.height,
    this.radius = 4,
    this.gapBefore = 0,
  });

  final double width;
  final double height;
  final double radius;
  final double gapBefore;
}

/// 导出内容选择面板：勾选要出现在图片里的区块，并决定是否带姓名与学号。
///
/// 默认就是简短版（顶部总评、课程节次统计、上课重度依赖、称号墙），
/// 想导整页自己全选即可，不需要再分「完整版 / 简短版」两个入口。
class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.showIdentity});

  /// 初值取页面上当前的显示状态，用户可在面板里单独改。
  final bool showIdentity;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  late final Set<_ReportSection> _selected = {
    ..._ReportSection.defaultSelection,
  };
  late bool _showIdentity = widget.showIdentity;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.accentDeep(context);
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final canExport = _selected.isNotEmpty;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '导出内容',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '默认是简短版，可自行增减区块。',
                    style: TextStyle(fontSize: 11.5, color: textSecondary),
                  ),
                ],
              ),
            ),
            SwitchListTile.adaptive(
              dense: true,
              value: _showIdentity,
              onChanged: (value) => setState(() => _showIdentity = value),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('显示姓名与学号', style: TextStyle(fontSize: 13.5)),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (final section in _ReportSection.values)
                    CheckboxListTile.adaptive(
                      dense: true,
                      value: _selected.contains(section),
                      onChanged: (value) => setState(() {
                        if (value ?? false) {
                          _selected.add(section);
                        } else {
                          _selected.remove(section);
                        }
                      }),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      title: Text(
                        section.label,
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!canExport)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '至少选一项',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: textSecondary),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: canExport
                        ? () => Navigator.of(context).pop(
                            _ExportChoice(
                              sections: {..._selected},
                              showIdentity: _showIdentity,
                              delivery: ExportDelivery.save,
                            ),
                          )
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('保存图片'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: canExport
                        ? () => Navigator.of(context).pop(
                            _ExportChoice(
                              sections: {..._selected},
                              showIdentity: _showIdentity,
                              delivery: ExportDelivery.share,
                            ),
                          )
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('分享图片'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 生成图片时的遮罩。
///
/// 导出会把正文临时换成所选区块，遮罩用不透明底色盖住这次变化，
/// 用户只看到「正在生成」，不会看到页面塌下去又弹回来。
class _ExportingOverlay extends StatelessWidget {
  const _ExportingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.accentDeep(context),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '正在生成图片…',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
