import 'package:flutter/material.dart';

/// 全应用统一的「新建 / 发布」入口。
///
/// 失物招领与师生服务平台都把创建动作放在右下角圆形 FAB：这是 Material
/// 对「创建」这个首要动作的标准位置，也比标题栏的 + 更贴近拇指。页面只传
/// 回调，不再各写一个大小、图标都不一样的 IconButton。
class AppComposeFab extends StatelessWidget {
  const AppComposeFab({
    super.key,
    required this.onPressed,
    this.tooltip = '发布',
    this.heroTag,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      heroTag: heroTag,
      tooltip: tooltip,
      onPressed: onPressed,
      child: const Icon(Icons.add_rounded),
    );
  }
}
