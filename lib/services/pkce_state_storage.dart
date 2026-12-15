// PKCE 待用状态的暂存入口。
//
// Web 端必须落在 `sessionStorage`：授权跳转和回调之间页面会完整卸载再加载，
// 内存变量会丢失；而 `localStorage` 会跨标签页与重启长期留存，`code_verifier`
// 不适合放在那种生命周期里。
export 'pkce_state_storage_io.dart'
    if (dart.library.js_interop) 'pkce_state_storage_web.dart';
