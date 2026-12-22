import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/account_navigation.dart';
import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_outline.dart';
import '../models/course_outline_progress.dart';
import '../services/course_outline_service.dart';
import '../services/external_link_service.dart';
import '../services/official_course_outline_service.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_refresh_view.dart';
import '../widgets/bottom_safe_area.dart';

enum CourseOutlineDataSource { official, mirror }

/// 课程大纲详情：默认读取 `kcdg.njust.store`，可切换到学校官方页面。
class CourseOutlinePage extends StatefulWidget {
  const CourseOutlinePage({
    super.key,
    required this.courseCode,
    this.courseName = '',
    this.service,
    this.officialService,
    this.initialDataSource = CourseOutlineDataSource.mirror,
  });

  final String courseCode;
  final String courseName;
  final CourseOutlineService? service;
  final OfficialCourseOutlineService? officialService;
  final CourseOutlineDataSource initialDataSource;

  @override
  State<CourseOutlinePage> createState() => _CourseOutlinePageState();
}

class _CourseOutlinePageState extends State<CourseOutlinePage> {
  late final CourseOutlineService _service =
      widget.service ??
      AppScope.maybeOf(context)?.courseOutlines ??
      CourseOutlineService.shared;
  late final OfficialCourseOutlineService? _officialService =
      widget.officialService ??
      AppScope.maybeOf(context)?.officialCourseOutlines;
  late Future<CourseOutlineData> _future = _load();
  late CourseOutlineDataSource _dataSource = widget.initialDataSource;
  bool _openingBrowser = false;

  /// 官方链路当前走到哪一步。null 表示还没开始推步骤（或走的是镜像）。
  CourseOutlineStep? _officialStep;

  /// 官方没取到的原因。由服务层给出，直接展示给用户——「为什么没拿到官方」
  /// 比「没拿到」本身更需要交代。
  String? _officialFailure;

