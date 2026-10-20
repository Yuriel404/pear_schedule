import 'dart:convert';
import 'dart:io';

/// 把 pubspec.yaml 的版本名同步进 web/manifest.json。
///
/// 加载页会 fetch 这个文件、把 `version` 显示成「梨课程网页版 1.1.8」，PWA
/// 的安装信息（名称、图标、主题色）也是它。以前这一步靠手工改，注释写着
/// 「发版只改那一处」，但实际漏过一次：pubspec.yaml 已经是 1.1.8，
/// web/manifest.json 还停在 1.1.7，于是加载页显示的是旧号。
///
/// 现在以 pubspec.yaml 为唯一事实来源，由这里写入：
///
///     dart run tool/sync_web_version.dart             # 同步（值相同则不写盘）
///     dart run tool/sync_web_version.dart --dry-run   # 只打印差异，不写文件
///     dart run tool/sync_web_version.dart --check     # 不一致时退出码 1（CI 校验）
///
/// `tool/release.dart` 在写完 pubspec.yaml 之后也会调用 [syncWebVersionFromPubspec]，
/// 所以走正常发布流程时不必单独跑这个脚本。
const String _manifestRelativePath = 'web/manifest.json';

const String _usage = '''
Web 版本号同步

  dart run tool/sync_web_version.dart [选项]

选项：
  --dry-run   只打印将要发生的变更，不写文件
  --check     与 pubspec.yaml 不一致时以退出码 1 结束（供 CI 校验，不写文件）
  -h, --help  显示本帮助

把 pubspec.yaml 的版本名（`+` 前那段）写进 web/manifest.json 的 version 字段，
加载页与 PWA 安装信息都读它。
''';

void main(List<String> args) {
  if (args.contains('-h') || args.contains('--help')) {
    stdout.writeln(_usage);
    return;
  }

  final check = args.contains('--check');
  final dryRun = args.contains('--dry-run');
  final changed = syncWebVersionFromPubspec(
    root: _repoRoot(),
    // --check 只做比对，绝不写盘：CI 里要的是「不一致就报出来」，
    // 而不是悄悄改掉工作区。
    dryRun: dryRun || check,
  );

  if (check && changed) {
    stderr.writeln(
      '!! web/manifest.json 与 pubspec.yaml 不一致；'
      '运行 dart run tool/sync_web_version.dart 同步后再提交。',
    );
    exit(1);
  }
}

/// 把 pubspec.yaml 的版本名写进 web/manifest.json，返回是否发生了变更。
///
/// 值相同时**不写盘**：避免每次构建都改一遍文件时间戳，也避免在 git 里留下
/// 一堆无意义的 diff。写入后回读校验，与 `release.dart` 写 package_info.json
/// 的做法一致——脚本自己声称写成功不算数，读回来对得上才算。
bool syncWebVersionFromPubspec({
  required Directory root,
  bool dryRun = false,
}) {
  final separator = Platform.pathSeparator;
  final version = _versionNameFromPubspec(
    File('${root.path}${separator}pubspec.yaml'),
  );
  final manifestFile = File('${root.path}$separator$_manifestRelativePath');

  if (!manifestFile.existsSync()) {
    stderr.writeln('未找到 ${manifestFile.path}');
    exit(64);
  }

  // 原文保留一份：写入时要沿用它的行尾风格（见下）。
  final original = manifestFile.readAsStringSync(encoding: utf8);
  final decoded = jsonDecode(original);
  if (decoded is! Map) {
    stderr.writeln('${manifestFile.path} 顶层不是 JSON 对象，未做改动。');
    exit(64);
  }
  final manifest = Map<String, Object?>.from(decoded);

  final previous = '${manifest['version'] ?? ''}';
  if (previous == version) {
    stdout.writeln('Web 版本号已是 $version，无需改动。');
    return false;
  }

  manifest['version'] = version;

  if (dryRun) {
    stdout.writeln('Web 版本号 $previous → $version（未写入）');
    return true;
  }

  // 缩进与 web/manifest.json 的既有格式一致（4 空格），尽量减少 diff 噪音；
  // 覆盖写整份文件，所以字段顺序取自读入时的顺序，不会被打乱。
  //
  // 行尾同样沿用原文件的风格：Windows 上检出的是 CRLF、CI（Linux）上是 LF，
  // 写死任何一种都会让另一边出现「整个文件都改了」的假 diff。
  const encoder = JsonEncoder.withIndent('    ');
  final eol = original.contains('\r\n') ? '\r\n' : '\n';
  final encoded = encoder.convert(manifest).replaceAll('\n', eol);
  manifestFile.writeAsStringSync('$encoded$eol', encoding: utf8);

  final roundTrip = jsonDecode(manifestFile.readAsStringSync(encoding: utf8));
  final written = roundTrip is Map ? roundTrip['version'] : null;
  if (written != version) {
    stderr.writeln('!! 回读 web/manifest.json 的 version 与预期不一致，已中止');
    exit(70);
  }

  stdout.writeln('Web 版本号已同步：$previous → $version（$_manifestRelativePath）');
  return true;
}

/// pubspec.yaml 的版本名，即 `version: 1.1.8+10112` 里 `+` 之前那段。
String _versionNameFromPubspec(File pubspecFile) {
  final text = pubspecFile.readAsStringSync(encoding: utf8);
  final match = RegExp(
    r'^version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(text);
  if (match == null) {
    stderr.writeln('未在 pubspec.yaml 中找到 version 行。');
    exit(64);
  }
  final version = match.group(1)!;
  final plus = version.indexOf('+');
  return plus < 0 ? version : version.substring(0, plus);
}

Directory _repoRoot() {
  final script = File(Platform.script.toFilePath());
  return script.parent.parent;
}
