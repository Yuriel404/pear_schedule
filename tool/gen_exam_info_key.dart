import 'dart:io';

import 'package:njust_schedule/services/exam_info_key_codec.dart';

/// 把 `tool/exam_info_key.local` 的明文密钥混淆后写进 `lib/services/exam_info_key.g.dart`。
///
/// App 代码里直接引用生成的常量，不再依赖构建期 `--dart-define=EXAM_INFO_KEY`
/// 注入（那样本地/CI 没配文件或没设 Secret 时座位查询会静默失效）。
///
/// 用法：`dart run tool/gen_exam_info_key.dart`
/// 文件不存在或为空时生成空串（App 自动关闭座位查询，不报错）。
void main(List<String> args) {
  final root = _repoRoot();
  final local = File('${root.path}${Platform.pathSeparator}tool${Platform.pathSeparator}exam_info_key.local');
  var encoded = '';
  if (local.existsSync()) {
    final plain = local.readAsStringSync().trim();
    if (plain.isNotEmpty) encoded = encodeExamInfoKey(plain);
  }
  final target = File(
    '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}services${Platform.pathSeparator}exam_info_key.g.dart',
  );
  final content = '''
// GENERATED FILE - DO NOT EDIT BY HAND.
// 由 `dart run tool/gen_exam_info_key.dart` 从 `tool/exam_info_key.local` 生成。
// 存放混淆后的座位查询密钥；可执行文件与源码包中都不应出现明文。

const String kEncodedExamInfoKey = '$encoded';
''';
  target.writeAsStringSync(content);
  stdout.writeln('已生成 ${target.path}（密钥长度 ${encoded.length} 字符）');
}

Directory _repoRoot() {
  var dir = File.fromUri(Platform.script).parent;
  // tool/gen_exam_info_key.dart → 仓库根
  dir = dir.parent;
  return dir;
}