  void _reload() {
    setState(() {
      _officialStep = null;
      _officialFailure = null;
      _future = _load();
    });
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await _future;
    } catch (_) {
      // FutureBuilder 会在页面上展示错误，刷新回调只需要负责结束指示器。
    }
  }

  void _handleOfficialStep(CourseOutlineStep step) {
    if (!mounted) return;
    // 只允许往前走。读正文失败时服务层会退回换票重来，那一次重试不该让进度条
    // 倒回去——用户刚看到「正在读取课程大纲」，又被拽回「正在换取票据」，只会
    // 以为出错了。
    final current = _officialStep;
    if (current != null && step.index <= current.index) return;
    setState(() => _officialStep = step);
  }

  Future<CourseOutlineData> _load() async {
    final mirror = await _service.fetch(widget.courseCode);
    final officialService = _officialService;
    // 官方会陆续新录入大纲，镜像同步有延迟。镜像只表示「课程存在」而没有正文时，
    // 即使当前偏好是镜像，也去官方补一次——否则同一门课会出现两种结论：
    // 停在默认源看到「暂无大纲」，手动切一下数据源又能看到。用户不该靠试出来。
    final needsOfficial =
        _dataSource == CourseOutlineDataSource.official || !mirror.hasOutline;
    if (!needsOfficial || officialService == null || mirror.isOfficial) {
      return mirror;
    }
    final official = await officialService.fetch(
      mirror,
      onStep: _handleOfficialStep,
    );
    if (official != null) return official;
    // 没取到：把原因留下来，卡片底部要写清楚为什么还是镜像内容。
    _officialFailure = officialService.lastFailureReason;
    // 用户主动选的官方却没取到：先照常把镜像内容渲染出来（不能让页面空着），
    // 再问一句要不要停在镜像。上面那种「镜像没正文、替他去官方补一次」属于
    // 静默兜底，取不到就留在镜像，不打扰。
    if (_dataSource == CourseOutlineDataSource.official && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_promptOfficialFallback());
      });
    }
    return mirror;
  }

  /// 官方取不到时的选择：留在镜像，还是再试一次官方。
  ///
  /// 以前是静默回退，只在卡片底部留一行小字——用户点完官方大纲看到内容没变，
  /// 会以为按钮坏了。
  Future<void> _promptOfficialFallback() async {
    final reason = _officialService?.lastFailureReason?.trim();
    final retry = await showAppConfirmDialog(
      context,
      title: '官方大纲暂时打不开',
      message: reason == null || reason.isEmpty
          ? '已经取到镜像版本，内容可能不是最新。是否查看镜像？'
          : '已经取到镜像版本，内容可能不是最新。是否查看镜像？\n原因：$reason',
      confirmLabel: '重试官方',
      cancelLabel: '查看镜像',
    );
    if (!mounted) return;
    if (retry) {
      _reload();
      return;
    }
    setState(() => _dataSource = CourseOutlineDataSource.mirror);
  }

  /// 官方大纲必须先有教务登录态：整条链路的第一环是拿教务的方形票据去换
  /// WebVPN 门票，没有它后面一步都走不了。
  ///
  /// 只有在能拿到 AppScope 时才拦——测试里直接注入服务、没有全局作用域，
  /// 这时候不做登录判断。
  bool get _blocksOfficialForLogin {
    final scope = AppScope.maybeOf(context);
    return scope != null && !scope.login.isLoggedIn;
  }

  Future<void> _promptLoginForOfficial() async {
    final navigator = Navigator.of(context);
    final goLogin = await showAppConfirmDialog(
      context,
      title: '需要先登录教务',
      message: '官方大纲只对校园网开放，需要教务登录态才能访问；镜像大纲不用登录也能看。',
      confirmLabel: '去登录',
      cancelLabel: '查看镜像',
    );
    if (!mounted || !goLogin) return;
    // 回到底层后，手机端切到「个人」tab，桌面端打开独立账号页。
    navigator.popUntil((route) => route.isFirst);
    if (!navigator.mounted) return;
    await openAccountDestination(navigator.context);
  }

  void _changeDataSource(CourseOutlineDataSource value) {
    if (_dataSource == value) return;
    setState(() {
      _dataSource = value;
      _officialStep = null;
      _officialFailure = null;
      _future = _load();
    });
  }

  Future<void> _toggleDataSource() async {
    final next = _dataSource == CourseOutlineDataSource.mirror
        ? CourseOutlineDataSource.official
        : CourseOutlineDataSource.mirror;
    // 未登录就别先转圈再静默回退了，直接说清楚为什么。
    if (next == CourseOutlineDataSource.official && _blocksOfficialForLogin) {
      await _promptLoginForOfficial();
      return;
    }
    _changeDataSource(next);
  }

  Future<void> _openInBrowser([CourseOutlineData? data]) async {
    if (_openingBrowser) return;
    setState(() => _openingBrowser = true);
    final target = (data?.slug.trim().isNotEmpty ?? false)
        ? data!.slug
        : widget.courseCode;
    final opened = await ExternalLinkService().open(_service.htmlUri(target));
    if (!mounted) return;
    setState(() => _openingBrowser = false);
    if (!opened) {
      AppToast.show(context, '无法打开浏览器，请稍后重试', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.courseName.trim().isEmpty ? '课程大纲' : widget.courseName.trim(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (AppRefreshView.showExplicitRefreshAction)
            IconButton(
              tooltip: '刷新',
              onPressed: () => unawaited(_refresh()),
              icon: const Icon(Icons.refresh_rounded),
            ),
          IconButton(
            tooltip: _dataSource == CourseOutlineDataSource.mirror
                ? '切换到官方大纲'
                : '切换到镜像大纲',
            onPressed: _toggleDataSource,
            icon: const Icon(Icons.swap_horiz_rounded),
          ),
        ],
      ),
      body: FutureBuilder<CourseOutlineData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            // 官方链路要四五跳，只有转圈的话用户不知道卡在哪；按步骤给反馈。
            //
            // 判断条件不能只看 `_dataSource`：镜像没有正文时会**自动**去官方补
            // （见 `_load` 的 needsOfficial），那时数据源仍是镜像，但实际在跑的
            // 是官方链路。所以这里不区分来源，一律交给步骤指示器；它拿不到
            // 步骤时会退成「正在读取大纲」。
            return _OutlineStepIndicator(step: _officialStep);
          }
          final error = snapshot.error;
          if (error != null) {
            return _ErrorView(
              message: error is CourseOutlineException
                  ? error.message
                  : '课程大纲加载失败，请稍后重试。',
              onRetry: _reload,
              onOpenBrowser: () => unawaited(_openInBrowser()),
            );
          }
          return AppRefreshView(
            onRefresh: _refresh,
            child: _OutlineBody(
              data: snapshot.requireData,
              requestedSource: _dataSource,
              officialFailure: _officialFailure,
              openingBrowser: _openingBrowser,
              onOpenBrowser: () =>
                  unawaited(_openInBrowser(snapshot.requireData)),
            ),
          );
        },
      ),
    );
  }
}

