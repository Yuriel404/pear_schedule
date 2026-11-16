/// 云端功能开关：控制「审核中 / 灰度中」功能是否对用户可见。
///
/// 设计原则是 **fail-closed（默认关闭）**：只有云端 JSON 里明确写了 `true`
/// 才放行。字段缺失、类型不对、整个文件拉不到，一律当作「未开启」。
/// 这样新功能在没有云端配置、CDN 故障、被劫持等情况下都不会意外暴露。
///
/// JSON 形如：
/// ```json
/// {
///   "baiduNetdisk": false,
///   "baiduPromo": true,
///   "baiduPromoText": "百度网盘学生SVIP卡仅需158/年",
///   "baiduPromoUrl": "https://pan.baidu.com/..."
/// }
/// ```
/// 也可以包一层 `features`：
/// ```json
/// { "features": { "baiduNetdisk": true } }
/// ```
class RemoteFeatureFlags {
  const RemoteFeatureFlags({
    this.baiduNetdiskEnabled = false,
    this.baiduPromoEnabled = true,
    this.baiduPromoText = RemoteFeatureFlags.defaultBaiduPromoText,
    this.baiduPromoUrl = RemoteFeatureFlags.defaultBaiduPromoUrl,
  });

  /// 拉取失败 / 解析失败时使用的兜底值。
  ///
  /// 审核中功能保持关闭；推广位是运营内容，维持默认展示（fail-open）。
  static const RemoteFeatureFlags disabled = RemoteFeatureFlags();

  /// 百度网盘开关的键名。云端 JSON 与开发模式面板共用同一个键，
  /// 避免两处各写一份字符串导致对不上。
  static const String baiduNetdiskKey = 'baiduNetdisk';

  /// 百度网盘推广位的键名与内置文案 / 链接。
  ///
  /// 推广位是运营内容，不是审核中功能：默认展示（fail-open），云端下发
  /// `baiduPromo: false` 即可隐藏，也可直接改文案与链接而不发版。
  static const String baiduPromoKey = 'baiduPromo';
  static const String defaultBaiduPromoText = '百度网盘学生SVIP卡仅需158/年';
  static const String defaultBaiduPromoUrl =
      'https://pan.baidu.com/comps/view/MV8xMDg5XzEzNDlfNTUxMV9vbmxpbmU='
      '?executerefresh=1&active_svip=1y_auto&activetab=svip&from=shequn'
      '&activity_id=132686988468'
      '&ext=%7B%22bcode%22%3A%2283393974a85e117381303273a45e1d7d8133337fa257167783383374a25b1573803f3177a05f1c7685%22%7D';

  /// 百度网盘备份入口是否开放。
  ///
  /// 百度网盘 OAuth 应用尚在审核时保持 false，界面置灰提示；
  /// 审核通过后把云端 JSON 改为 true 即可放开，无需发版。
  final bool baiduNetdiskEnabled;

  /// 百度网盘推广位是否展示（默认 true，云端 false 可关）。
  final bool baiduPromoEnabled;

  /// 推广位文案与链接。云端同名字符串字段可覆盖，空串 / 非字符串忽略。
  final String baiduPromoText;
  final String baiduPromoUrl;

  /// 把开发模式的本地覆盖叠加到云端值上。
  ///
  /// 未出现在 [overrides] 里的功能保持云端值；[overrides] 为空时返回自身。
  RemoteFeatureFlags withOverrides(Map<String, bool> overrides) {
    final baidu = overrides[baiduNetdiskKey];
    final promo = overrides[baiduPromoKey];
    if (baidu == null && promo == null) return this;
    return RemoteFeatureFlags(
      baiduNetdiskEnabled: baidu ?? baiduNetdiskEnabled,
      baiduPromoEnabled: promo ?? baiduPromoEnabled,
      baiduPromoText: baiduPromoText,
      baiduPromoUrl: baiduPromoUrl,
    );
  }

  /// 解析远端 JSON。任何异常字段都按「未开启」处理，绝不抛异常。
  factory RemoteFeatureFlags.tryParse(Object? raw) {
    if (raw is! Map) return const RemoteFeatureFlags();
    final source = raw['features'] is Map ? raw['features'] as Map : raw;
    // 百度网盘入口是审核中功能：fail-closed，只有明确 true 才开。
    // 推广位是运营内容：fail-open，只有明确 false 才关。
    return RemoteFeatureFlags(
      baiduNetdiskEnabled:
          source['baiduNetdisk'] == true ||
          source['baiduNetdiskEnabled'] == true,
      baiduPromoEnabled: source[baiduPromoKey] != false,
      baiduPromoText: _stringOr(
        source['baiduPromoText'],
        defaultBaiduPromoText,
      ),
      baiduPromoUrl: _stringOr(source['baiduPromoUrl'], defaultBaiduPromoUrl),
    );
  }

  static String _stringOr(Object? value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value.trim() : fallback;
}
