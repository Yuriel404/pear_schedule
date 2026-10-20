import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/build_info.dart';

/// 构建时由 `--dart-define=BUILD_TIME=<ISO8601>` 注入的构建时间。
///
/// 发布构建由 `tool/release.dart` 注入；直接用 `flutter run` / `flutter build`
/// 没带这个参数时为空，面板会显示「开发构建（未注入）」。
const String injectedBuildTime = String.fromEnvironment('BUILD_TIME');

/// 读取当前安装版本的构建信息：只读、纯本地，不做任何网络请求或上传。
class BuildInfoService {
  Future<BuildInfo> load() async {
    final info = await PackageInfo.fromPlatform();
    return BuildInfo(
      version: '${info.version}-${info.buildNumber}',
      buildTime: parseBuildTime(injectedBuildTime),
      packageName: info.packageName,
      platform: _platformLabel(),
    );
  }

  String _platformLabel() {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
      TargetPlatform.ohos => 'HarmonyOS',
    };
  }
}
