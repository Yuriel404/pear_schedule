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

/// 把卡片标题拆成「课程名主体 + 分组名」，只在标题放不下时才用。
///
/// 分组名（`-B`、`-橄榄球`）拼在课程名末尾，卡片一窄就从尾部被裁，于是出现
/// 「课程名完整、分组名只剩一个字」——裁断点正好落在分组名中间。
///
/// 试过在字符之间插 U+2060（WORD JOINER）禁止断行，实测不生效：中文可以在
/// 任意两个字之间断行，Skia 的段落排版照样把「橄榄球」切成「橄榄」+「球」。
/// 所以改在布局层解决：**放不下时把分组名整体挪到单独一行**，由调用方把
/// 标题占的行数减一留给它，总行数不变、也不会多占高度。
///
/// 返回 null 表示「不用拆」：没有分组名、标题不以 `-分组名` 结尾（用户手改过
/// 课程名）、或者单行都放不下时没有任何意义。
({String subject, String group})? splitCardTitleGroup(
  String title,
  String groupName,
) {
  final text = title.trim();
  final group = groupName.trim();
  if (text.isEmpty || group.isEmpty) {
    return null;
  }
  final suffix = '-$group';
  if (!text.endsWith(suffix)) {
    return null;
  }
  final subject = text.substring(0, text.length - suffix.length).trim();
  if (subject.isEmpty) {
    return null;
  }
  return (subject: subject, group: group);
}
