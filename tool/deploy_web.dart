import 'dart:convert';
import 'dart:io';

import 'sync_web_version.dart';

/// 把当前 Web 构建产物发布到静态站点仓库 `NJUSTSchedule_WebPage`。
///
/// 为什么单独做脚本：Web 产物是一整棵 `build/web`，手工复制很容易漏文件、
/// 把上一版残留带上线，或者忘记同步 `manifest.json` / `version.json`。
/// 这里把「构建 → 校验版本 → 覆盖产物 → 提交 → 打标签 → 推送」收成一步。
///
/// 用法（在项目根目录执行）：
///
///     dart run tool/deploy_web.dart --tag
///     dart run tool/deploy_web.dart --no-build --tag --push
///     dart run tool/deploy_web.dart --display-version=1.1.8preview --tag
///
/// 约定：
/// - 部署仓库默认在 `.codebuddy/webpage-deploy`，可用 `--repo=<路径>` 覆盖；
/// - 版本名 / 构建号取自 `pubspec.yaml`，构建时显式传 `--build-name` /
///   `--build-number`，避免 Flutter 对预发布版本名的解析差异；
/// - `--display-version` 只影响产物内的 `version.json` 与 `manifest.json`
///   （例如源版本是合法的 `1.1.8-preview`，展示名写成 `1.1.8preview`）；
/// - 部署仓库里的 `.git`、`.nojekyll`、`README.md`、`CNAME`、`.gitignore`
///   会被保留，其余文件每次整体覆盖；
/// - 默认只提交，不推送；加 `--push` 才推送到 `origin main`。
Future<void> main(List<String> args) async {
  final options = _Options.parse(args);
  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }

  final root = _repoRoot();
  final pubspec = File(_join(root.path, 'pubspec.yaml'));
  final versionName = _readVersionName(pubspec);
  final buildNumber = _readBuildNumber(pubspec);
  final displayVersion = options.displayVersion ?? versionName;

  stdout.writeln('源版本         : $versionName+$buildNumber');
  if (displayVersion != versionName) {
    stdout.writeln('产物展示版本   : $displayVersion');
  }

  // 源仓库的 manifest 始终跟随 pubspec；展示名只写进构建产物，避免
  // CI 的 sync_web_version --check 与源文件不一致。
  if (!options.noBuild) {
    syncWebVersionFromPubspec(root: root);
    stdout.writeln('\n=== flutter build web ===');
    await _run('flutter', <String>[
      'build',
      'web',
      '--build-name=$displayVersion',
      '--build-number=$buildNumber',
    ], cwd: root.path);
  }

  final buildDir = Directory(_join(root.path, 'build', 'web'));
  if (!buildDir.existsSync()) {
    _fail('未找到 Web 构建产物：${buildDir.path}（先执行构建，或去掉 --no-build）');
  }

  final repoDir = Directory(
    options.repoPath ?? _join(root.path, '.codebuddy', 'webpage-deploy'),
  );
  if (!Directory(_join(repoDir.path, '.git')).existsSync()) {
    _fail(
      '部署仓库不存在或不是 git 仓库：${repoDir.path}\n'
      '先克隆 NJUSTSchedule_WebPage，或用 --repo=<路径> 指定。',
    );
  }

  await _prepareDeployRepo(repoDir);

  stdout.writeln('\n=== 覆盖静态产物 ===');
  _replaceRepoContents(repoDir, buildDir);
  _patchDeployedVersion(
    repoDir: repoDir,
    expectedVersion: displayVersion,
    expectedBuildNumber: buildNumber,
  );

  final status = await _output('git', <String>[
    'status',
    '--porcelain',
  ], cwd: repoDir.path);
  if (status.trim().isEmpty) {
    stdout.writeln('产物与部署仓库当前内容一致，无需提交。');
    return;
  }

  final message =
      options.message ?? 'deploy(web): $displayVersion 产物更新（构建号 $buildNumber）';
  await _run('git', <String>['add', '-A'], cwd: repoDir.path);
  await _run('git', <String>['commit', '-m', message], cwd: repoDir.path);
  stdout.writeln('已提交：$message');

  if (options.tag) {
    final tag = options.displayVersion ?? versionName;
    await _run('git', <String>['tag', tag], cwd: repoDir.path);
    stdout.writeln('已打标签：$tag');
  }

  if (options.push) {
    final remote = options.pushUrl ?? 'origin';
    await _run('git', <String>['push', remote, 'main'], cwd: repoDir.path);
    if (options.tag) {
      await _run('git', <String>[
        'push',
        remote,
        options.displayVersion ?? versionName,
      ], cwd: repoDir.path);
    }
    stdout.writeln('已推送：$remote');
  } else {
    stdout.writeln('\n未推送。确认无误后执行：');
    stdout.writeln('  git -C "${repoDir.path}" push origin main');
    if (options.tag) {
      stdout.writeln(
        '  git -C "${repoDir.path}" push origin ${options.displayVersion ?? versionName}',
      );
    }
  }
}

