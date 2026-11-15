import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/course_outline.dart';
import '../services/course_outline_service.dart';
import '../services/external_link_service.dart';
import '../services/official_course_outline_service.dart';
import '../widgets/bottom_safe_area.dart';

enum CourseOutlineDataSource { automatic, official, mirror }

/// 课程大纲详情：优先读取学校官方页面，失败时回退到 `kcdg.njust.store`。
class CourseOutlinePage extends StatefulWidget {
  const CourseOutlinePage({
    super.key,
    required this.courseCode,
    this.courseName = '',
    this.service,
    this.officialService,
    this.initialDataSource = CourseOutlineDataSource.automatic,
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

  void _reload() {
    setState(() => _future = _load());
  }

  Future<CourseOutlineData> _load() async {
    final mirror = await _service.fetch(widget.courseCode);
    if (_dataSource == CourseOutlineDataSource.mirror) return mirror;
    final officialService = _officialService;
    if (officialService == null || mirror.isOfficial) {
      if (_dataSource == CourseOutlineDataSource.official &&
          !mirror.isOfficial) {
        throw const CourseOutlineException('当前登录态无法读取官方课程大纲');
      }
      return mirror;
    }
    final official = await officialService.fetch(mirror);
    if (official != null) return official;
    if (_dataSource == CourseOutlineDataSource.automatic) return mirror;
    throw const CourseOutlineException('官方课程大纲暂时不可用，可切换到「镜像」查看结构化内容。');
  }

  void _changeDataSource(CourseOutlineDataSource value) {
    if (_dataSource == value) return;
    setState(() {
      _dataSource = value;
      _future = _load();
    });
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开浏览器，请稍后重试')));
    }
  }

  Future<void> _openOfficialCatalog() async {
    if (_openingBrowser) return;
    setState(() => _openingBrowser = true);
    final opened = await ExternalLinkService().open(
      CourseOutlineService.officialTrainingPlanUri,
    );
    if (!mounted) return;
    setState(() => _openingBrowser = false);
    if (!opened) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开教务培养方案查询，请检查浏览器或登录状态')));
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
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<CourseOutlineDataSource>(
                segments: const [
                  ButtonSegment(
                    value: CourseOutlineDataSource.automatic,
                    icon: Icon(Icons.auto_awesome_outlined, size: 16),
                    label: Text('自动'),
                  ),
                  ButtonSegment(
                    value: CourseOutlineDataSource.official,
                    icon: Icon(Icons.account_balance_outlined, size: 16),
                    label: Text('官方'),
                  ),
                  ButtonSegment(
                    value: CourseOutlineDataSource.mirror,
                    icon: Icon(Icons.storage_rounded, size: 16),
                    label: Text('镜像'),
                  ),
                ],
                selected: {_dataSource},
                showSelectedIcon: false,
                onSelectionChanged: (selection) {
                  _changeDataSource(selection.single);
                },
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<CourseOutlineData>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final error = snapshot.error;
                if (error != null) {
                  return _ErrorView(
                    message: error is CourseOutlineException
                        ? error.message
                        : '课程大纲加载失败，请稍后重试。',
                    onRetry: _reload,
                    onOpenBrowser: () => unawaited(_openInBrowser()),
                    onOpenOfficialCatalog: () =>
                        unawaited(_openOfficialCatalog()),
                  );
                }
                return _OutlineBody(
                  data: snapshot.requireData,
                  openingBrowser: _openingBrowser,
                  onOpenBrowser: () =>
                      unawaited(_openInBrowser(snapshot.requireData)),
                  onOpenOfficialCatalog: () =>
                      unawaited(_openOfficialCatalog()),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OutlineBody extends StatelessWidget {
  const _OutlineBody({
    required this.data,
    required this.openingBrowser,
    required this.onOpenBrowser,
    required this.onOpenOfficialCatalog,
  });

  final CourseOutlineData data;
  final bool openingBrowser;
  final VoidCallback onOpenBrowser;
  final VoidCallback onOpenOfficialCatalog;

  @override
  Widget build(BuildContext context) {
    final outline = data.outline;
    return ListView(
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
              !data.chapters.any((chapter) => chapter.ideology.isNotEmpty)) ...[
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
          label: const Text('打开课程镜像完整页面'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onOpenOfficialCatalog,
          icon: const Icon(Icons.account_balance_outlined, size: 18),
          label: const Text('打开教务培养方案查询'),
        ),
        const SizedBox(height: 12),
        Text(
          data.isOfficial
              ? '当前内容读取自学校教务官方课程大纲页面；如遇会话失效会自动回退到镜像。'
              : '当前内容来自 kcdg.njust.store 非官方镜像；'
                    '官方页面需要教务登录，最终内容以学校系统为准。',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        SizedBox(height: bottomSafePadding(context)),
      ],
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
              _StatusChip(label: data.isOfficial ? '教务官方' : '课程镜像'),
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
          const Icon(Icons.description_outlined, color: AppColors.primaryDeep),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '课程库中能找到这门课，但教务源系统暂未录入完整教学大纲。'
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
              Icon(icon, size: 19, color: AppColors.primaryDeep),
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
    return SelectableText(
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
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '$number',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDeep,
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
        color: emphasized ? AppColors.primaryTint : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: emphasized
              ? AppColors.primaryDeep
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
    required this.onOpenOfficialCatalog,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOpenBrowser;
  final VoidCallback onOpenOfficialCatalog;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 42,
              color: AppColors.primaryDeep,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重试'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onOpenBrowser,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('打开镜像页面'),
            ),
            TextButton.icon(
              onPressed: onOpenOfficialCatalog,
              icon: const Icon(Icons.account_balance_outlined, size: 18),
              label: const Text('打开教务培养方案查询'),
            ),
          ],
        ),
      ),
    );
  }
}
