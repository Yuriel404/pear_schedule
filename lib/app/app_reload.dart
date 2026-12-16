// 整页重载的跨平台入口。
//
// 延迟加载的分块一旦失败，Dart 会缓存这个失败的 Future，本次会话内无法重试，
// 只能整页重载。原生端（AOT）没有分块，不会走到这条分支，因此该实现为空。
export 'app_reload_io.dart' if (dart.library.js_interop) 'app_reload_web.dart';
