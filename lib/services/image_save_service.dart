// 图片保存入口。
//
// Android 走原生 MediaStore 存入相册，iOS 写入系统照片，桌面端弹出保存位置
// 选择框，Web 端主动触发浏览器下载。
export 'image_save_result.dart';
export 'image_save_service_io.dart'
    if (dart.library.js_interop) 'image_save_service_web.dart';
