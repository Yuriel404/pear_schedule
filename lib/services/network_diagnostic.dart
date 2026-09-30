/// 网络可达性诊断：数据模型 + 分平台探测实现。
///
/// IO（移动端 / 桌面端）可以真实地分层检测 DNS / TCP / TLS / HTTP；
/// Web 受浏览器限制只能发起 HTTP 请求，无法分层，详见 web 实现。
library;

export 'network_diagnostic_types.dart';
export 'network_diagnostic_io.dart'
    if (dart.library.js_interop) 'network_diagnostic_web.dart';
