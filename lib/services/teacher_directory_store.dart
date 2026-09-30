/// 教师名单缓存的平台入口。
///
/// - 桌面 / 移动端：应用支持目录下的 JSON 文件；
/// - Web：localStorage 中的一个键。
library;

export 'teacher_directory_store_io.dart'
    if (dart.library.js_interop) 'teacher_directory_store_web.dart';
export 'teacher_directory_store_types.dart';
