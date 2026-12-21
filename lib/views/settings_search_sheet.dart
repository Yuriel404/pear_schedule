import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../widgets/app_field.dart';
import '../widgets/app_sheet.dart';

/// 设置搜索里的一条可跳转目的地。
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.label,
    required this.description,
    required this.icon,
    required this.keywords,
    required this.builder,
  });

  final String label;
  final String description;
  final IconData icon;

  /// 额外匹配词：用户可能搜「主题」而不是「组件设置」。
  final List<String> keywords;
  final WidgetBuilder builder;

  bool matches(String query) {
    if (query.isEmpty) return true;
    final haystack = '$label $description ${keywords.join(' ')}';
    return haystack.toLowerCase().contains(query.toLowerCase());
  }
}

/// 打开设置搜索面板，返回用户选中的目的地（取消返回 null）。
Future<SettingsSearchEntry?> showSettingsSearch(
  BuildContext context,
  List<SettingsSearchEntry> entries,
) {
  return showAppSheet<SettingsSearchEntry>(
    context: context,
    builder: (_) => _SettingsSearchSheet(entries: entries),
  );
}

class _SettingsSearchSheet extends StatefulWidget {
  const _SettingsSearchSheet({required this.entries});

  final List<SettingsSearchEntry> entries;

  @override
  State<_SettingsSearchSheet> createState() => _SettingsSearchSheetState();
}

class _SettingsSearchSheetState extends State<_SettingsSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = widget.entries
        .where((entry) => entry.matches(_query))
        .toList();
    return Padding(
      // 输入法弹起时把整个弹层抬到键盘上方，结果列表仍可滚动。
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        snap: true,
        snapSizes: const [0.72, 0.92],
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '搜索设置',
                      style: AppType.section.copyWith(
                        color: AppColors.textPrimary(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${results.length} 项',
                    style: AppType.caption.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: AppTextField(
                controller: _controller,
                autofocus: true,
                hintText: '搜索设置项，例如「备份」「主题」「网络」',
                prefixIcon: Icons.search_rounded,
                textInputAction: TextInputAction.search,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(
                        '没有匹配「${_query.trim()}」的设置',
                        style: AppType.bodyDense.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
                      itemCount: results.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 2),
                      itemBuilder: (context, index) {
                        final entry = results[index];
                        return ListTile(
                          leading: Icon(
                            entry.icon,
                            color: AppColors.accentDeep(context),
                          ),
                          title: Text(entry.label),
                          subtitle: Text(entry.description),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).pop(entry),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
