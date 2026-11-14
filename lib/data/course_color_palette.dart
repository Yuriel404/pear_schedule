import 'package:flutter/material.dart';

const courseColorPalette = <Color>[
  Color(0xFF8FD3C7),
  Color(0xFFF6C177),
  Color(0xFF8DB6F7),
  Color(0xFFA9D18E),
  Color(0xFFB39DDB),
  Color(0xFFF4A7A7),
  Color(0xFF9CC5E7),
  Color(0xFFF2B8A0),
  Color(0xFFAED9A0),
  Color(0xFFFFD6A5),
  Color(0xFFA0C4FF),
  Color(0xFFCDB4DB),
  Color(0xFF90DBF4),
  Color(0xFFFFC8DD),
  Color(0xFFBDE0FE),
  Color(0xFFD9ED92),
  Color(0xFFFFADAD),
  Color(0xFFCAFFBF),
  Color(0xFFFDFFB6),
  Color(0xFFA8DADC),
  Color(0xFFE9C46A),
  Color(0xFFD6C7FF),
  Color(0xFFBFD9FF),
  Color(0xFFFFD6E5),
  Color(0xFFCDECCF),
  Color(0xFFFFE0B8),
  Color(0xFFFFD9C0),
  Color(0xFFB8E1FF),
  Color(0xFFE6D0FF),
  Color(0xFFB7E4C7),
  Color(0xFFFFE8A3),
  Color(0xFFFFC6D9),
  Color(0xFFC7F0DB),
  Color(0xFFC9D7FF),
  Color(0xFFFFD7BA),
  Color(0xFFD6F5B0),
  Color(0xFFBEE9E8),
  Color(0xFFF9C89B),
  Color(0xFFE3C8FF),
  Color(0xFFFFDCE8),
];

const _oceanCoursePalette = <Color>[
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

const _sunsetCoursePalette = <Color>[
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

const _contrastCoursePalette = <Color>[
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

/// 课程卡片的整体配色方案。
///
/// 课程本身仍保存原来的基准色；切换方案只在渲染时映射到另一套调色板，
/// 不重写课表存档，换回默认方案即可完全恢复。
enum CourseColorScheme {
  fresh(
    storageValue: 'fresh',
    label: '清新多彩',
    description: '当前默认的柔和多彩配色',
    palette: courseColorPalette,
  ),
  ocean(
    storageValue: 'ocean',
    label: '海盐冷色',
    description: '蓝、青、薄荷为主，整体更清爽',
    palette: _oceanCoursePalette,
  ),
  sunset(
    storageValue: 'sunset',
    label: '暖阳',
    description: '珊瑚、杏黄、粉色为主，更温暖',
    palette: _sunsetCoursePalette,
  ),
  contrast(
    storageValue: 'contrast',
    label: '高对比',
    description: '颜色更明确，课程之间更容易区分',
    palette: _contrastCoursePalette,
  );

  const CourseColorScheme({
    required this.storageValue,
    required this.label,
    required this.description,
    required this.palette,
  });

  final String storageValue;
  final String label;
  final String description;
  final List<Color> palette;

  static CourseColorScheme fromStorage(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return fresh;
  }
}

Color courseColorForScheme(Color baseColor, CourseColorScheme scheme) {
  if (scheme == CourseColorScheme.fresh) return baseColor;
  final baseIndex = courseColorPalette.indexOf(baseColor);
  final index = baseIndex >= 0
      ? baseIndex
      : baseColor.toARGB32().abs() % scheme.palette.length;
  return scheme.palette[index % scheme.palette.length];
}

Color allocateCourseColor(
  String key, {
  required Map<String, Color> assignedColors,
  required Set<int> usedColorValues,
}) {
  final normalizedKey = key.trim().isEmpty ? '未命名课程' : key.trim();
  final existing = assignedColors[normalizedKey];
  if (existing != null) {
    return existing;
  }

  final startIndex = normalizedKey.hashCode.abs() % courseColorPalette.length;
  for (var offset = 0; offset < courseColorPalette.length; offset++) {
    final candidate =
        courseColorPalette[(startIndex + offset) % courseColorPalette.length];
    if (usedColorValues.add(candidate.toARGB32())) {
      assignedColors[normalizedKey] = candidate;
      return candidate;
    }
  }

  final fallback = courseColorPalette[startIndex];
  assignedColors[normalizedKey] = fallback;
  return fallback;
}
