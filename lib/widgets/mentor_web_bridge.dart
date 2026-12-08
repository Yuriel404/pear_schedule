/// 取校内受动态防护页面的入口。
///
/// 安卓、iOS、macOS 用隐藏的网页视图通过挑战并取回 DOM（`_native`）；网页端与
/// 桌面端没有网页视图，`_stub` 里的实现把 [isSupported] 定为 false。
///
/// 拆成两个文件是为了不在 Web 构建里引入网页视图插件的依赖。
library;

export 'mentor_web_bridge_stub.dart'
    if (dart.library.io) 'mentor_web_bridge_native.dart';
