import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 考试信息服务密钥的编解码。
///
/// 明文密钥不写进仓库：`tool/exam_info_key.local` 经 `tool/gen_exam_info_key.dart`
/// 编码成十六进制串写入 `lib/services/exam_info_key.g.dart`，运行时由
/// [decodeExamInfoKey] 还原成明文参与 HMAC 签名。
///
/// 这层变换只是让产物里不出现明文密钥，**不是加密**：算法随开源代码公开，
/// 有动机的逆向者仍可还原。真正的兜底是服务端的密钥吊销与限流。
///
/// 编码与解码共用同一密钥流（SHA-256 计数器块），互为逆运算。
const String _salt = 'njust-exam-info-seat';

/// 生成第 [block] 块的密钥流。
List<int> _keyStream(int block) {
  return sha256.convert(utf8.encode('$_salt:$block')).bytes;
}

String _xorToHex(List<int> source) {
  final out = <int>[];
  var block = 0;
  while (out.length < source.length) {
    for (final byte in _keyStream(block)) {
      if (out.length >= source.length) break;
      out.add(source[out.length] ^ byte);
    }
    block++;
  }
  return out.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
}

List<int>? _hexToBytes(String text) {
  if (text.isEmpty || text.length.isOdd) {
    return null;
  }
  final bytes = <int>[];
  for (var index = 0; index < text.length; index += 2) {
    final value = int.tryParse(text.substring(index, index + 2), radix: 16);
    if (value == null) {
      return null;
    }
    bytes.add(value);
  }
  return bytes;
}

/// 明文密钥 → 十六进制密文。发布脚本调用，结果作为 `--dart-define` 的值。
String encodeExamInfoKey(String plain) {
  if (plain.isEmpty) {
    return '';
  }
  return _xorToHex(utf8.encode(plain));
}

/// 十六进制密文 → 明文密钥。运行时调用；入参为空或非法时返回空串。
String decodeExamInfoKey(String encoded) {
  final bytes = _hexToBytes(encoded.trim());
  if (bytes == null) {
    return '';
  }
  final out = <int>[];
  var block = 0;
  while (out.length < bytes.length) {
    for (final byte in _keyStream(block)) {
      if (out.length >= bytes.length) break;
      out.add(bytes[out.length] ^ byte);
    }
    block++;
  }
  return utf8.decode(out, allowMalformed: true);
}
