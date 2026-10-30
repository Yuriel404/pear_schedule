import '../widgets/app_text.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_messages.dart';
import 'package:flutter_miuix/miuix.dart';
import '../widgets/app_page.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../app/app_scope.dart';
import '../services/storage_cleanup.dart';
import '../widgets/app_confirm_dialog.dart';

/// 「存储与清理」：把各处能自动恢复的缓存与临时文件集中到一页。
///
/// 只列清掉之后能自己回来的东西（重新下载、重新同步、重新生成）；
/// 学生自己的内容（自定义课程、备注、调课、背景图、开学日期、显示偏好、
/// 账号凭据）不在这里，页面底部也写清楚"哪些不会被清理"，避免误以为
/// 一键清理会把课表备注一起删掉。
class StorageCleanupPage extends StatefulWidget {
  const StorageCleanupPage({super.key});

  @override
  State<StorageCleanupPage> createState() => _StorageCleanupPageState();
}

class _StorageCleanupPageState extends State<StorageCleanupPage> {
  late final StorageCleanupService _service = AppScope.of(
    context,
  ).storageCleanup;

  List<StorageCleanupItem> _items = const [];
  final Set<StorageCleanupTarget> _selected = <StorageCleanupTarget>{};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  Future<void> _scan() async {
    final items = await _service.scan();
    if (!mounted) return;
    setState(() {
      _items = items;
      // 默认勾选"真的有东西可清"的项：进来就能直接一键清理，不用先找。
      _selected
        ..clear()
        ..addAll(
          items
              .where((item) => item.clearable && item.bytes > 0)
              .map((item) => item.target),
        );
      _loading = false;
    });
  }

  int get _selectedBytes => _items
      .where((item) => _selected.contains(item.target))
      .fold(0, (sum, item) => sum + item.bytes);

  bool get _hasClearable =>
      _items.any((item) => item.clearable && item.bytes > 0);

  Future<void> _clear(Set<StorageCleanupTarget> targets) async {
    if (targets.isEmpty || _busy) return;
    final freed = _selectedBytesFor(targets);
    final confirmed = await showAppConfirmDialog(
      context,
      title: '确认清理',
      message:
          '将释放约 ${formatStorageBytes(freed)}。\n\n'
          '这些都是可以自动恢复的内容：图片会重新下载、课表与成绩需要重新同步。'
          '自定义课程、备注、调课、背景图与开学日期不会被清理。',
      confirmLabel: '清理',
      confirmRole: MiuixActionRole.destructive,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.clear(targets);
      if (!mounted) return;
      AppScope.of(context).diagnostics.addAction(
        '清理存储',
        detail:
            '${targets.map((target) => target.name).join('、')}'
            ' · 约 ${formatStorageBytes(freed)}',
      );
      await _scan();
      if (!mounted) return;
      _notify('已清理约 ${formatStorageBytes(freed)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _selectedBytesFor(Set<StorageCleanupTarget> targets) => _items
      .where((item) => targets.contains(item.target))
      .fold(0, (sum, item) => sum + item.bytes);

  void _notify(String text) {
    final messenger = AppMessages.maybeOf(context);
    if (messenger == null) return;
    messenger..show(text, duration: const Duration(seconds: 3));
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AppPage(
      title: '存储与清理',
      content: (contentPadding) => Padding(
        padding: contentPadding,
        child: _loading
            ? const Center(child: MiuixCircularProgressIndicator())
            : ListView(
                padding: EdgeInsets.fromLTRB(0, 12, 0, 16),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: MiuixCard(
                      insideMargin: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            '可清理内容',
                            style: AppTypography.headline.copyWith(
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          AppText(
                            _hasClearable
                                ? '当前约有 ${formatStorageBytes(_totalClearableBytes)} 缓存与临时文件'
                                : '当前没有需要清理的缓存',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final item in _items) _buildRow(context, item),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: MiuixCard(
                      insideMargin: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            '不会被清理',
                            style: AppTypography.headline.copyWith(
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          AppText(
                            '自定义课程、课程备注与按周备注、本地调课、教务课程的编辑覆盖、'
                            '课表背景图、学期开始日期、显示偏好，以及账号与登录会话。'
                            '这些是你自己的内容，只能由你在对应页面里显式删除。',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: MiuixButton(
                      onPressed: _busy || _selected.isEmpty
                          ? null
                          : () =>
                                _clear(Set<StorageCleanupTarget>.of(_selected)),
                      role: MiuixActionRole.destructive,
                      child: AppText(
                        _selected.isEmpty
                            ? '清理选中项'
                            : '清理选中项（约 ${formatStorageBytes(_selectedBytes)}）',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: MiuixButton(
                      onPressed: _busy || !_hasClearable
                          ? null
                          : () => _clear({
                              for (final item in _items)
                                if (item.clearable && item.bytes > 0)
                                  item.target,
                            }),
                      role: MiuixActionRole.destructive,
                      child: const AppText('一键清理全部'),
                    ),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 16),
                    const Center(child: MiuixCircularProgressIndicator()),
                  ],
                ],
              ),
      ),
    );
  }

  int get _totalClearableBytes => _items
      .where((item) => item.clearable)
      .fold(0, (sum, item) => sum + item.bytes);

  /// 一行：勾选框 + 标题 + 占用 + 说明。不可清理的项禁用并说明原因。
  Widget _buildRow(BuildContext context, StorageCleanupItem item) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final enabled = item.clearable && item.bytes > 0;
    void toggle(bool? value) {
      setState(() {
        if (value ?? false) {
          _selected.add(item.target);
        } else {
          _selected.remove(item.target);
        }
      });
    }

    return AppPreference(
      enabled: enabled,
      onClick: enabled ? () => toggle(!_selected.contains(item.target)) : null,
      insideMargin: EdgeInsets.zero,
      startAction: MiuixCheckbox(
        value: _selected.contains(item.target),
        enabled: enabled,
        onChanged: enabled ? toggle : null,
      ),
      content: [
        Row(
          children: [
            Expanded(
              child: AppText(
                item.title,
                style: TextStyle(
                  color: enabled ? textPrimary : textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(width: 8),
            AppText(
              formatStorageBytes(item.bytes),
              style: TextStyle(
                color: enabled ? AppColors.accent(context) : textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: AppText(
            item.clearable
                ? (item.bytes > 0
                      ? '${item.description}${item.note == null ? '' : '；${item.note}'}'
                      : item.description)
                : item.description,
            style: TextStyle(color: textSecondary, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}
