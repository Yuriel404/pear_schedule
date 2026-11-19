import 'package:flutter/widgets.dart';

import 'text_fit.dart';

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

/// 课表卡片上的标题：放得下就排一行，放不下就把分组名整体挪到下一行。
///
/// 单独抽成组件是为了能用组件测试直接验证「分组名不会被裁」——这段逻辑已经
/// 因为「只在 2 行以上生效」漏过一次，靠肉眼看真机截图太容易再漏。
class ScheduleCardTitle extends StatelessWidget {
  const ScheduleCardTitle({
    super.key,
    required this.title,
    required this.groupName,
    required this.maxLines,
    required this.neededLines,
    required this.style,
  });

  /// 已经过 [scheduleCardText] 处理的显示标题。
  final String title;

  /// 同样经过 [scheduleCardText] 处理的分组名，否则尾部匹配不上。
  final String groupName;

  /// 卡片分给标题的行数。
  final int maxLines;

  /// 整串标题按当前宽度需要几行。
  final int neededLines;

  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final split = maxLines < neededLines
        ? splitCardTitleGroup(title, groupName)
        : null;
    if (split == null) {
      return Text(
        title,
        // 超出最后一行的部分硬截断（clip）而不是打省略号：「…」自己会占掉
        // 一个多字的宽度，截断能把这点宽度还给真正要显示的字。
        maxLines: maxLines,
        overflow: TextOverflow.clip,
        style: style,
      );
    }
    // 比课程名小半号、稍细一点：它是后缀信息，不该和课程名抢注意力。
    final groupStyle = style.copyWith(
      fontSize: (style.fontSize ?? 13) - 1.5,
      fontWeight: FontWeight.w600,
    );
    final groupText = '-${split.group}';
    if (maxLines <= 1) {
      return _SingleLineTitle(
        subject: split.subject,
        groupText: groupText,
        style: style,
        groupStyle: groupStyle,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            split.subject,
            maxLines: maxLines - 1,
            overflow: TextOverflow.clip,
            style: style,
          ),
        ),
        // 分组名单独一行也未必放得下：窄列下「篮球（提高）」要六个字宽，
        // 而这一行最多四五个字。缩放到底总比丢掉尾部强。
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            groupText,
            maxLines: 1,
            softWrap: false,
            style: groupStyle,
          ),
        ),
      ],
    );
  }
}

/// 只有一行可用时的标题：分组名完整保留，课程名按剩余宽度省略。
class _SingleLineTitle extends StatelessWidget {
  const _SingleLineTitle({
    required this.subject,
    required this.groupText,
    required this.style,
    required this.groupStyle,
  });

  final String subject;
  final String groupText;
  final TextStyle style;
  final TextStyle groupStyle;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final fullWidth = constraints.maxWidth;
        if (!constraints.hasBoundedWidth || fullWidth <= 0) {
          return Text(
            '$subject$groupText',
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: style,
          );
        }
        final widths = allocateSingleLineTitleWidth(
          fullWidth: fullWidth,
          groupWidth: measureTextWidth(
            text: groupText,
            style: groupStyle,
            textScaler: scaler,
            textDirection: textDirection,
          ),
          minSubjectWidth: measureTextWidth(
            text: '课',
            style: style,
            textScaler: scaler,
            textDirection: textDirection,
          ),
        );
        return Row(
          children: [
            // 课程名占满剩余宽度：Flex 分配不会有浮点误差导致的溢出黄条。
            Expanded(
              child: Text(
                subject,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            SizedBox(
              width: widths.group,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  groupText,
                  maxLines: 1,
                  softWrap: false,
                  style: groupStyle,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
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
///
/// ## 匹配用「宽松相等」，不要求逐字一致
/// 标题是显示层处理过的（[scheduleCardText]：全角括号转半角、拉丁序号转罗马
/// 数字），分组名却常常还是存档里的原文。只做 `endsWith('-分组名')` 的话，
/// 用户一开「全角括号转半角」就匹配失败——`体育(Ⅲ)-篮球(提高)` 与
/// `篮球（提高）` 尾部对不上，直接退回硬截断，分组名又被裁掉。
///
/// 所以改成：取标题最后一个 `-` 之后的一段，与分组名做**归一化比较**
/// （括号统一半角、罗马序号统一）。这样不依赖调用方是否记得先转一遍。
/// 返回的 `group` 取标题里的实际写法，保证渲染出来的分组名与标题同源。
({String subject, String group})? splitCardTitleGroup(
  String title,
  String groupName,
) {
  final text = title.trim();
  final group = groupName.trim();
  if (text.isEmpty || group.isEmpty) {
    return null;
  }
  final dash = text.lastIndexOf('-');
  // `-` 在开头（`-B`）或没有 `-`：没有主体可拆。
  if (dash <= 0) {
    return null;
  }
  final tail = text.substring(dash + 1);
  if (tail.trim().isEmpty || !_sameGroupName(tail, group)) {
    return null;
  }
  final subject = text.substring(0, dash).trim();
  if (subject.isEmpty) {
    return null;
  }
  return (subject: subject, group: tail.trim());
}

/// 两段分组名是否指同一个班：忽略全角/半角括号与罗马数字写法的差异。
bool _sameGroupName(String left, String right) {
  return _normalizeGroupName(left) == _normalizeGroupName(right);
}

String _normalizeGroupName(String value) {
  return unifyRomanNumerals(
    value.trim(),
  ).replaceAll('（', '(').replaceAll('）', ')');
}
