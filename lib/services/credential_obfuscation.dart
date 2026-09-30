import 'dart:convert';

/// 本地存储的账号密码的简单混淆。
///
/// ## 说明与边界
/// - 目的：避免账号密码以明文出现在 shared_preferences 的存储文件里
///   （Android 上是 XML、iOS 上是 plist），肉眼或随手导出即可读出。
/// - 这不是加密：混淆密钥固定且随应用分发，无法防御拿到存储文件 + 逆向
///   应用的攻击者；只是提高随意读取的门槛（用户明确要求「简单混淆即可」）。
/// - 格式：`njs1.<Base64(XOR(UTF8(原文), 固定密钥))>`；`njs1.` 为版本前缀，
///   便于将来升级算法时区分新旧数据。
/// - 兼容：不带前缀的历史明文按原样返回（读取时透传），下次登录成功保存
///   凭据时自动升级为混淆格式。
const _obfuscationPrefix = 'njs1.';

/// 固定混淆密钥（本地常量；见类注释：这是混淆，不是加密）。
const String _obfuscationKey = 'njust-schedule/local-credential-mix';
final List<int> _obfuscationKeyBytes = utf8.encode(_obfuscationKey);

/// 混淆 [plain]；空串原样返回（调用方自行决定是否落盘）。
String obfuscateCredential(String plain) {
  if (plain.isEmpty) return plain;
  final bytes = utf8.encode(plain);
  final mixed = List<int>.generate(bytes.length, (i) {
    return bytes[i] ^ _obfuscationKeyBytes[i % _obfuscationKeyBytes.length];
  });
  return '$_obfuscationPrefix${base64Encode(mixed)}';
}

/// 还原混淆内容。
///
/// - 不带前缀：历史明文，原样返回（平滑迁移）；
/// - 带前缀但解码失败：数据损坏，返回 null，由调用方按“没有保存过”处理。
String? deobfuscateCredential(String? stored) {
  if (stored == null || !stored.startsWith(_obfuscationPrefix)) {
    return stored;
  }
  try {
    final mixed = base64Decode(stored.substring(_obfuscationPrefix.length));
    if (mixed.isEmpty) return null;
    final plain = List<int>.generate(mixed.length, (i) {
      return mixed[i] ^ _obfuscationKeyBytes[i % _obfuscationKeyBytes.length];
    });
    return utf8.decode(plain);
  } catch (_) {
    return null;
  }
}

/// 存储值是否已是混淆格式。
bool isCredentialObfuscated(String? stored) =>
    stored != null && stored.startsWith(_obfuscationPrefix);
