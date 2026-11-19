/// 底部导航条（应用/课表/个人）的呈现方式。
///
/// 1.2.x 把底栏改成了浮在内容上方的胶囊。有用户觉得「课程从胶囊身后穿过」
/// 不好看，所以这里把两个决定观感的部分拆成独立开关：
/// - 样式本身：浮在内容上方，还是贴在屏幕底部；
/// - 内容是否允许从底栏下方穿过（仅悬浮样式下有意义）。
enum NavBarStyle {
  /// 悬浮：带圆角与投影的胶囊，四周留出间距，内容可以从它身后穿过。
  floating,

  /// 底部：横贯整宽、贴在屏幕最下方的一条，内容到它上沿为止。
  docked;

  /// 存档值（存 [name]，读回时未知值一律回落到 [floating]）。
  String get storageValue => name;

  /// 设置页上的短标签。
  String get label => switch (this) {
    floating => '悬浮',
    docked => '底部',
  };

  /// 设置页上的说明。
  String get description => switch (this) {
    floating => '导航条浮在内容上方，四周留出间距。',
    docked => '导航条贴在屏幕底部，横贯整宽。',
  };

  /// 从存档值还原；未知 / 空值回落到 [floating]。
  static NavBarStyle fromStorage(String? value) {
    for (final style in values) {
      if (style.name == value) return style;
    }
    return floating;
  }
}