class _OutlineBody extends StatelessWidget {
  const _OutlineBody({
    required this.data,
    required this.requestedSource,
    required this.openingBrowser,
    required this.onOpenBrowser,
    this.officialFailure,
  });

  final CourseOutlineData data;
  final CourseOutlineDataSource requestedSource;

  /// 官方没取到的原因；为空表示这次没有尝试官方，或官方成功了。
  final String? officialFailure;
  final bool openingBrowser;
  final VoidCallback onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    final outline = data.outline;
    return SelectionArea(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          _CourseHeader(data: data),
          const SizedBox(height: 12),
          if (outline == null)
            const _NoOutlineNotice()
          else ...[
            _OutlineSnapshot(outline: outline),
            const SizedBox(height: 12),
            if (outline.intro.isNotEmpty)
              _Section(
                icon: Icons.menu_book_outlined,
                title: '课程简介',
                child: _Paragraph(outline.intro),
              ),
            if (outline.goals.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.flag_outlined,
                title: '课程目标',
                child: Column(
                  children: [
                    for (var index = 0; index < outline.goals.length; index++)
                      _NumberedParagraph(
                        number: index + 1,
                        text: outline.goals[index],
                        showDivider: index < outline.goals.length - 1,
                      ),
                  ],
                ),
              ),
            ],
            if (outline.objectives.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.task_alt_rounded,
                title: '教学目标',
                child: _Paragraph(outline.objectives),
              ),
            ],
            if (outline.contents.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.format_list_bulleted_rounded,
                title: '教学内容',
                child: _Paragraph(outline.contents),
              ),
            ],
            if (data.chapters.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.view_agenda_outlined,
                title: '章节与学时',
                trailing: Text(
                  '${data.chapterCount} 章',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                child: Column(
                  children: [
                    for (var index = 0; index < data.chapters.length; index++)
                      _ChapterRow(
                        chapter: data.chapters[index],
                        showDivider: index < data.chapters.length - 1,
                      ),
                  ],
                ),
              ),
            ],
            if (outline.ideology.isNotEmpty &&
                !data.chapters.any(
                  (chapter) => chapter.ideology.isNotEmpty,
                )) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.lightbulb_outline_rounded,
                title: '课程思政',
                child: _Paragraph(outline.ideology),
              ),
            ],
            if (data.books.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.auto_stories_outlined,
                title: '教材与参考书',
                child: Column(
                  children: [
                    for (var index = 0; index < data.books.length; index++)
                      _BookRow(
                        book: data.books[index],
                        showDivider: index < data.books.length - 1,
                      ),
                  ],
                ),
              ),
            ],
            if (data.labs.any((lab) => !lab.isEmpty)) ...[
              const SizedBox(height: 12),
              _Section(
                icon: Icons.science_outlined,
                title: '实验项目',
                child: Column(
                  children: [
                    for (var index = 0; index < data.labs.length; index++)
                      if (!data.labs[index].isEmpty)
                        _LabRow(
                          lab: data.labs[index],
                          showDivider: index < data.labs.length - 1,
                        ),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: openingBrowser ? null : onOpenBrowser,
            icon: openingBrowser
                ? const SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('打开镜像完整页面'),
          ),
          const SizedBox(height: 12),
          Text(
            requestedSource == CourseOutlineDataSource.official &&
                    !data.isOfficial
                ? '官方完整大纲暂时不可用，当前已自动使用镜像内容。'
                : data.isOfficial
                ? '当前内容来自官方完整教学大纲；'
                      '读取失败时会自动继续使用镜像内容。'
                : '当前内容来自 kcdg.njust.store 镜像，也是默认数据源；'
                      '如与学校系统存在差异，请以任课教师和教务要求为准。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          // 官方没取到就把原因写出来：光说「暂时不可用」，用户既不知道是自己
          // 的登录态问题还是学校那边挂了，也没法反馈。
          if (officialFailure != null &&
              officialFailure!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '官方大纲没取到：${officialFailure!.trim()}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          SizedBox(height: bottomSafePadding(context)),
        ],
      ),
    );
  }
}

