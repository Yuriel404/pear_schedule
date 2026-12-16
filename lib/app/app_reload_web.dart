import 'package:web/web.dart' as web;

/// 重新加载整个页面。
///
/// 延迟加载的分块加载失败后，Dart 会缓存这个失败的 Future，本次会话内再调用
/// `loadLibrary()` 只会立刻得到同一个错误。因此唯一可靠的恢复手段是整页重载。
///
/// 这里用 `location.reload()` 而不是 `location.assign(location.href)`：
/// 前者保持历史记录不变，用户点「后退」不会又回到刚才那个打不开的页面。
void reloadApp() {
  web.window.location.reload();
}
