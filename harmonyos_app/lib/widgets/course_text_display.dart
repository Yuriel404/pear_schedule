/// 课表卡片上的文本：按设置把全角括号「（）」换成半角「()」。
///
/// 教务的课程名与地点里全角括号很常见，一个「（」就占满一个字宽；换成
/// 半角后同一行能多放几个字，格子越窄越明显。
///
/// 只作用于卡片显示：存档、详情页、编辑器与日历导出看到的都是原文，
/// 因此这里做的是「渲染时替换」而不是改数据。
String scheduleCardText(String text, {required bool halfWidthBrackets}) {
  if (!halfWidthBrackets) return text;
  return text.replaceAll('（', '(').replaceAll('）', ')');
}
