/// 诊断日志存储的平台入口。
///
/// - 桌面 / 移动端：真实文件（自动分割成多段，超期或超额自动删除）
/// - Web：localStorage 分片，策略与文件版完全一致
library;

export 'diagnostic_store_io.dart'
    if (dart.library.js_interop) 'diagnostic_store_web.dart';
export 'diagnostic_store_types.dart';
