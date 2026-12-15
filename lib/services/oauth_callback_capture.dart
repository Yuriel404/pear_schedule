export 'oauth_callback_params.dart';

// 授权回调参数的捕获入口。
//
// Web 端从地址栏读取并在读完后立即清理；原生端暂时没有回调承接，返回 null。
export 'oauth_callback_capture_io.dart'
    if (dart.library.js_interop) 'oauth_callback_capture_web.dart'
    show takeOAuthCallbackParams;
