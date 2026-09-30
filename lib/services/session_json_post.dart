/// JSON 请求体的平台化发送入口。
///
/// 桌面 / 移动端走原生字节通道；Web 端不支持（见 session_json_post_web.dart），
/// 保证 Web 构建不会因为缺少原生能力而编译失败。
library;

export 'session_json_post_io.dart'
    if (dart.library.js_interop) 'session_json_post_web.dart';
