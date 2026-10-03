/// 把「网络偏好」应用到解析器的平台化入口。
///
/// 设置层（Repository / ViewModel）只认这个入口，不直接碰 `dart:io`：
/// Web 端走代理、DNS 由服务器完成，这里退化成空操作。
library;

export 'network_dns_settings_stub.dart'
    if (dart.library.io) 'network_dns_settings_io.dart';
