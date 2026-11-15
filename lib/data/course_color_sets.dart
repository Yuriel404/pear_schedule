import 'package:flutter/material.dart';

import 'course_color_palette.dart';

/// 一个课程配色集：一组有序的颜色槽位。
///
/// 课程本身只保存「基准色」（即 [courseColorPalette] 里的某一个色值，天然对应
/// 一个槽位号），渲染时再用槽位号去配色集里取色。这样换配色集只是换一张
/// 「槽位 → 颜色」的解析表，课程存档和分享数据都不用改。
///
/// 之所以要显式的槽位概念，是因为以前用 `courseColorPalette.indexOf` 直接拿
/// 索引再取新集合的同索引位置，隐含假设所有集合等长、且第 n 个颜色语义一致。
/// 用户自建集合长度任意（6 个色也可能），同索引映射会立刻错位；改成取模后
/// 任何长度都能工作，代价是课程数超过集合容量时必然重复，界面上会如实提示。
class CourseColorSet {
  const CourseColorSet({
    required this.id,
    required this.label,
    required this.colors,
    this.description = '',
    this.builtIn = false,
  });

  /// 稳定标识。内置集合沿用旧存档值（`fresh` / `ocean` / …），
  /// 自建集合用 `user:<时间戳>`，两者在同一个命名空间里，不会撞。
  final String id;
  final String label;
  final String description;
  final List<Color> colors;
  final bool builtIn;

  bool get isValid => colors.isNotEmpty;

  /// 这套配色最多能同时区分多少门课。
  int get capacity => colors.length;

  CourseColorSet copyWith({
    String? label,
    String? description,
    List<Color>? colors,
  }) {
    return CourseColorSet(
      id: id,
      label: label ?? this.label,
      description: description ?? this.description,
      colors: colors ?? this.colors,
      builtIn: builtIn,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (description.isNotEmpty) 'desc': description,
    'colors': [for (final color in colors) color.toARGB32()],
  };

  /// 解析存档。任何一项不合法就返回 null，由调用方跳过——配色集坏掉不该
  /// 让整个设置页起不来。
  static CourseColorSet? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final colors = <Color>[];
    final rawColors = raw['colors'];
    if (rawColors is List) {
      for (final item in rawColors) {
        if (item is num) colors.add(Color(item.toInt()));
      }
    }
    if (colors.isEmpty) return null;
    return CourseColorSet(
      id: id,
      label: raw['label']?.toString().trim().isNotEmpty == true
          ? raw['label'].toString().trim()
          : '未命名配色',
      description: raw['desc']?.toString() ?? '',
      colors: List.unmodifiable(colors),
      builtIn: false,
    );
  }
}

/// 默认配色集：沿用最初的 40 色柔和多彩盘，课程存档色就是它本身。
const String defaultCourseColorSetId = 'fresh';

const _oceanColors = <Color>[
  Color(0xFF8FD3C7),
  Color(0xFF8DB6F7),
  Color(0xFF90DBF4),
  Color(0xFFA8DADC),
  Color(0xFFBDE0FE),
  Color(0xFFCDECEF),
  Color(0xFFB7E4E7),
  Color(0xFFC9D7FF),
  Color(0xFFD7E3FF),
  Color(0xFFA0C4FF),
  Color(0xFFBEE9E8),
  Color(0xFFC8F1E8),
  Color(0xFF9CC5E7),
  Color(0xFFB8E1FF),
  Color(0xFFD6F0FF),
  Color(0xFFCFE8FF),
];

const _sunsetColors = <Color>[
  Color(0xFFF6C177),
  Color(0xFFF2B8A0),
  Color(0xFFFFD6A5),
  Color(0xFFFFC8DD),
  Color(0xFFF4A7A7),
  Color(0xFFFFE0B8),
  Color(0xFFFFD9C0),
  Color(0xFFFFC6D9),
  Color(0xFFF9C89B),
  Color(0xFFFFDCE8),
  Color(0xFFE9C46A),
  Color(0xFFF7D6A3),
  Color(0xFFF5C9B8),
  Color(0xFFFFE6B3),
  Color(0xFFF8C8DC),
  Color(0xFFFFD1B8),
];

const _contrastColors = <Color>[
  Color(0xFF7FD1C1),
  Color(0xFF84B8FF),
  Color(0xFF7DDAF2),
  Color(0xFFA8DADC),
  Color(0xFF90C7FF),
  Color(0xFF9ED8C7),
  Color(0xFFF3C969),
  Color(0xFFF3A88F),
  Color(0xFFF3A6C7),
  Color(0xFFB8A8F5),
  Color(0xFFA6CC7A),
  Color(0xFF86D7D0),
  Color(0xFFFFB49A),
  Color(0xFFF2D06B),
  Color(0xFF8EC9F5),
  Color(0xFFC7A8EF),
];

/// Tailwind CSS 的 200 阶：同一明度、色相绕满一圈。
///
/// 参考 https://tailwindcss.com/docs/customizing-colors —— 这套色阶是手工配平过的，
/// 明度一致，所以课程卡片摆在一起不会有「某一块突然更亮」的感觉。
const _paperColors = <Color>[
  Color(0xFFFECACA),
  Color(0xFFFED7AA),
  Color(0xFFFDE68A),
  Color(0xFFFEF08A),
  Color(0xFFD9F99D),
  Color(0xFFBBF7D0),
  Color(0xFFA7F3D0),
  Color(0xFF99F6E4),
  Color(0xFFA5F3FC),
  Color(0xFFBAE6FD),
  Color(0xFFBFDBFE),
  Color(0xFFC7D2FE),
  Color(0xFFDDD6FE),
  Color(0xFFE9D5FF),
  Color(0xFFF5D0FE),
  Color(0xFFFBCFE8),
  Color(0xFFFECDD3),
];

