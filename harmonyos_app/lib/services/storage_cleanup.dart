/// 存储清理的平台入口。
///
/// - 原生平台：图片缓存、诊断日志、安装包、教务缓存、临时文件都能清；
/// - Web：没有可写文件系统，只能清诊断日志与教务缓存。
library;

export 'storage_cleanup_io.dart'
    if (dart.library.js_interop) 'storage_cleanup_web.dart';
export 'storage_cleanup_types.dart';
