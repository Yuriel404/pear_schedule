/// 教务院系下拉里的一项：**编号 + 名称**（例如 `065` / 中法工程师学院）。
///
/// 院系会增删改名，因此**一律从教务页面动态抓取**，不写死在代码里。
///
/// 注意 `option` 的 `value` 与「编号」不是一回事：早期院系的 value 就是编号
/// （`value="001"` → `[001]机械工程学院`），但后来新增的院系 value 换成了随机串
/// （`value="0VfOo4Byom"` → `[065]中法工程师学院`、`value="2YiUM8jmHl"` →
/// `[381]紫金战略研究院`）。教师课表里「教师所在院系」那一列给的是**编号**，
/// 所以编号要从选项文本里的 `[xxx]` 取，不能拿 value 当编号。
class DepartmentRef {
  const DepartmentRef({required this.code, required this.name});

  /// 院系编号，例如 `001` / `065` / `381`。
  final String code;

  /// 院系名称，例如 `机械工程学院`（不含 `[001]` 这段编号前缀）。
  final String name;

  /// 解析一个 `<option>`：[value] 是提交用原值，[text] 形如 `[001]机械工程学院`。
  ///
  /// 文本里没有 `[编号]` 前缀时（教务若改版）退回用 [value] 当编号、整段文本当
  /// 名称；value 为空（「-请选择-」这类占位项）返回 null。
  static DepartmentRef? fromOption(String value, String text) {
    final normalizedValue = value.trim();
    final normalizedText = text.replaceAll('\u00a0', ' ').trim();
    if (normalizedValue.isEmpty || normalizedText.isEmpty) {
      return null;
    }
    final match = RegExp(r'^\[([^\]]+)\]\s*(.+)$').firstMatch(normalizedText);
    if (match == null) {
      return DepartmentRef(code: normalizedValue, name: normalizedText);
    }
    final name = match.group(2)!.trim();
    if (name.isEmpty) {
      return null;
    }
    return DepartmentRef(code: match.group(1)!.trim(), name: name);
  }

  Map<String, dynamic> toJson() => {'code': code, 'name': name};

  /// 读回一条缓存；缺字段或为空视为无效数据丢弃。
  static DepartmentRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code']?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    if (code.isEmpty || name.isEmpty) return null;
    return DepartmentRef(code: code, name: name);
  }

  @override
  bool operator ==(Object other) =>
      other is DepartmentRef && other.code == code && other.name == name;

  @override
  int get hashCode => Object.hash(code, name);

  @override
  String toString() => '$name（$code）';
}
