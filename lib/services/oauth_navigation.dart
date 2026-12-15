// 打开用户中心授权页的入口。
//
// Web 端必须在本标签页跳转：新标签页会得到一份空的 sessionStorage，回调回来
// 时读不到先前写入的 `code_verifier`，换票必然失败。
export 'oauth_navigation_io.dart'
    if (dart.library.js_interop) 'oauth_navigation_web.dart';
