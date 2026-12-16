import 'package:flutter/material.dart';

import '../../app/app_colors.dart';
import '../../app/app_scope.dart';
import '../../app/app_typography.dart';
import '../../app/feature_entries.dart';
import '../../repositories/settings_repository.dart';
import '../app_dialog.dart';
import '../app_field.dart';

/// 打开「侧边栏应用」选择弹窗。
///
/// 用户从这个弹窗把应用中心的入口固定到左侧栏「我的应用」；固定/取消即时
/// 生效并落盘，不需要再点保存。与「常用」收藏互不影响：常用只改变应用中心
/// 内部排序，侧栏只决定左侧栏显示哪些快捷入口。
Future<void> showSidebarAppPicker(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    icon: Icons.widgets_outlined,
    title: '侧边栏应用',
    barrierDismissible: true,
    content: const _SidebarAppPickerBody(),
    actions: [
      AppDialogAction(
        label: '完成',
        variant: AppDialogActionVariant.primary,
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _SidebarAppPickerBody extends StatefulWidget {
  const _SidebarAppPickerBody();

  @override
  State<_SidebarAppPickerBody> createState() => _SidebarAppPickerBodyState();
}

class _SidebarAppPickerBodyState extends State<_SidebarAppPickerBody> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _limitHit = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggle(FeatureEntry entry) async {
    final apps = AppScope.of(context).apps;
    final ok = await apps.toggleDesktopSidebarApp(entry.id);
    if (!mounted) return;
    setState(() => _limitHit = !ok);
  }

  @override
  Widget build(BuildContext context) {
    final apps = AppScope.of(context).apps;
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final accent = AppColors.accentDeep(context);
    final maxCount = SettingsRepository.maxDesktopSidebarApps;
    final selectedCount = apps.desktopSidebarAppIds.length;
    final query = _query.trim().toLowerCase();
    final entries = [
      for (final entry in featureEntries)
        if (isSidebarPinnable(entry) &&
            isFeatureVisible(entry, isGraduate: apps.isGraduateAccount) &&
            (query.isEmpty || entry.data.label.toLowerCase().contains(query)))
          entry,
    ];

    return SizedBox(
      height: 390,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '勾选后会出现在左侧栏「我的应用」里，点击直接打开。',
                  style: AppType.caption.copyWith(
                    color: secondary,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$selectedCount / $maxCount',
                style: TextStyle(
                  color: selectedCount >= maxCount ? accent : secondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppTextField(
            controller: _search,
            hintText: '搜索应用',
            prefixIcon: Icons.search_rounded,
            textInputAction: TextInputAction.search,
            onChanged: (value) => setState(() {
              _query = value;
              _limitHit = false;
            }),
          ),
          if (_limitHit) ...[
            const SizedBox(height: 8),
            Text(
              '已固定 $maxCount 个应用；先取消一个，再添加新的。',
              style: AppType.caption.copyWith(
                color: accent,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      '没有匹配的应用',
                      style: AppType.secondary.copyWith(color: secondary),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: AppColors.divider(context).withValues(alpha: 0.55),
                    ),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final selected = apps.isDesktopSidebarApp(entry.id);
                      return _SidebarAppRow(
                        key: ValueKey<String>('sidebar-app-${entry.id}'),
                        entry: entry,
                        selected: selected,
                        primary: primary,
                        secondary: secondary,
                        onTap: () => _toggle(entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarAppRow extends StatelessWidget {
  const _SidebarAppRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.primary,
    required this.secondary,
    required this.onTap,
  });

  final FeatureEntry entry;
  final bool selected;
  final Color primary;
  final Color secondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Checkbox(
                value: selected,
                onChanged: (_) => onTap(),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              const SizedBox(width: 4),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  entry.data.icon,
                  size: 17,
                  color: AppColors.accentDeep(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  entry.data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    Icons.push_pin_rounded,
                    size: 15,
                    color: secondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
