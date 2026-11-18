/// 高频课程名称的稳定简写。
///
/// 只用于课表卡片、桌面小组件和课程提醒等空间紧张的展示位置。课程详情、
/// 成绩、大纲、备份与分享仍使用教务返回的原始课程名。
const Map<String, String> courseNameAbbreviations = {
  '毛泽东思想和中国特色社会主义理论体系概论': '毛概',
  '习近平新时代中国特色社会主义思想概论': '习概',
  '马克思主义基本原理': '马原',
  '中国近现代史纲要': '史纲',
  '思想道德与法治': '思修',
  '大学生职业生涯规划': '生涯规划',
  '概率论与数理统计': '概统',
  '高等数学': '高数',
  '大学物理': '大物',
  '大学英语': '大英',
  '线性代数': '线代',
};

/// 按用户设置决定是否把课程名替换成简写。
///
/// 缩写表是按**裸课名**维护的（`高等数学`），但教务给的课名几乎都带罗马数字
/// 序号与分班后缀（`高等数学（Ⅰ）-B`、`大学英语（Ⅱ）`）。只做整名匹配的话，
/// 公共课一条都命中不了——开关打开了也全是长名字。所以整名没命中时按**最长
/// 前缀**替换，把尾巴原样接回去：`高等数学（Ⅰ）-B` → `高数（Ⅰ）-B`。
///
/// 序号刻意保留：`高数（Ⅰ）` 与 `高数（Ⅱ）` 是两门课，全压成「高数」会分不清。
String courseDisplayName(String courseName, {required bool useAbbreviations}) {
  if (!useAbbreviations) return courseName;
  final name = courseName.trim();
  if (name.isEmpty) return courseName;
  final exact = courseNameAbbreviations[name];
  if (exact != null) return exact;
  String? longest;
  for (final key in courseNameAbbreviations.keys) {
    if (!name.startsWith(key)) continue;
    if (longest == null || key.length > longest.length) longest = key;
  }
  if (longest == null) return courseName;
  return '${courseNameAbbreviations[longest]}'
      '${name.substring(longest.length)}';
}
