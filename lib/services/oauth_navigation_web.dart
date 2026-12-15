import 'package:web/web.dart' as web;

/// 以顶层导航方式打开授权页，返回本次导航是否已发起。
///
/// 跳转后当前页面会被卸载，因此这里不需要也不应该等待任何结果。
Future<bool> openAuthorizationPage(Uri uri) async {
  web.window.location.assign(uri.toString());
  return true;
}
