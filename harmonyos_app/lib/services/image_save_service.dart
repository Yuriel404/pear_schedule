// 图片保存入口。
//
// Android 走原生 MediaStore 存入相册，其余原生平台写入应用文档目录，
// Web 端改为在新标签页打开图片由浏览器保存。
export 'image_save_result.dart';
export 'image_save_service_io.dart'
    if (dart.library.js_interop) 'image_save_service_web.dart';
