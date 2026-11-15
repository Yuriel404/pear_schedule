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
String courseDisplayName(String courseName, {required bool useAbbreviations}) {
  if (!useAbbreviations) return courseName;
  return courseNameAbbreviations[courseName.trim()] ?? courseName;
}
