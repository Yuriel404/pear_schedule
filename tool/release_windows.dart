import 'dart:io';

import 'package:crypto/crypto.dart';

/// Windows 桌面版的发布构建：release 构建、MSIX 打包、产物落 release/。
///
/// 与 `tool/release.dart`（Android）分开：那个脚本的核心是 versionCode 分配与
/// APK 校验，两者只在「从 pubspec 读版本号」这一步重合，塞进一个脚本反而要
/// 在每种产物之间分支。
///
/// MSIX 的版本号是四段（`1.2.2.0`），由 pubspec 的 `version: 1.2.2+5` 拼成
/// `1.2.2.5`。**不再让 pubspec 里的 `msix_version` 当一个第二真值源**：那条
/// 会在每次发版时被改写，diff 里全是版本噪声，且一旦忘记改就打出一个版本号
/// 与安装包对不上的包。这里改成构建时用 `--version=` 传进去。
///
/// 用法见 [_usage]。
const String _usage = '''
Windows 发布构建

  dart run tool/release_windows.dart [选项]

选项：
  --no-build      跳过 flutter build windows --release，只重新打包 MSIX
  --no-msix       只做 release 构建，不打 MSIX（产物是免安装的文件夹）
  --no-clean      保留 build/ 里的上次产物（默认不删，交给增量构建）
  --verify        只校验版本号拼得对不对，不构建
  -h, --help      显示本帮助

产物：
  build/windows/x64/runner/Release/          免安装目录（绿色版）
  release/njust_schedule-<版本>.msix         安装包
  release/njust_schedule-<版本>.msix.sha256  校验值
''';

Future<void> main(List<String> args) async {
  if (args.contains('-h') || args.contains('--help')) {
    stdout.writeln(_usage);
    return;
  }

  final root = Directory.current;
  final pubspec = File('${root.path}/pubspec.yaml');
  if (!pubspec.existsSync()) {
    stderr.writeln('!! 当前目录没有 pubspec.yaml，请在仓库根目录执行');
    exitCode = 2;
    return;
  }

  final version = _readVersion(pubspec);
  final msixVersion = _msixVersionOf(version);
  stdout.writeln('版本 $version → MSIX $msixVersion');

  if (args.contains('--verify')) {
    if (!_isFourPart(msixVersion)) {
      stderr.writeln('!! 版本号拼不出四段，pubspec 的 version 写错了吧');
      exitCode = 3;
    }
    return;
  }

  if (!args.contains('--no-build')) {
    stdout.writeln('构建 Windows release…');
    final ok = await _run([
      'flutter',
      'build',
      'windows',
      '--release',
    ], root);
    if (!ok) {
      exitCode = 1;
      return;
    }
  }

  if (args.contains('--no-msix')) {
    stdout.writeln('跳过 MSIX，产物在 build/windows/x64/runner/Release/');
    return;
  }

  stdout.writeln('打包 MSIX…');
  final msixOk = await _run([
    'dart',
    'run',
    'msix:create',
    // 版本号由本脚本传入，见文件头。
    '--version=$msixVersion',
    // 上面已经 build 过，别让它再跑一遍（默认会跑）。
    '--build-windows=false',
    // 不在构建机上安装自签名证书：构建机装了也没有意义，用户机器上照样要
    // 自己信任一次；安装说明写在 docs/大屏适配与桌面版构建方案.md。
    '--install-certificate=false',
  ], root);
  if (!msixOk) {
    exitCode = 1;
    return;
  }

  final built = File(
    '${root.path}/build/windows/x64/runner/Release/njust_schedule.msix',
  );
  if (!built.existsSync()) {
    stderr.writeln('!! 没找到 ${built.path}，msix 的输出路径变了？');
    exitCode = 1;
    return;
  }

  final releaseDir = Directory('${root.path}/release')
    ..createSync(recursive: true);
  final targeted = File('${releaseDir.path}/njust_schedule-$version.msix');
  built.copySync(targeted.path);

  final digest = await sha256.bind(targeted.openRead()).first;
  File('${targeted.path}.sha256').writeAsStringSync(
    '$digest  ${_baseName(targeted.path)}\n',
  );
  stdout.writeln('已写入 ${targeted.path}');
  stdout.writeln(
    '大小 ${(targeted.lengthSync() / 1024 / 1024).toStringAsFixed(1)} MB'
    '  sha256=$digest',
  );
}

/// 从 `version: 1.2.2+5` 里取 `1.2.2+5`。取不到 `+编号` 时按 0 补。
String _readVersion(File pubspec) {
  final line = pubspec
      .readAsLinesSync()
      .firstWhere((l) => l.trimLeft().startsWith('version:'), orElse: () => '');
  if (line.isEmpty) {
    throw StateError('pubspec.yaml 里没有 version 行');
  }
  return line.split(':').skip(1).join(':').trim().replaceAll('"', '');
}

/// `1.2.2+5` → `1.2.2.5`。MSIX 要四段，缺的补 0。
String _msixVersionOf(String version) {
  final plus = version.indexOf('+');
  final name = plus < 0 ? version : version.substring(0, plus);
  final build = plus < 0 ? '0' : version.substring(plus + 1);
  final parts = [...name.split('.'), build];
  while (parts.length < 4) {
    parts.add('0');
  }
  return parts.take(4).join('.');
}

bool _isFourPart(String value) {
  final parts = value.split('.');
  if (parts.length != 4) return false;
  return parts.every((p) => int.tryParse(p) != null);
}

String _baseName(String path) => path.split(Platform.pathSeparator).last;

Future<bool> _run(List<String> command, Directory cwd) async {
  stdout.writeln('> ${command.join(' ')}');
  final result = await Process.start(
    command.first,
    command.skip(1).toList(),
    workingDirectory: cwd.path,
    runInShell: Platform.isWindows,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await result.exitCode;
  if (code != 0) {
    stderr.writeln('!! 命令失败（退出码 $code）：${command.join(' ')}');
    return false;
  }
  return true;
}