class _CourseHeader extends StatelessWidget {
  const _CourseHeader({required this.data});

  final CourseOutlineData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _StatusChip(
                label: data.code.isEmpty ? '无课程编号' : data.code,
                emphasized: true,
              ),
              _StatusChip(label: data.active ? '在用' : '停用'),
              _StatusChip(label: data.hasOutline ? '含教学大纲' : '暂无大纲'),
              _StatusChip(label: data.isOfficial ? '官方' : '镜像'),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            data.displayName,
            style: TextStyle(
              fontSize: 23,
              height: 1.25,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (data.nameEn.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              data.nameEn,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (data.credit.isNotEmpty)
                _FactChip(
                  icon: Icons.school_outlined,
                  text: '${data.credit} 学分',
                ),
              if (data.department.isNotEmpty)
                _FactChip(
                  icon: Icons.account_balance_outlined,
                  text: data.department,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OutlineSnapshot extends StatelessWidget {
  const _OutlineSnapshot({required this.outline});

  final CourseOutlineDetails outline;

  @override
  Widget build(BuildContext context) {
    final facts = <(String, String)>[
      if (outline.teacher.isNotEmpty) ('授课教师', outline.teacher),
      if (outline.category.isNotEmpty) ('课程类别', outline.category),
      if (outline.totalHours.isNotEmpty) ('总学时', outline.totalHours),
      if (outline.lectureHours.isNotEmpty) ('讲课学时', outline.lectureHours),
      if (outline.labHours.isNotEmpty && outline.labHours != '0')
        ('实验学时', outline.labHours),
      if (outline.pcHours.isNotEmpty && outline.pcHours != '0')
        ('上机学时', outline.pcHours),
      if (outline.examType.isNotEmpty) ('考核方式', outline.examType),
      if (outline.gradeMode.isNotEmpty) ('成绩记载', outline.gradeMode),
      if (outline.version.isNotEmpty) ('大纲版本', outline.version),
      if (outline.language.isNotEmpty) ('授课语言', outline.language),
      if (outline.reviewer.isNotEmpty) ('审核教师', outline.reviewer),
    ];
    if (facts.isEmpty && outline.examWeight.isEmpty) {
      return const SizedBox.shrink();
    }
    return _Section(
      icon: Icons.info_outline_rounded,
      title: '大纲概览',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var index = 0; index < facts.length; index++)
            _LabeledRow(
              label: facts[index].$1,
              value: facts[index].$2,
              showDivider:
                  index < facts.length - 1 || outline.examWeight.isNotEmpty,
            ),
          if (outline.examWeight.isNotEmpty)
            _LabeledRow(
              label: '成绩构成',
              value: outline.examWeight,
              showDivider: false,
            ),
        ],
      ),
    );
  }
}

class _NoOutlineNotice extends StatelessWidget {
  const _NoOutlineNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.description_outlined,
            color: AppColors.accentDeep(context),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '镜像中能找到这门课，但官方系统暂未录入完整教学大纲。'
              '你仍可在浏览器打开课程基础信息页。',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.6,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: AppColors.accentDeep(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        height: 1.7,
        color: AppColors.textPrimary(context),
      ),
    );
  }
}

class _NumberedParagraph extends StatelessWidget {
  const _NumberedParagraph({
    required this.number,
    required this.text,
    required this.showDivider,
  });

  final int number;
  final String text;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.accentTint(context),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '$number',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accentDeep(context),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: _Paragraph(text)),
          ],
        ),
        if (showDivider)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider(context)),
          ),
      ],
    );
  }
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({required this.chapter, required this.showDivider});

  final CourseOutlineChapter chapter;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final number = chapter.number.isEmpty ? '章' : chapter.number;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$number. ${chapter.title}',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.55,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary(context),
          ),
        ),
        if (chapter.hours.label.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            chapter.hours.label,
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
        if (chapter.ideology.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            '课程思政：${chapter.ideology}',
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
        if (showDivider)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Divider(height: 1, color: AppColors.divider(context)),
          ),
      ],
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow({required this.book, required this.showDivider});

  final CourseOutlineBook book;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          book.title.isEmpty ? '未命名教材' : book.title,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary(context),
          ),
        ),
        if (book.subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            book.subtitle,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
        if (showDivider)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider(context)),
          ),
      ],
    );
  }
}

class _LabRow extends StatelessWidget {
  const _LabRow({required this.lab, required this.showDivider});

