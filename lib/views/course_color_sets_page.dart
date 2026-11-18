import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/motion_spec.dart';
import '../data/course_color_sets.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/app_color_picker.dart';

/// 课程配色集管理页。
///
/// 版式与其它二级设置页一致（大卡片包裹），配色集按「标题 + 展开色块」堆叠，
/// 同时只展开一套。新建可以复制现成的一套，也可以从零起步。
class CourseColorSetsPage extends StatefulWidget {
  const CourseColorSetsPage({super.key});

  @override
  State<CourseColorSetsPage> createState() => _CourseColorSetsPageState();
}

class _CourseColorSetsPageState extends State<CourseColorSetsPage> {
  /// 当前展开的那一套。同时只展开一套，列表始终保持「几行标题」的形状。
  String? _expandedId;
  bool _seeded = false;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final sets = settings.courseColorSets;
        final activeId = settings.activeCourseColorSet.id;
        // 首屏默认把正在用的那套摊开，其余保持一行。
        if (!_seeded) {
          _seeded = true;
          _expandedId = activeId;
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('课程配色'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadow(context),
                      blurRadius: 18,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '配色集',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '课表用哪一套颜色。点开一套可以先看它的颜色，再决定要不要换过去。',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final set in sets)
                      _ColorSetRow(
                        set: set,
                        selected: set.id == activeId,
                        expanded: _expandedId == set.id,
                        onToggle: () => setState(
                          () => _expandedId = _expandedId == set.id
                              ? null
                              : set.id,
                        ),
                        onSelect: () {
                          settings.setCourseColorSetId(set.id);
                          setState(() => _expandedId = set.id);
                        },
                        onEdit: set.builtIn
                            ? null
                            : () => _openEditor(
                                context,
                                initial: set,
                                asCopy: false,
                              ),
                        onDelete: set.builtIn
                            ? null
                            : () => _confirmDelete(context, set),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _createBlank(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('从零开始'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _copyFrom(context, sets),
                          icon: const Icon(Icons.copy_all_rounded, size: 18),
                          label: const Text('复制一套'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 从零起步：给一份中性起步色，用户自己改。
  Future<void> _createBlank(BuildContext context) async {
    const starter = CourseColorSet(
      id: 'draft',
      label: '我的配色',
      colors: [
        Color(0xFFFECACA),
        Color(0xFFFDE68A),
        Color(0xFFBBF7D0),
        Color(0xFFA5F3FC),
        Color(0xFFBFDBFE),
        Color(0xFFDDD6FE),
        Color(0xFFFBCFE8),
        Color(0xFFE5E7EB),
      ],
    );
    await _openEditor(
      context,
      initial: starter,
      asCopy: true,
      defaultName: '我的配色',
    );
  }

  /// 复制现成的一套：先选来源，再进编辑器改名改色。
  Future<void> _copyFrom(
    BuildContext context,
    List<CourseColorSet> sets,
  ) async {
    final picked = await showModalBottomSheet<CourseColorSet>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '复制哪一套',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(sheetContext),
                ),
              ),
            ),
            for (final set in sets)
              ListTile(
                title: Text(set.label),
                subtitle: Text('${set.colors.length} 个颜色'),
                onTap: () => Navigator.of(sheetContext).pop(set),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await _openEditor(context, initial: picked, asCopy: true);
  }

  Future<void> _openEditor(
    BuildContext context, {
    required CourseColorSet initial,
    required bool asCopy,
    String? defaultName,
  }) async {
    final created = await Navigator.of(context).push<CourseColorSet>(
      MaterialPageRoute<CourseColorSet>(
        builder: (_) => CourseColorSetEditorPage(
          initial: initial,
          asCopy: asCopy,
          defaultName: defaultName,
        ),
        settings: const RouteSettings(name: '/settings/theme/colors/edit'),
      ),
    );
    if (created == null || !context.mounted) return;
    final settings = AppScope.of(context).settings;
    await settings.saveCustomCourseColorSet(created);
    await settings.setCourseColorSetId(created.id);
  }

  Future<void> _confirmDelete(BuildContext context, CourseColorSet set) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '删除配色集',
      message: '确定删除「${set.label}」吗？正在使用它的课程会退回默认配色。',
      confirmLabel: '删除',
    );
    if (!confirmed || !context.mounted) return;
    await AppScope.of(context).settings.deleteCustomCourseColorSet(set.id);
  }
}

/// 一套配色集。
///
/// 折叠时只占一行：名称 + 展开箭头。展开后在标题下方另起一行铺色块，用完
/// 收起就回到一行 —— 四五套叠在一起也不会变成一堵色墙。
class _ColorSetRow extends StatelessWidget {
  const _ColorSetRow({
    required this.set,
    required this.selected,
    required this.expanded,
    required this.onToggle,
    required this.onSelect,
    this.onEdit,
    this.onDelete,
  });

