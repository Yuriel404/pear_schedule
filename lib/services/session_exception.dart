/// 会话已失效：服务端把业务请求踢回了登录页，或本地会话已被清空/关闭。
///
/// 单独成一个类型（而不是普通 Exception），是为了让 `NjustJwcService` 能区分
/// 「会话问题」与普通业务错误，从而先静默重登再重放，而不是直接报错给用户。
///
/// 放在独立文件里是因为 `NjustSession` 也要抛它：`close()` 之后再被拿去发请求，
/// 底层抛的是 `StateError: Client is closed`，那是运行时错误而不是可恢复的会话
/// 问题，界面会直接把 `Bad state: Client is closed` 露给用户。会话层改成抛这个
/// 类型后，并发场景下被关闭的那条请求也能被静默重登接住。
class SessionExpiredException implements Exception {
  SessionExpiredException(this.message);

  final String message;

  @override
  String toString() => 'Exception: $message';
}
