import 'dart:math';

/// 分享服务的匿名限流标识。
///
/// 每次进程启动随机生成一次，只用于把限流计数分摊到不同客户端，
/// 避免同一校园网出口下的学生共享一份配额。它不写入本地存储、
/// 不作为身份凭证，应用重启后自动更换。
final String shareClientId = _newShareClientId();

String _newShareClientId() {
  final random = Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}