  final CourseColorSet set;
  final bool selected;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final distinct = <Color>{...set.colors}.toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            // 点标题行只负责展开/收起。换全局配色是「使用这套」按钮的事 ——
            // 想看一眼颜色却顺手把整套课表换掉，代价太大。
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                children: [
                  Text(
                    set.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? AppColors.accentDeep(context)
                          : AppColors.textPrimary(context),
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentDeep(context).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '当前',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accentDeep(context),
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    tooltip: expanded ? '收起颜色' : '展开颜色',
                    onPressed: onToggle,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 22,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: MotionSpec.durationOf(context, MotionSpec.micro),
          curve: MotionSpec.decelerate,
          alignment: Alignment.topCenter,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 色块单独一行横向排开，和标题不挤在一起。
                      SizedBox(
                        height: 28,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.zero,
                          itemCount: distinct.length,
                          itemExtent: 34,
                          itemBuilder: (context, index) {
                            final color = distinct[index];
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: AppColors.isDark(context)
                                      ? AppColors.courseCardColor(
                                          context,
                                          color,
                                          customColorValue: color.toARGB32(),
                                        )
                                      : color,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: AppColors.isDark(context)
                                        ? const Color(0x33FFFFFF)
                                        : const Color(0x16000000),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            '${distinct.length} 个颜色，'
                            '${set.builtIn ? '内置' : '自建'}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                          const Spacer(),
                          if (!selected)
                            _rowAction(
                              context,
                              label: '使用这套',
                              icon: Icons.check_rounded,
                              onPressed: onSelect,
                            ),
                          if (!set.builtIn) ...[
                            const SizedBox(width: 4),
                            _rowAction(
                              context,
                              label: '编辑',
                              icon: Icons.edit_outlined,
                              onPressed: onEdit,
                            ),
                            const SizedBox(width: 4),
                            _rowAction(
                              context,
                              label: '删除',
                              icon: Icons.delete_outline_rounded,
                              onPressed: onDelete,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Divider(height: 1, color: AppColors.divider(context)),
      ],
    );
  }

  Widget _rowAction(
    BuildContext context, {
    required String label,
    required IconData icon,
    VoidCallback? onPressed,
  }) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: AppColors.textSecondary(context),
        textStyle: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontSize: 11.5),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(label),
    );
  }
}

/// 配色集编辑器：改名、换色、增删颜色。
///
/// 保存后返回一份新的 [CourseColorSet]，由调用方负责落盘与切换。
class CourseColorSetEditorPage extends StatefulWidget {
  const CourseColorSetEditorPage({
    super.key,
    required this.initial,
    this.asCopy = true,
    this.defaultName,
  });

  /// 起点：编辑已有配色集时是它自己，新建时是当前生效的那套（复制一份）。
  final CourseColorSet initial;

  /// true = 另存为新集合（保留起点不变）；false = 就地编辑 [initial]。
  final bool asCopy;

  /// 新建时的初始名称；不传则用「起点名 + 副本」。
  final String? defaultName;

  @override
  State<CourseColorSetEditorPage> createState() =>
      _CourseColorSetEditorPageState();
}

class _CourseColorSetEditorPageState extends State<CourseColorSetEditorPage> {
  late final TextEditingController _name = TextEditingController(
    text:
        widget.defaultName ??
        (widget.asCopy ? '${widget.initial.label} 副本' : widget.initial.label),
  );
  late final List<Color> _colors = [...widget.initial.colors];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => _name.text.trim().isNotEmpty && _colors.length >= 2;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.asCopy ? '新建配色集' : '编辑配色集'),
        backgroundColor: Colors.transparent,
        actions: [
          TextButton(
            onPressed: _canSave ? _save : null,
            child: const Text('保存'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          TextField(
            controller: _name,
            maxLength: 16,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '名称',
              counterText: '',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  '颜色（${_colors.length} 个）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _addColor,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '课程按槽位顺序取色。调整顺序、增删颜色都会让课程换到别的颜色上，'
            '改完可以回课表确认一眼。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var index = 0; index < _colors.length; index++)
                _EditableSwatch(
                  color: _colors[index],
                  onTap: () => _pickColor(index),
                  onRemove: _colors.length > 2
                      ? () => setState(() => _colors.removeAt(index))
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickColor(int index) async {
    final picked = await showAppColorPicker(context, initial: _colors[index]);
    if (picked == null || !mounted) return;
    setState(() => _colors[index] = picked);
  }

  Future<void> _addColor() async {
    final picked = await showAppColorPicker(
      context,
      initial: _colors.isEmpty ? AppColors.primary : _colors.last,
      title: '添加颜色',
    );
    if (picked == null || !mounted) return;
    setState(() => _colors.add(picked));
  }

  void _save() {
    final label = _name.text.trim();
    if (label.isEmpty || _colors.length < 2) return;
    Navigator.of(context).pop(
      CourseColorSet(
        // 就地编辑保留 id，让正在引用它的设置继续有效；另存为新集合才生成新 id。
        id: widget.asCopy
            ? 'user:${DateTime.now().millisecondsSinceEpoch}'
            : widget.initial.id,
        label: label,
        colors: List.unmodifiable(_colors),
      ),
    );
  }
}

class _EditableSwatch extends StatelessWidget {
  const _EditableSwatch({
    required this.color,
    required this.onTap,
    this.onRemove,
  });

  final Color color;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final surface = AppColors.courseCardColor(
      context,
      color,
      customColorValue: color.toARGB32(),
    );
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Material(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider(context)),
                  ),
                ),
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              right: -6,
              top: -6,
              child: Material(
                color: AppColors.card(context),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.close_rounded,
                      size: 13,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 供设置页在「没有可用配色集」时兜底调用。
Future<void> openCourseColorSetsPage(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const CourseColorSetsPage(),
      settings: const RouteSettings(name: '/settings/theme/colors'),
    ),
  );
}
