/// 非原生平台（Web）的空实现：浏览器自己管窗口，没有可设置的东西。
Future<void> setUpDesktopWindow() async {}

/// 迷你悬浮条只在桌面三平台存在；Web 上命令入口不会出现，这里保底空实现。
Future<void> enterDesktopMiniWindow() async {}

Future<void> restoreDesktopWindow() async {}

Future<void> startDesktopWindowDrag() async {}