const _usage = '''
Web 产物发布到 NJUSTSchedule_WebPage

  dart run tool/deploy_web.dart [选项]

选项：
  --repo=<路径>              部署仓库路径（默认 .codebuddy/webpage-deploy）
  --display-version=<版本>   产物展示的版本名（默认取 pubspec.yaml）
  --message=<提交说明>       自定义 commit message
  --no-build                 不重新构建，直接使用现有 build/web
  --tag                      用展示版本名打标签
  --push                     推送到 origin main（及标签）
  --push-url=<地址>          推送使用的远端地址（默认 origin）
  -h, --help                 显示本帮助
''';

class _Options {
  const _Options({
    required this.repoPath,
    required this.displayVersion,
    required this.message,
    required this.noBuild,
    required this.tag,
    required this.push,
    required this.pushUrl,
    required this.showHelp,
  });

  final String? repoPath;
  final String? displayVersion;
  final String? message;
  final bool noBuild;
  final bool tag;
  final bool push;
  final String? pushUrl;
  final bool showHelp;

  static _Options parse(List<String> args) {
    String? repoPath;
    String? displayVersion;
    String? message;
    String? pushUrl;
    var noBuild = false;
    var tag = false;
    var push = false;
    var showHelp = false;

    for (final arg in args) {
      if (arg == '-h' || arg == '--help') {
        showHelp = true;
      } else if (arg == '--no-build') {
        noBuild = true;
      } else if (arg == '--tag') {
        tag = true;
      } else if (arg == '--push') {
        push = true;
      } else if (arg.startsWith('--repo=')) {
        repoPath = arg.substring('--repo='.length).trim();
      } else if (arg.startsWith('--display-version=')) {
        displayVersion = arg.substring('--display-version='.length).trim();
      } else if (arg.startsWith('--message=')) {
        message = arg.substring('--message='.length).trim();
      } else if (arg.startsWith('--push-url=')) {
        pushUrl = arg.substring('--push-url='.length).trim();
      } else {
        _fail('未知参数：$arg（用 --help 查看用法）');
      }
    }

    return _Options(
      repoPath: repoPath,
      displayVersion: displayVersion,
      message: message,
      noBuild: noBuild,
      tag: tag,
      push: push,
      pushUrl: pushUrl,
      showHelp: showHelp,
    );
  }
}

Future<void> _prepareDeployRepo(Directory repoDir) async {
  final dirty = await _output('git', <String>[
    'status',
    '--porcelain',
  ], cwd: repoDir.path);
  if (dirty.trim().isNotEmpty) {
    _fail(
      '部署仓库有未提交的改动，先处理干净再发布：\n${repoDir.path}\n'
      '${dirty.trim()}',
    );
  }
  final branch = (await _output('git', <String>[
    'rev-parse',
    '--abbrev-ref',
    'HEAD',
  ], cwd: repoDir.path)).trim();
  if (branch != 'main') {
    _fail('部署仓库当前在 $branch，发布前请切到 main。');
  }
  await _run('git', <String>['fetch', 'origin'], cwd: repoDir.path);
  await _run('git', <String>[
    'merge',
    '--ff-only',
    'origin/main',
  ], cwd: repoDir.path);
}

/// 整体覆盖产物，只保留仓库自身需要的文件。
void _replaceRepoContents(Directory repoDir, Directory buildDir) {
  const keep = <String>{
    '.git',
    '.nojekyll',
    'README.md',
    'CNAME',
    '.gitignore',
    'LICENSE',
  };
  for (final entity in repoDir.listSync()) {
    final name = entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    if (keep.contains(name)) continue;
    entity.deleteSync(recursive: true);
  }
  _copyDirectory(buildDir, repoDir);
}

void _copyDirectory(Directory source, Directory target) {
  target.createSync(recursive: true);
  for (final entity in source.listSync()) {
    final name = entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    final destination = _join(target.path, name);
    if (entity is Directory) {
      _copyDirectory(entity, Directory(destination));
    } else if (entity is File) {
      entity.copySync(destination);
    }
  }
}

