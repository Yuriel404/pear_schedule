import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/section_clock.dart';
import '../models/share_payload.dart';
import '../services/share_code_service.dart';
import '../widgets/bottom_safe_area.dart';

/// 分享码：导入外部课表、把自己的课表换成短码分享出去。
///
/// 两条来路：
///   - WakeUp 分享口令：由服务端代理解析，客户端不接触对方协议；
///   - 本站分享码：课表上传到本站服务，30 分钟内有效。
/// 导入的内容一律写入「自定义课程」，可随时在自定义课程页删除。
class ShareCodePage extends StatefulWidget {
  const ShareCodePage({super.key});

  @override
  State<ShareCodePage> createState() => _ShareCodePageState();
}

class _ShareCodePageState extends State<ShareCodePage> {
  final ShareCodeService _service = ShareCodeService();
  final TextEditingController _wakeupController = TextEditingController();
  final TextEditingController _siteController = TextEditingController();
  final TextEditingController _ownerController = TextEditingController();

  ShareSchedulePayload? _preview;
  String _previewSource = '';
  bool _importing = false;
  bool _wakeupBusy = false;
  bool _siteBusy = false;
  bool _creating = false;
  CreatedShareCode? _created;
  IcsLink? _icsLink;
  bool _icsBusy = false;
  String _error = '';

