import 'dart:convert';
import 'dart:io';

/// 把仓库根目录的 RELEASE_NOTES.md 生成成 Dart 常量，供 App 内「软件日志」直接展示。
///
/// 为什么这么做：App 要显示的是「发布说明全文」，而 Flutter 打包时不便直接读仓库
/// 根目录的 markdown，因此构建前把它内联成一个常量。改完 RELEASE_NOTES.md 后运行：
///
///   dart run tool/gen_release_notes.dart
///
/// `tool/release.dart` 每次构建前也会自动调用它，保证 App 里的日志总是最新。
const String releaseNotesSourcePath = 'RELEASE_NOTES.md';
const String releaseNotesOutputPath = 'lib/data/release_notes.dart';

void main() {
  final count = generateReleaseNotes(repoRoot());
  stdout.writeln('已生成 $releaseNotesOutputPath（$count 字符）');
}

/// 生成 [releaseNotesOutputPath]；返回源文本的字符数。
int generateReleaseNotes(Directory root) {
  final source = File(joinPath(root.path, releaseNotesSourcePath));
  if (!source.existsSync()) {
    stderr.writeln('找不到 $releaseNotesSourcePath（应在仓库根目录）');
    exit(66);
  }
  final text = source.readAsStringSync(encoding: utf8);
  // raw 三引号字符串里不能出现三连单引号；出现了就明确报错，而不是生成坏文件。
  if (text.contains("'''")) {
    stderr.writeln(
      'RELEASE_NOTES.md 含三连单引号，无法用 raw 三引号字符串内联，请改用其它转义方式。',
    );
    exit(65);
  }
  final buffer = StringBuffer()
    ..writeln('// 由 tool/gen_release_notes.dart 生成，请勿手改。')
    ..writeln('// 来源：仓库根目录的 RELEASE_NOTES.md。改完发布说明后运行：')
    ..writeln('//   dart run tool/gen_release_notes.dart')
    ..writeln('// （tool/release.dart 每次构建前也会自动生成）')
    ..writeln()
    ..writeln("const String releaseNotesMarkdown = r'''")
    ..write(text);
  // 收尾引号单独起一行，避免正文以单引号结尾时与 `'''` 连成四连引号。
  if (!text.endsWith('\n')) buffer.write('\n');
  buffer.write("''';\n");
  final output = File(joinPath(root.path, releaseNotesOutputPath));
  output.parent.createSync(recursive: true);
  output.writeAsStringSync(buffer.toString(), encoding: utf8);
  return text.length;
}

/// 仓库根目录：tool/ 的上一级。
Directory repoRoot() => File(Platform.script.toFilePath()).parent.parent;

String joinPath(String base, String part) =>
    '$base${Platform.pathSeparator}$part';