/// Tailwind 的 100 阶：更淡一档，整屏看起来更安静。
const _mistColors = <Color>[
  Color(0xFFFEE2E2),
  Color(0xFFFFEDD5),
  Color(0xFFFEF3C7),
  Color(0xFFFEF9C3),
  Color(0xFFECFCCB),
  Color(0xFFDCFCE7),
  Color(0xFFD1FAE5),
  Color(0xFFCCFBF1),
  Color(0xFFCFFAFE),
  Color(0xFFE0F2FE),
  Color(0xFFDBEAFE),
  Color(0xFFE0E7FF),
  Color(0xFFEDE9FE),
  Color(0xFFF3E8FF),
  Color(0xFFFAE8FF),
  Color(0xFFFCE7F3),
  Color(0xFFFFE4E6),
];

/// 莫兰迪灰调：低饱和、明度接近，靠色相区分，适合不想让课表抢眼的场合。
const _morandiColors = <Color>[
  Color(0xFFD9C9C9),
  Color(0xFFD5C7BE),
  Color(0xFFDFDCD3),
  Color(0xFFD4D6C2),
  Color(0xFFD1D9C9),
  Color(0xFFC1D5BE),
  Color(0xFFD3DFD6),
  Color(0xFFC2D6CF),
  Color(0xFFC9D9D9),
  Color(0xFFBECCD5),
  Color(0xFFD3D6DF),
  Color(0xFFC4C2D6),
  Color(0xFFD1C9D9),
  Color(0xFFD2BED5),
  Color(0xFFDFD3DC),
  Color(0xFFD6C2C9),
];

/// 内置配色集。顺序即展示顺序，第一项为默认。
const builtInCourseColorSets = <CourseColorSet>[
  CourseColorSet(
    id: defaultCourseColorSetId,
    label: '清新多彩',
    description: '柔和的多色盘，容量 40 门课',
    colors: courseColorPalette,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'ocean',
    label: '海盐冷色',
    description: '蓝、青、薄荷为主，整体更清爽',
    colors: _oceanColors,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'sunset',
    label: '暖阳',
    description: '珊瑚、杏黄、粉色为主，更温暖',
    colors: _sunsetColors,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'contrast',
    label: '高对比',
    description: '颜色更明确，相邻课程更容易区分',
    colors: _contrastColors,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'paper',
    label: '纸感',
    description: '取自 Tailwind 200 阶，明度统一、色调通透',
    colors: _paperColors,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'mist',
    label: '薄雾',
    description: 'Tailwind 100 阶，比纸感更淡，整屏更安静',
    colors: _mistColors,
    builtIn: true,
  ),
  CourseColorSet(
    id: 'morandi',
    label: '莫兰迪',
    description: '低饱和灰调，靠色相区分，不抢视线',
    colors: _morandiColors,
    builtIn: true,
  ),
];

/// 按 id 在「内置 + 自建」里找配色集；找不到回落到默认集。
CourseColorSet resolveCourseColorSet(Iterable<CourseColorSet> all, String? id) {
  final target = id?.trim();
  if (target != null && target.isNotEmpty) {
    for (final set in all) {
      if (set.id == target) return set;
    }
  }
  return builtInCourseColorSets.first;
}

/// 把课程的基准色解析成当前配色集里的实际颜色。
///
/// 基准色一定来自 [courseColorPalette]（分配逻辑保证），所以正常路径就是
/// 「槽位号对集合容量取模」。未知基准色（历史数据、外部导入）用色值哈希兜底，
/// 至少保证同一门课每次得到同一个颜色。
Color courseColorInSet(Color baseColor, CourseColorSet set) {
  if (set.colors.isEmpty) return baseColor;
  final slot = courseColorPalette.indexOf(baseColor);
  if (slot < 0) {
    return set.colors[baseColor.toARGB32().abs() % set.colors.length];
  }
  // 默认集就是基准色本身，直接返回，避免一次无意义的取模比较。
  if (set.colors.length > slot && set.colors[slot] == baseColor) {
    return baseColor;
  }
  return set.colors[slot % set.colors.length];
}

/// 十六进制色值文本，形如 `A8DADC`（不含 `#`，统一大写）。
///
/// 只输出 6 位 RGB：课程颜色都是不透明的，带上 `FF` 前缀反而让人以为可以调
/// 透明度，而实际上透明色在课表上会直接透出背景网格，没有可用场景。
String formatHexColor(Color color) {
  final argb = color.toARGB32();
  return (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
}

/// 解析用户输入的十六进制色值。
///
/// 接受 `#A8DADC`、`A8DADC`、`a8dadc`，也接受常见的三位缩写 `#ABC`
/// （按 CSS 规则展开成 `AABBCC`）。返回值为不透明的颜色，非法输入返回 null
/// —— 由调用方决定是提示还是继续等待输入。
Color? parseHexColor(String raw) {
  var text = raw.trim().replaceAll('#', '').replaceAll(' ', '');
  if (text.length == 3) {
    text = text.split('').map((char) => '$char$char').join();
  }
  if (text.length != 6) return null;
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text)) return null;
  return Color(0xFF000000 | int.parse(text, radix: 16));
}
