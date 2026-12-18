import 'package:web/web.dart' as web;

// Web 端的 PKCE 暂存：sessionStorage。
//
// 授权跳转是顶层导航，回来时整个 Flutter 应用会重新初始化，内存变量必然丢失；
// sessionStorage 正好跨同标签页导航存活，关闭标签页即清除。

Future<void> writePkceState(String key, String value) async {
  web.window.sessionStorage.setItem(key, value);
}

Future<String?> readPkceState(String key) async =>
    web.window.sessionStorage.getItem(key);

Future<void> removePkceState(String key) async {
  web.window.sessionStorage.removeItem(key);
}