/// 把产物里的版本名改成展示名，并回读校验，避免构建参数没生效却没人发现。
void _patchDeployedVersion({
  required Directory repoDir,
  required String expectedVersion,
  required String expectedBuildNumber,
}) {
  final manifestFile = File(_join(repoDir.path, 'manifest.json'));
  if (!manifestFile.existsSync()) {
    _fail('产物缺少 manifest.json：${manifestFile.path}');
  }
  var text = manifestFile.readAsStringSync(encoding: utf8);
  final replaced = text.replaceFirstMapped(
    RegExp(r'"version"\s*:\s*"[^"]*"'),
    (Match _) => '"version": "$expectedVersion"',
  );
  if (replaced == text && !text.contains('"version"')) {
    _fail('manifest.json 里没有 version 字段，无法写入展示版本。');
  }
  manifestFile.writeAsStringSync(replaced, encoding: utf8);
  text = manifestFile.readAsStringSync(encoding: utf8);
  final decoded = jsonDecode(text);
  if (decoded is! Map || decoded['version'] != expectedVersion) {
    _fail('manifest.json 回读版本与预期不一致（期望 $expectedVersion）。');
  }

  final versionFile = File(_join(repoDir.path, 'version.json'));
  if (!versionFile.existsSync()) {
    _fail('产物缺少 version.json：${versionFile.path}');
  }
  final versionJson = jsonDecode(versionFile.readAsStringSync(encoding: utf8));
  if (versionJson is! Map ||
      versionJson['version'] != expectedVersion ||
      versionJson['build_number']?.toString() != expectedBuildNumber) {
    _fail(
      'version.json 与预期不一致：'
      '${versionJson is Map ? '${versionJson['version']}+${versionJson['build_number']}' : versionJson}'
      ' ≠ $expectedVersion+$expectedBuildNumber',
    );
  }
  stdout.writeln('版本校验通过：$expectedVersion+$expectedBuildNumber');
}

Future<void> _run(String executable, List<String> args, {String? cwd}) async {
  final result = await Process.run(
    executable,
    args,
    workingDirectory: cwd,
    runInShell: true,
  );
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  if (result.exitCode != 0) {
    _fail('命令失败：$executable ${args.join(' ')}（退出码 ${result.exitCode}）');
  }
}

Future<String> _output(
  String executable,
  List<String> args, {
  required String cwd,
}) async {
  final result = await Process.run(
    executable,
    args,
    workingDirectory: cwd,
    runInShell: true,
  );
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    _fail('命令失败：$executable ${args.join(' ')}（退出码 ${result.exitCode}）');
  }
  return '${result.stdout}';
}

Directory _repoRoot() {
  for (final candidate in <Directory>[
    Directory.current,
    File(Platform.script.toFilePath()).parent.parent,
  ]) {
    if (File(_join(candidate.path, 'pubspec.yaml')).existsSync()) {
      return candidate;
    }
  }
  _fail('未找到项目根目录（需要包含 pubspec.yaml）。');
}

String _readVersionName(File pubspec) {
  final raw = _readRawVersion(pubspec);
  final plus = raw.indexOf('+');
  final name = plus < 0 ? raw : raw.substring(0, plus);
  if (name.isEmpty) _fail('pubspec.yaml 的版本名为空。');
  return name;
}

String _readBuildNumber(File pubspec) {
  final raw = _readRawVersion(pubspec);
  final plus = raw.indexOf('+');
  final number = plus < 0 ? '' : raw.substring(plus + 1).trim();
  if (number.isEmpty || int.tryParse(number) == null) {
    _fail('pubspec.yaml 缺少合法的构建号（version: 1.1.8+10112）。');
  }
  return number;
}

String _readRawVersion(File pubspec) {
  final text = pubspec.readAsStringSync(encoding: utf8);
  final match = RegExp(
    r'^version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(text);
  if (match == null) _fail('未在 pubspec.yaml 中找到 version 行。');
  return match.group(1)!;
}

String _join(String left, String right, [String? third]) {
  final separator = Platform.pathSeparator;
  final normalizedLeft = left.endsWith(separator) || left.endsWith('/')
      ? left.substring(0, left.length - 1)
      : left;
  final joined = '$normalizedLeft$separator$right';
  return third == null ? joined : _join(joined, third);
}

Never _fail(String message) {
  stderr.writeln('!! $message');
  exit(1);
}
