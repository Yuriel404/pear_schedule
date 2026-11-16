/// 云端功能开关：控制「审核中 / 灰度中」功能是否对用户可见。
///
/// 设计原则是 **fail-closed（默认关闭）**：只有云端 JSON 里明确写了 `true`
/// 才放行。字段缺失、类型不对、整个文件拉不到，一律当作「未开启」。
/// 这样新功能在没有云端配置、CDN 故障、被劫持等情况下都不会意外暴露。
///
/// JSON 形如：
/// ```json
/// {
///   "baiduNetdisk": false
/// }
/// ```
/// 也可以包一层 `features`：
/// ```json
/// { "features": { "baiduNetdisk": true } }
/// ```
class RemoteFeatureFlags {
  const RemoteFeatureFlags({this.baiduNetdiskEnabled = false});

  /// 全关：拉取失败 / 解析失败时使用的兜底值。
  static const RemoteFeatureFlags disabled = RemoteFeatureFlags();

  /// 百度网盘开关的键名。云端 JSON 与开发模式面板共用同一个键，
  /// 避免两处各写一份字符串导致对不上。
  static const String baiduNetdiskKey = 'baiduNetdisk';

  /// 百度网盘备份入口是否开放。
  ///
  /// 百度网盘 OAuth 应用尚在审核时保持 false，界面置灰提示；
  /// 审核通过后把云端 JSON 改为 true 即可放开，无需发版。
  final bool baiduNetdiskEnabled;

  /// 把开发模式的本地覆盖叠加到云端值上。
  ///
  /// 未出现在 [overrides] 里的功能保持云端值；[overrides] 为空时返回自身。
  RemoteFeatureFlags withOverrides(Map<String, bool> overrides) {
    final baidu = overrides[baiduNetdiskKey];
    if (baidu == null) return this;
    return RemoteFeatureFlags(baiduNetdiskEnabled: baidu);
  }

  /// 解析远端 JSON。任何异常字段都按「未开启」处理，绝不抛异常。
  factory RemoteFeatureFlags.tryParse(Object? raw) {
    if (raw is! Map) return const RemoteFeatureFlags();
    final source = raw['features'] is Map
        ? raw['features'] as Map
        : raw;
    return RemoteFeatureFlags(
      baiduNetdiskEnabled:
          source['baiduNetdisk'] == true ||
          source['baiduNetdiskEnabled'] == true,
    );
  }
}
