// 远程图片的字节读取入口。
//
// 原生平台（Android/iOS/桌面）落盘缓存，Web 端交由浏览器按 CDN 的
// Cache-Control / ETag 处理缓存。
export 'cached_image_store_io.dart'
    if (dart.library.js_interop) 'cached_image_store_web.dart';
