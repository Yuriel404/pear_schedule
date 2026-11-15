import 'package:flutter/material.dart';

/// 课程颜色的「基准盘」。
///
/// 课程存档里存的永远是这里的某个色值，它的下标就是课程的**槽位号**。
/// 渲染时槽位号会被拿去当前配色集取色（见 `courseColorInSet`），所以这张盘
/// 同时承担了「存档格式」和「槽位编号」两个职责，**顺序不能改**：改动顺序会
/// 让所有已存档课程换色。要调整观感请新建配色集，而不是重排这张盘。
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

/// 给一门课稳定分配一个基准色，尽量不和其他课重复。
///
/// 起点用身份键哈希，之后线性探测第一个没被占用的槽位。全占满了（课程超过
/// 40 门）就退回起点色——到这个量级重复已经不可避免，稳定比「尽量不同」重要。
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
