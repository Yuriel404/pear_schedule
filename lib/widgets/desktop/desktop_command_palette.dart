import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_colors.dart';
import '../../app/motion_spec.dart';
import '../../app/app_typography.dart';

/// 命令面板里的一条命令。
///
/// 面板本身不关心命令从哪来：页面、设置、同步、主题切换都只提供 [onInvoke]。
/// 这样壳层不需要认识业务数据，测试也能直接构造几条假命令验证交互。
class DesktopCommand {
  const DesktopCommand({
    required this.id,
    required this.label,
    required this.icon,
    required this.onInvoke,
    this.description = '',
    this.keywords = const <String>[],
    this.shortcut,
    this.showOnEmptyQuery = true,
  });

  /// 稳定标识；测试与后续收藏命令都靠它。
  final String id;
  final String label;
  final String description;
  final IconData icon;
  final List<String> keywords;
  final String? shortcut;

  /// 搜索词为空时是否列出。课程、周次这类可搜索条目设为 false，避免一打开
  /// 面板就看到几十条低频命令；输入关键词后才出现，符合「按需发现」。
  final bool showOnEmptyQuery;

  final VoidCallback onInvoke;

  bool matches(String query) {
    if (query.isEmpty) return true;
    final needle = query.toLowerCase();
    if (label.toLowerCase().contains(needle)) return true;
    if (description.toLowerCase().contains(needle)) return true;
    for (final keyword in keywords) {
      if (keyword.toLowerCase().contains(needle)) return true;
    }
    return false;
  }
}

/// 打开桌面端命令面板（Ctrl/Cmd+K）。
///
/// 用「先返回选中的命令，再在关闭后执行」的顺序：命令回调可能打开新路由或
/// 弹窗，如果还在对话框的 Navigator 栈里调用，很容易叠出第二个路由。
Future<void> showDesktopCommandPalette(
  BuildContext context, {
  required List<DesktopCommand> commands,
}) async {
  if (commands.isEmpty) return;
  final selected = await showDialog<DesktopCommand>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭命令面板',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (dialogContext) {
      return DesktopCommandPalette(commands: commands);
    },
  );
  if (selected == null) return;
  selected.onInvoke();
}

/// 命令面板本体（不含路由）。
///
/// 支持键盘：上下选择、回车执行、Esc 关闭；也支持鼠标点击与搜索过滤。
class DesktopCommandPalette extends StatefulWidget {
  const DesktopCommandPalette({super.key, required this.commands});

  final List<DesktopCommand> commands;

  @override
  State<DesktopCommandPalette> createState() => _DesktopCommandPaletteState();
}

class _DesktopCommandPaletteState extends State<DesktopCommandPalette> {
  final TextEditingController _query = TextEditingController();
  late final FocusNode _inputFocus = FocusNode(onKeyEvent: _handleKeyEvent);
  int _selected = 0;
  String _lastQuery = '';

  List<DesktopCommand> get _filtered {
    final query = _query.text.trim();
    return [
      for (final command in widget.commands)
        if ((query.isNotEmpty || command.showOnEmptyQuery) &&
            command.matches(query))
          command,
    ];
  }

  @override
  void dispose() {
    _query.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _close() {
    Navigator.of(context).maybePop();
  }

  void _invoke(DesktopCommand command) {
    Navigator.of(context).pop(command);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final results = _filtered;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (results.isEmpty) return KeyEventResult.handled;
      setState(() => _selected = (_selected + 1) % results.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (results.isEmpty) return KeyEventResult.handled;
      setState(
        () => _selected = (_selected - 1 + results.length) % results.length,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (results.isEmpty) return KeyEventResult.handled;
      final index = _selected.clamp(0, results.length - 1);
      _invoke(results[index]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final results = _filtered;
    // 搜索词变化时回到第一项；滚动定位与键盘选择保持在同一个列表上。
    if (_query.text != _lastQuery) {
      _lastQuery = _query.text;
      _selected = 0;
    }
    if (results.isNotEmpty) {
      _selected = _selected.clamp(0, results.length - 1);
    }
    final secondary = AppColors.textSecondary(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 500),
        child: Material(
          color: AppColors.surfaceHigh(context),
          surfaceTintColor: Colors.transparent,
          elevation: 14,
          shadowColor: Colors.black.withValues(alpha: 0.22),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: AppColors.divider(context).withValues(alpha: 0.8),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSearchField(context),
              Divider(
                height: 1,
                thickness: 1,
                color: AppColors.divider(context).withValues(alpha: 0.7),
              ),
              Flexible(
                child: results.isEmpty
                    ? _buildEmpty(context)
                    : _buildResults(context, results),
              ),
              _buildFooter(context, secondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            size: 21,
            color: AppColors.textSecondary(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _query,
              focusNode: _inputFocus,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                final results = _filtered;
                if (results.isEmpty) return;
                _invoke(results[_selected.clamp(0, results.length - 1)]);
              },
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              // 命令面板是无框搜索：只保留提示文案，输入框的填充、描边、
              // 提示字号继续走全局主题与 appFieldDecoration 的统一口径。
              decoration: const InputDecoration.collapsed(hintText: '搜索页面与操作'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context, List<DesktopCommand> results) {
    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final command = results[index];
        final selected = index == _selected;
        return _CommandRow(
          command: command,
          selected: selected,
          onTap: () => _invoke(command),
          onHover: () {
            if (_selected != index) setState(() => _selected = index);
          },
        );
      },
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.manage_search_rounded,
            size: 34,
            color: AppColors.textSecondary(context).withValues(alpha: 0.7),
          ),
          const SizedBox(height: 10),
          Text(
            '没有匹配的命令',
            style: AppType.bodyDense.copyWith(
              color: AppColors.textPrimary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '换个关键词试试，或按 Esc 关闭',
            style: AppType.secondary.copyWith(
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context, Color secondary) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context).withValues(alpha: 0.75),
        border: Border(
          top: BorderSide(
            color: AppColors.divider(context).withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 14,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _KeyHint(label: '↑↓', text: '选择'),
                  _KeyHint(label: 'Enter', text: '执行'),
                  _KeyHint(label: 'Esc', text: '关闭'),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Ctrl K',
              style: TextStyle(
                color: secondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommandRow extends StatelessWidget {
  const _CommandRow({
    required this.command,
    required this.selected,
    required this.onTap,
    required this.onHover,
  });

  final DesktopCommand command;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final primary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      label: command.label,
      hint: command.description.isEmpty ? null : command.description,
      child: MouseRegion(
        onHover: (_) => onHover(),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: AnimatedContainer(
              duration: MotionSpec.short,
              curve: Curves.easeOut,
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.accentTint(context)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.card(context)
                          : AppColors.cardSoft(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(command.icon, size: 18, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          command.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: primary,
                            fontSize: 13.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            height: 1.25,
                          ),
                        ),
                        if (command.description.isNotEmpty)
                          Text(
                            command.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: secondary,
                              fontSize: 11,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (command.shortcut != null) ...[
                    const SizedBox(width: 10),
                    _KeyHint(label: command.shortcut!, text: null),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyHint extends StatelessWidget {
  const _KeyHint({required this.label, required this.text});

  final String label;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: AppColors.divider(context).withValues(alpha: 0.9),
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
        if (text != null) ...[
          const SizedBox(width: 5),
          Text(
            text!,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 11,
            ),
          ),
        ],
      ],
    );
  }
}
