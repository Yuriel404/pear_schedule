/// 应用中心里「功能入口」的呈现方式。
///
/// 18 个入口在两列卡片下要占九行，一屏只看得见六张卡，是「找不到功能」的
/// 主因。这里把密度做成可选项，而不是替所有用户改默认观感：
/// - [card]：1.1.8 以来的两列大卡片，信息最全，占屏最多，也是默认值；
/// - [grid]：四列图标网格，一屏能看到全部入口；
/// - [list]：单列列表，保留状态文案，适合大屏与习惯上下扫的用户。
///
/// 三种布局共用同一套「常用」收藏，切换布局不会改变收藏内容。
enum AppCenterLayout {
  /// 两列大卡片（默认，保持升级前的观感）。
  card,

  /// 图标网格：图标 + 单行标题，没有副标题。
  grid,

  /// 单列列表：小图标 + 标题 + 状态文案。
  list;

  /// 存档值：存 [name]，读回时未知值一律回落到 [card]。
  String get storageValue => name;

  /// 页内切换与设置页共用的短标签。
  String get label => switch (this) {
    card => '卡片',
    grid => '图标',
    list => '列表',
  };

  /// 设置页上的说明。
  String get description => switch (this) {
    card => '两列大卡片，信息最全，占屏最多。',
    grid => '四列图标，一屏看全所有入口。',
    list => '单列列表，保留每个入口的状态文案。',
  };

  /// 从存档值还原；未知 / 空值回落到 [card]。
  static AppCenterLayout fromStorage(String? value) {
    for (final layout in values) {
      if (layout.name == value) return layout;
    }
    return card;
  }
}
