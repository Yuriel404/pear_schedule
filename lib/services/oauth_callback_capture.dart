export 'oauth_callback_params.dart';

// 授权回调参数的捕获入口。
//
// Web 端从地址栏读取并在读完后立即清理；原生端没有地址栏，由系统浏览器经
// likecheng://oauth/account 回投，交给 AccountOAuthLinkService 异步接收。
export 'oauth_callback_capture_io.dart'
    if (dart.library.js_interop) 'oauth_callback_capture_web.dart'
    show takeOAuthCallbackParams;
