/// 应用对外标识：请求头里的 User-Agent 由这里统一拼装。
///
/// ## 为什么需要产品标识
///
/// 请求教务系统时用的是「桌面 Chrome」UA，好处是不被当成客户端拦截；代价是
/// 服务端日志里看不出请求来自 App 还是浏览器。末尾追加一个产品标识
/// `LiKeCheng/<versionName>.<versionCode>`，既不影响浏览器识别，又能让日志
/// 区分来源与版本。
///
/// ## 为什么是编译期注入
///
/// Flutter 工具在编译时会把本次构建的 versionName / versionCode 注入成
/// dart-define —— `FLUTTER_BUILD_NAME` / `FLUTTER_BUILD_NUMBER`，取值来自
/// `--build-name` / `--build-number`，没传时取 `pubspec.yaml` 的 `version:`。
/// 因此这里读到的**永远等于本次构建的版本**，不需要运行时调用 `PackageInfo`：
/// dev 包用 `--build-name=1.1.8-dev.…` 时，UA 里也会是同一个名字。
///
/// ## 为什么全部改成点号
///
/// 版本段只保留 `[A-Za-z0-9.]`，分隔一律用点：
/// - `+`（pubspec 里分隔 versionCode）在 `application/x-www-form-urlencoded`
///   语境下表示空格，经过任何做 URL 解码的中转都会变成空格；
/// - `-`（`1.1.8-preview`）会被 UA 库当成预发布标识，解析结果不稳定。
///
/// 于是 `1.1.8-preview+10113` 会写成 `1.1.8.preview.10113`：仍在 RFC 9110 的
/// token 字符集内，任何 UA 正则与 WAF 白名单都不会被卡。
class AppUserAgent {
  const AppUserAgent._();

  /// 产品标识。UA 里写作 `LiKeCheng/1.1.8.10113`。
  static const String productName = 'LiKeCheng';

  /// 本次构建的版本名（versionName）。取不到时为空串。
  static const String buildName = String.fromEnvironment('FLUTTER_BUILD_NAME');

  /// 本次构建的版本号（versionCode）。取不到时为空串。
  static const String buildNumber = String.fromEnvironment(
    'FLUTTER_BUILD_NUMBER',
  );

  /// 桌面 Chrome 的基础 UA。
  ///
  /// 字符串采用 Chrome 的 UA 冻结格式（`Chrome/<大版本>.0.0.0`），使用真实
  /// 存在且与主流接近的版本号，避免教务系统按「过旧 / 异常 UA」拦截。需要
  /// 跟随时只改这一处即可。
  static const String _desktopBase =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

  /// 点号形式的版本段，例如 `1.1.8.preview.10113`；两段都缺失时为空串。
  static final String _versionSegment = _dotted(<String>[
    buildName,
    buildNumber,
  ]);

  /// 产品令牌：`LiKeCheng/1.1.8.10113`，拿不到版本时退化成 `LiKeCheng`。
  static final String _productToken = _versionSegment.isEmpty
      ? productName
      : '$productName/$_versionSegment';

  /// 访问学校系统（教务 / IDS / 办事大厅 / 网络诊断）统一使用的桌面 UA。
  static final String desktop = '$_desktopBase $_productToken';

  /// 自家 CDN / GitHub 等非学校请求（版本检查、公告、云端校历、图片缓存、
  /// 更新包下载）使用的 UA。
  ///
  /// 这些请求不需要通过学校的「浏览器校验」，所以不伪装成 Chrome：只报产品名
  /// 与本次构建的版本，服务端日志里能直接看出「哪个 App 版本在拉取」。
  static final String client = '$_productToken (Flutter)';

  /// 把若干段拼成点号形式：非 `[A-Za-z0-9.]` 的字符一律折成一个点，
  /// 并去掉首尾多余的点和空段（避免出现 `1..1`、`.10113` 这类形态）。
  static String _dotted(Iterable<String> parts) {
    final segments = <String>[];
    for (final part in parts) {
      final normalized = part
          .replaceAll(RegExp(r'[^A-Za-z0-9.]+'), '.')
          .replaceAll(RegExp(r'\.{2,}'), '.')
          .replaceAll(RegExp(r'^\.+|\.+$'), '');
      if (normalized.isNotEmpty) segments.add(normalized);
    }
    return segments.join('.');
  }
}