  final CourseOutlineLab lab;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          lab.title,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary(context),
          ),
        ),
        for (final detail in lab.details) ...[
          const SizedBox(height: 3),
          Text(
            '${_labLabel(detail.key)}：${detail.value}',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
        if (showDivider)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider(context)),
          ),
      ],
    );
  }

  static String _labLabel(String key) {
    return const {
          'content': '内容',
          'requirement': '要求',
          'hours': '学时',
          'type': '类型',
        }[key] ??
        key;
  }
}

class _LabeledRow extends StatelessWidget {
  const _LabeledRow({
    required this.label,
    required this.value,
    required this.showDivider,
  });

  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 78,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
          ],
        ),
        if (showDivider)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: AppColors.divider(context)),
          ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, this.emphasized = false});

  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: emphasized
            ? AppColors.appIconBackground(context)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: emphasized
              ? AppColors.appIconForeground(context)
              : AppColors.textSecondary(context),
        ),
      ),
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.textSecondary(context)),
        const SizedBox(width: 5),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary(context),
          ),
        ),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onOpenBrowser,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.cloud_off_rounded,
      message: message,
      variant: AppEmptyStateVariant.plain,
      scrollable: true,
      actions: <Widget>[
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('重试'),
        ),
        TextButton.icon(
          onPressed: onOpenBrowser,
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('打开镜像页面'),
        ),
      ],
    );
  }
}

/// 官方大纲加载时的步骤指示。
///
/// 版式固定：外框高度、文本宽度都不随步骤变化，只有内部的行会往下长。
/// 之前每一行的高度不同（已完成的 12px、当前的 13px，而解释小字只在换票那一步
/// 出现），步骤一推进整块就上下跳、左右也晃——比不报进度更让人烦躁。
///
/// 只画「已经走完的步骤」和「当前这一步」：后面的步骤还没发生，先摆出来只会
/// 让人以为在排队等某个确定的时刻。
class _OutlineStepIndicator extends StatelessWidget {
  const _OutlineStepIndicator({required this.step});

  /// 当前步骤；null 表示还没进入官方链路（例如正在读镜像、或反查前的空档），
  /// 这时给一个中性的「正在读取大纲」，不要退回成一个没有任何文字的转圈。
  final CourseOutlineStep? step;

  /// 外框高度固定：步骤增减不改变占位，页面不会因此上下跳。
  static const double _frameHeight = 188;

  /// 文本列固定宽度：每步的解释小字长短不一，靠定宽让整块不会左右晃。
  static const double _columnWidth = 286;

  static String _labelOf(CourseOutlineStep step) => switch (step) {
    CourseOutlineStep.resolve => '正在查找大纲编号',
    CourseOutlineStep.ticket => '正在换取 WebVPN 票据',
    CourseOutlineStep.catalog => '正在打开培养方案页',
    CourseOutlineStep.document => '正在读取课程大纲',
  };

  /// 每步都配一句解释，且都占同样的高度——这是「不偏移」的前提。
  static String _detailOf(CourseOutlineStep step) => switch (step) {
    CourseOutlineStep.resolve => '镜像没收录这门课，去教务培养方案里找编号',
    CourseOutlineStep.ticket => '校内大纲页只对校园网开放，需要经 WebVPN 转发',
    CourseOutlineStep.catalog => '正在定位课程总库入口',
    CourseOutlineStep.document => '正在解析页面内容',
  };

  @override
  Widget build(BuildContext context) {
    final current = step;
    final secondary = AppColors.textSecondary(context);
    final finished = current == null
        ? const <CourseOutlineStep>[]
        : CourseOutlineStep.values
              .where((item) => item.index < current.index)
              .toList(growable: false);
    return SizedBox(
      height: _frameHeight,
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.only(top: 48),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: _columnWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final done in finished)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_rounded, size: 14, color: secondary),
                        const SizedBox(width: 6),
                        Text(
                          _labelOf(done),
                          style: TextStyle(fontSize: 12, color: secondary),
                        ),
                      ],
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accentDeep(context),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      current == null ? '正在读取大纲' : _labelOf(current),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ],
                ),
                // 解释区固定两行高：只有换票那一步句子长，其它步短，但都占位。
                if (current != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 20, top: 6),
                    child: SizedBox(
                      height: 34,
                      child: Text(
                        _detailOf(current),
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: secondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
