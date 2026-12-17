// 通用文件保存入口。
//
// Web 主动触发浏览器下载；Android / iOS 交给系统文档保存界面；桌面端先由
// 文件选择器确定位置，再把字节写入所选路径。保存不依赖系统分享面板。
export 'file_save_result.dart';
export 'file_save_service_io.dart'
    if (dart.library.js_interop) 'file_save_service_web.dart';