  @override
  void dispose() {
    _wakeupController.dispose();
    _siteController.dispose();
    _ownerController.dispose();
    _service.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  Future<void> _loadWakeup() async {
    final code = _wakeupController.text.trim();
    if (code.isEmpty) {
      _showError('请粘贴分享口令');
      return;
    }
    setState(() {
      _wakeupBusy = true;
      _error = '';
      _preview = null;
    });
    try {
      final payload = await _service.importWakeup(code);
      if (!mounted) return;
      setState(() {
        _preview = payload;
        _previewSource = 'WakeUp 课程表';
      });
    } on ShareCodeException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _wakeupBusy = false);
    }
  }

  Future<void> _loadSiteShare() async {
    final code = _siteController.text.trim();
    if (code.isEmpty) {
      _showError('请粘贴分享码');
      return;
    }
    setState(() {
      _siteBusy = true;
      _error = '';
      _preview = null;
    });
    try {
      final result = await _service.fetch(code);
      if (!mounted) return;
      setState(() {
        _preview = ShareSchedulePayload(
          owner: result.owner,
          title: result.title,
          school: result.payload.school,
          semesterStart: result.payload.semesterStart,
          maxWeek: result.payload.maxWeek,
          source: result.source,
          sectionTimes: result.payload.sectionTimes,
          courses: result.payload.courses,
          warnings: result.payload.warnings,
        );
        _previewSource = result.owner.isEmpty ? '本站分享' : '本站分享，来自 ${result.owner}';
      });
    } on ShareCodeException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _siteBusy = false);
    }
  }

  Future<void> _confirmImport() async {
    final payload = _preview;
    if (payload == null) return;
    final scope = AppScope.of(context);
    final repository = scope.customCourses;
    setState(() {
      _importing = true;
      _error = '';
    });
    final courses = payload.toCourseBlocks(
      colorResolver: repository.colorForCustomCourse,
    );
    final existing = <String>{
      for (final course in repository.customCourses)
        '${course.dayIndex}|${course.startSection}|${course.sectionCount}|'
            '${course.title.trim()}|${course.location.trim()}',
    };
    var added = 0;
    var skipped = 0;
    for (final course in courses) {
      final key = '${course.dayIndex}|${course.startSection}|'
          '${course.sectionCount}|${course.title.trim()}|'
          '${course.location.trim()}';
      if (existing.contains(key)) {
        skipped++;
        continue;
      }
      await repository.addCustomCourse(course);
      existing.add(key);
      added++;
    }
    if (!mounted) return;
    setState(() {
      _importing = false;
      _preview = null;
      _previewSource = '';
    });
    _wakeupController.clear();
    _siteController.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          skipped == 0 ? '已导入 $added 条课程' : '已导入 $added 条课程，跳过 $skipped 条重复课程',
        ),
      ),
    );
  }

  Future<void> _createShare() async {
    final scope = AppScope.of(context);
    final schedule = scope.schedule;
    final courses = schedule.scheduleCourses;
    if (courses.isEmpty) {
      _showError('当前课表为空，无法分享');
      return;
    }
    setState(() {
      _creating = true;
      _error = '';
      _created = null;
    });
    try {
      final payload = ShareSchedulePayload.fromCourses(
        courses: courses,
        owner: _ownerController.text.trim(),
        title: schedule.semesterName ?? '',
        school: '南京理工大学',
      );
      final created = await _service.create(
        payload: payload,
        owner: _ownerController.text.trim(),
      );
      if (!mounted) return;
      setState(() => _created = created);
    } on ShareCodeException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }


  /// 组装节次时间表。只取有真实钟点的节次，「网课」这类占位行不进日历。
  List<ShareSectionTime> _sectionTimes() {
    final times = <ShareSectionTime>[];
    for (var index = 0; index < scheduleTimes.length; index++) {
      if (!SectionClock.hasClock(index)) continue;
      times.add(
        ShareSectionTime(
          section: index + 1,
          start: scheduleTimes[index],
          end: scheduleEndTimes[index],
        ),
      );
    }
    return times;
  }

  String _formatDate(DateTime date) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${pad(date.month)}-${pad(date.day)}';
  }

  Future<void> _createIcsLink() async {
    final schedule = AppScope.of(context).schedule;
    final courses = schedule.scheduleCourses;
    if (courses.isEmpty) {
      _showError('当前课表为空，无法生成日历');
      return;
    }
    final startDate = schedule.semesterStartDate;
    if (startDate == null) {
      _showError('请先在设置里填写开学日期，日历需要它计算上课日期');
      return;
    }
    setState(() {
      _icsBusy = true;
      _error = '';
      _icsLink = null;
    });
    try {
      final payload = ShareSchedulePayload.fromCourses(
        courses: courses,
        owner: _ownerController.text.trim(),
        title: schedule.semesterName ?? '',
        school: '南京理工大学',
        semesterStart: _formatDate(startDate),
        sectionTimes: _sectionTimes(),
      );
      final link = await _service.createIcs(
        payload: payload,
        owner: _ownerController.text.trim(),
      );
      if (!mounted) return;
      setState(() => _icsLink = link);
    } on ShareCodeException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _icsBusy = false);
    }
  }

  Future<void> _copyIcsLink() async {
    final link = _icsLink;
    if (link == null) return;
    await Clipboard.setData(ClipboardData(text: link.url));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('链接已复制')));
  }

  Future<void> _shareIcsLink() async {
    final link = _icsLink;
    if (link == null) return;
    await SharePlus.instance.share(
      ShareParams(
        text:
            '课表日历文件：${link.url}\n'
            '${link.ttlSeconds ~/ 60} 分钟内有效，可直接发给课表机器人导入。',
      ),
    );
  }

  Future<void> _copyCreated() async {
    final created = _created;
    if (created == null) return;
    await Clipboard.setData(ClipboardData(text: created.code));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('分享码已复制')));
  }

  Future<void> _shareCreated() async {
    final created = _created;
    if (created == null) return;
    await SharePlus.instance.share(
      ShareParams(
        text:
            '这是我在「梨课程」里分享的课表，分享码为「${created.code}」，'
            '${created.ttlSeconds ~/ 60} 分钟内有效。打开梨课程，进入分享码页面即可导入。',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final available = _service.isAvailable;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分享码'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + bottomSafePadding(context)),
        children: [
          if (!available) const _NoticeCard(text: '分享服务未配置，导入与导出暂不可用。'),
          if (_error.isNotEmpty)
            _NoticeCard(text: _error, color: Theme.of(context).colorScheme.error),
          _SectionCard(
            title: '导入 WakeUp 口令',
            subtitle: '把同学分享的口令粘贴到这里，导入后作为自定义课程。',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _wakeupController,
                  enabled: available && !_wakeupBusy,
                  decoration: const InputDecoration(
                    labelText: '分享口令',
                    hintText: '32 位十六进制字符',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 12),
                _actionButton(
                  label: _wakeupBusy ? '解析中' : '解析口令',
                  busy: _wakeupBusy,
                  enabled: available,
                  onPressed: _loadWakeup,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            title: '导入本站分享码',
            subtitle: '梨课程生成的分享码，导入后同样作为自定义课程。',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _siteController,
                  enabled: available && !_siteBusy,
                  decoration: const InputDecoration(
                    labelText: '分享码',
                    hintText: '32 位十六进制字符',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 12),
                _actionButton(
                  label: _siteBusy ? '读取中' : '读取课表',
                  busy: _siteBusy,
                  enabled: available,
                  onPressed: _loadSiteShare,
                ),
              ],
            ),
          ),
          if (_preview != null) ...[
            const SizedBox(height: 14),
            _PreviewCard(
              payload: _preview!,
              source: _previewSource,
              busy: _importing,
              onImport: _confirmImport,
              onCancel: () => setState(() {
                _preview = null;
                _previewSource = '';
              }),
            ),
          ],

          const SizedBox(height: 14),
          _SectionCard(
            title: '生成日历链接（.ics）',
            subtitle: '把课表做成 .ics 短链，可以直接发给支持导入日历的课表机器人。链接到期后自动失效。',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _actionButton(
                  label: _icsBusy ? '生成中' : '生成链接',
                  busy: _icsBusy,
                  enabled: available,
                  onPressed: _createIcsLink,
                ),
                if (_icsLink != null) ...[
                  const SizedBox(height: 14),
                  _IcsLinkCard(
                    link: _icsLink!,
                    onCopy: _copyIcsLink,
                    onShare: _shareIcsLink,
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),
          _SectionCard(
            title: '分享我的课表',
            subtitle: '生成 32 位分享码，对方在梨课程里导入即可看到你的课表。',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _ownerController,
                  enabled: available && !_creating,
                  decoration: const InputDecoration(
                    labelText: '昵称（可不填）',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 12),
                _actionButton(
                  label: _creating ? '生成中' : '生成分享码',
                  busy: _creating,
                  enabled: available,
                  onPressed: _createShare,
                ),
                if (_created != null) ...[
                  const SizedBox(height: 14),
                  _CreatedCard(
                    created: _created!,
                    onCopy: _copyCreated,
                    onShare: _shareCreated,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const _NoticeCard(
            text: '导入的课程写入「自定义课程」，不会覆盖教务课表。'
                '分享内容只包含课程名、教师、教室、星期、节次与周次，'
                '不含学号、姓名与成绩。',
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required String label,
    required bool busy,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: enabled && !busy ? onPressed : null,
        child: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(label),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = color ?? AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12.5, height: 1.55, color: tone),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.payload,
    required this.source,
    required this.busy,
    required this.onImport,
    required this.onCancel,
  });

  final ShareSchedulePayload payload;
  final String source;
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final titles = <String>[];
    for (final course in payload.courses) {
      if (!titles.contains(course.title)) titles.add(course.title);
    }
    return _SectionCard(
      title: '解析结果',
      subtitle: source,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kv(context, '课表名', payload.title.isEmpty ? '未命名' : payload.title),
          _kv(context, '学校', payload.school.isEmpty ? '未提供' : payload.school),
          _kv(context, '开学日期', payload.semesterStart.isEmpty ? '未提供' : payload.semesterStart),
          _kv(context, '课程', '${titles.length} 门，${payload.courses.length} 个时段'),
          if (payload.maxWeek > 0) _kv(context, '周次上限', '第 ${payload.maxWeek} 周'),
          if (payload.sectionTimes.isNotEmpty)
            _kv(
              context,
              '节次时间',
              '${payload.sectionTimes.length} 节，首节 ${payload.sectionTimes.first.start}',
            ),
          if (payload.warnings.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '导入提示',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 4),
            for (final warning in payload.warnings.take(5))
              Text(
                warning,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            if (payload.warnings.length > 5)
              Text(
                '另有 ${payload.warnings.length - 5} 条提示未显示',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Text(
            titles.take(8).join('、') + (titles.length > 8 ? ' 等' : ''),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onCancel,
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onImport,
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('导入为自定义课程'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String key, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              key,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreatedCard extends StatelessWidget {
  const _CreatedCard({
    required this.created,
    required this.onCopy,
    required this.onShare,
  });

  final CreatedShareCode created;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final expireText = '有效期至 ${_formatTime(created.expiresAt)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            created.code,
            style: TextStyle(
              fontSize: 15,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            expireText,
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('复制'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('发送给同学'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatTime(DateTime time) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(time.hour)}:${pad(time.minute)}';
  }
}

class _IcsLinkCard extends StatelessWidget {
  const _IcsLinkCard({
    required this.link,
    required this.onCopy,
    required this.onShare,
  });

  final IcsLink link;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    String pad(int value) => value.toString().padLeft(2, '0');
    final expireText =
        '有效期至 ${pad(link.expiresAt.hour)}:${pad(link.expiresAt.minute)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            link.url,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$expireText，共 ${link.eventCount} 个日程',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          if (link.warnings.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              link.warnings.first,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('复制链接'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('发送'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
