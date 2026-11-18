/// 课表卡片上的文本：统一罗马数字序号，并按设置把全角括号「（）」换成半角「()」。
///
/// 教务的课程名与地点里全角括号很常见，一个「（」就占满一个字宽；换成
/// 半角后同一行能多放几个字，格子越窄越明显。
///
/// 只作用于卡片显示：存档、详情页、编辑器与日历导出看到的都是原文，
/// 因此这里做的是「渲染时替换」而不是改数据。
String scheduleCardText(String text, {required bool halfWidthBrackets}) {
  final unified = unifyRomanNumerals(text);
  if (!halfWidthBrackets) return unified;
  return unified.replaceAll('（', '(').replaceAll('）', ')');
}

/// 拉丁字母写的罗马序号 → Unicode 罗马数字：`(I)` → `(Ⅰ)`、`基础日语III` → `基础日语Ⅲ`。
///
/// 教务两种写法都在用，同一系列课程经常一半一半（`程序设计基础（I）` 与
/// `程序设计基础（Ⅰ）` 并存）。两者视觉上几乎一样、字符却不同，卡片相邻排开
/// 就会显出一个宽一个窄，学生截图核对时也搜不到一起。
///
/// **只在能确定是序号的位置替换**，不做全局字母替换——教务的课名里有
/// `MIX 信号处理`、`VISUAL C++`、`Midas NFX 有限元分析软件`，无差别替换会毁掉它们：
/// - 括号内整段就是罗马数字：`(I)`、`（iv）`、`( II )`；
/// - 紧跟中文且位于结尾的裸序号：`基础日语III`、`大学英语iv`。
String unifyRomanNumerals(String text) {
  if (text.isEmpty) return text;
  var result = text.replaceAllMapped(_bracketedLatinNumeral, (match) {
    final numeral = _latinToRomanNumeral[match.group(2)!.toLowerCase()];
    if (numeral == null) return match.group(0)!;
    return '${match.group(1)}$numeral${match.group(3)}';
  });
  result = result.replaceAllMapped(_trailingLatinNumeral, (match) {
    final numeral = _latinToRomanNumeral[match.group(2)!.toLowerCase()];
    if (numeral == null) return match.group(0)!;
    return '${match.group(1)}$numeral';
  });
  return result;
}

/// 最长匹配在前，否则 `III` 会先被 `I` 吃掉一段。
const String _latinNumeralPattern = 'VIII|VII|VI|IV|IX|III|II|I|V|X';

final RegExp _bracketedLatinNumeral = RegExp(
  '([（(])\\s*($_latinNumeralPattern)\\s*([）)])',
  caseSensitive: false,
);

/// 裸序号只认「中文后面、位于结尾」这一种，`MIX` / `AI` 这类英文尾巴碰不到。
final RegExp _trailingLatinNumeral = RegExp(
  '([\\u4e00-\\u9fff])($_latinNumeralPattern)\$',
  caseSensitive: false,
);

const Map<String, String> _latinToRomanNumeral = {
  'i': 'Ⅰ',
  'ii': 'Ⅱ',
  'iii': 'Ⅲ',
  'iv': 'Ⅳ',
  'v': 'Ⅴ',
  'vi': 'Ⅵ',
  'vii': 'Ⅶ',
  'viii': 'Ⅷ',
  'ix': 'Ⅸ',
  'x': 'Ⅹ',
};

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
