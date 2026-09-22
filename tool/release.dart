import 'dart:convert';
import 'dart:io';

/// 发布构建脚本：管理 Android versionCode 的递增，并触发 release 构建。
///
/// versionCode 取自 pubspec.yaml 的 `version: <名称>+<编号>`，由 Flutter 写入
/// APK / AAB。本脚本负责：
///
/// - 为新版本分配 versionCode（起始值 + 步长，默认步长 1）
/// - 同一版本重复构建时复用已有编号，避免重复构建导致编号意外增加
/// - 只在明确用于正式发布时递增（默认构建 release 时分配；`--no-bump` 可关闭）
/// - 把每次发布写入版本历史，便于追溯
/// - 构建后校验产物中的 versionCode 是否与分配值一致
///
/// 用法见 [_usage]。
const String _stateFileName = 'release_version.json';
const int _defaultStep = 1;
const int _defaultStart = 10105;

const String _usage = '''
发布构建脚本

  dart run tool/release.dart [选项]

选项：
  --bump              强制递增（同一版本需要重新打包时使用）
  --no-bump           不递增，仅使用已有编号（新版本尚无编号时报错）
  --no-build          只更新版本号，不执行构建
  --format=<格式>     apk（默认）| appbundle | both
  --start=<N>         设置 versionCode 起始值（用于初始化）
  --step=<N>          设置递增步长，默认 1
  --dry-run           只打印将要发生的变更，不写任何文件
  --verify            校验 pubspec.yaml 与版本状态是否一致
  -h, --help          显示本帮助

环境变量：
  RELEASE_BUMP=1      等价于 --bump
  RELEASE_BUMP=0      等价于 --no-bump

状态与历史保存在 tool/release_version.json，随版本一起提交以便追溯。
''';

Future<void> main(List<String> args) async {
  final options = _Options.fromArgs(args);
  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }

  final root = _repoRoot();
  final pubspecFile = File(_join(root.path, 'pubspec.yaml'));
  final stateFile = File(_join(root.path, 'tool', _stateFileName));

  final versionName = _versionNameFromPubspec(pubspecFile);
  final state = _loadState(stateFile);

  if (options.start case final int start) {
    state['start'] = start;
    stdout.writeln('起始值已设为 $start');
  }
  if (options.step case final int step) {
    state['step'] = step;
    stdout.writeln('步长已设为 $step');
  }

  final codes = _codesFromState(state);
  final step = (state['step'] as int?) ?? _defaultStep;
  final start = (state['start'] as int?) ?? _defaultStart;

  if (options.verify) {
    _runVerify(pubspecFile, stateFile, versionName, codes);
    return;
  }

  final existing = codes[versionName];
  final int target;
  final String action;
  if (existing != null && options.bump != true) {
    target = existing;
    action = '复用已有编号';
  } else if (existing != null) {
    target = _nextCode(codes.values, start, step);
    action = '强制递增';
  } else if (codes.isEmpty) {
    target = start;
    action = '首版分配起始值';
  } else if (options.bump == false) {
    stderr.writeln(
      '版本 $versionName 尚未分配 versionCode，而 --no-bump 禁止分配新编号。\n'
      '请去掉 --no-bump，或先用 --start=<N> 设定起始值。',
    );
    exit(64);
  } else {
    target = _nextCode(codes.values, start, step);
    action = '新版本分配';
  }

  stdout.writeln('版本           : $versionName');
  stdout.writeln('versionCode    : $target  （$action，步长 $step）');
  stdout.writeln('pubspec.yaml   : version: $versionName+$target');

  if (options.dryRun) {
    stdout.writeln('\n[dry-run] 未写入任何文件。');
    return;
  }

  _writeVersionToPubspec(pubspecFile, '$versionName+$target');
  codes[versionName] = target;
  state['codes'] = codes;
  final history = _historyFromState(state);
  final entry = <String, Object?>{
    'versionName': versionName,
    'versionCode': target,
    'action': action,
    'at': DateTime.now().toIso8601String(),
    'commit': await _gitCommit(root),
  };
  history.add(entry);
  state['history'] = history;
  _writeState(stateFile, state);
  stdout.writeln('已更新         : pubspec.yaml 与 tool/$_stateFileName');

  if (options.noBuild) {
    stdout.writeln('\n已跳过构建（--no-build）。');
    return;
  }

  for (final format in options.formats) {
    final artifact = await _buildRelease(root, format);
    if (artifact == null) continue;
    entry['format'] = format;
    entry['artifact'] = artifact.path;
    entry['bytes'] = artifact.bytes;
    if (format == 'apk') {
      entry['verified'] = _verifyApkVersionCode(artifact.path, target);
    }
    _writeState(stateFile, state);
  }

  stdout.writeln('\n完成。历史记录已写入 tool/$_stateFileName');
}

/// 构建 release 产物，返回产物信息（失败返回 null）。
Future<_Artifact?> _buildRelease(Directory root, String format) async {
  stdout.writeln('\n=== flutter build $format --release ===');
  final result = await Process.run(
    'flutter',
    <String>['build', format, '--release'],
    workingDirectory: root.path,
    runInShell: true,
  );
  stdout.write(result.stdout);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    stderr.writeln('构建 $format 失败（退出码 ${result.exitCode}）。');
    return null;
  }

  final relative = format == 'apk'
      ? <String>['build', 'app', 'outputs', 'flutter-apk', 'app-release.apk']
      : <String>['build', 'app', 'outputs', 'bundle', 'release', 'app-release.aab'];
  var path = root.path;
  for (final part in relative) {
    path = _join(path, part);
  }
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('未找到产物：$path');
    return null;
  }
  stdout.writeln('产物: ${file.path}  (${_mb(file.lengthSync())} MB)');
  return _Artifact(path: file.path, bytes: file.lengthSync());
}

/// 用 aapt2 读取 APK 实际的 versionCode，与期望值比对。
String _verifyApkVersionCode(String apkPath, int expected) {
  final aapt2 = _findAapt2();
  if (aapt2 == null) {
    return 'aapt2 未找到，已跳过校验';
  }
  final result = Process.runSync(
    aapt2,
    <String>['dump', 'badging', apkPath],
    runInShell: true,
  );
  final output = '${result.stdout}';
  final match = RegExp(r"versionCode='(\d+)'").firstMatch(output);
  final actual = match == null ? null : int.tryParse(match.group(1)!);
  if (actual == null) {
    return '无法解析产物中的 versionCode';
  }
  if (actual != expected) {
    stderr.writeln('!! 产物 versionCode=$actual 与期望的 $expected 不一致');
    return '不一致（产物 $actual）';
  }
  stdout.writeln('校验通过：产物 versionCode=$actual 与分配值一致');
  return 'ok';
}

String? _findAapt2() {
  final roots = <String>[
    Platform.environment['ANDROID_HOME'] ?? '',
    Platform.environment['ANDROID_SDK_ROOT'] ?? '',
  ].where((String item) => item.isNotEmpty);
  for (final sdkRoot in roots) {
    final dir = Directory(_join(sdkRoot, 'build-tools'));
    if (!dir.existsSync()) continue;
    final entries = dir.listSync().whereType<Directory>().toList()
      ..sort((Directory a, Directory b) => a.path.compareTo(b.path));
    for (final entry in entries.reversed) {
      for (final name in <String>['aapt2', 'aapt2.exe']) {
        final candidate = File(_join(entry.path, name));
        if (candidate.existsSync()) return candidate.path;
      }
    }
  }
  return null;
}

/// 校验 pubspec.yaml 中的编号与状态文件是否一致。
void _runVerify(
  File pubspecFile,
  File stateFile,
  String versionName,
  Map<String, int> codes,
) {
  final actual = _versionCodeFromPubspec(pubspecFile);
  final expected = codes[versionName];
  stdout.writeln('版本           : $versionName');
  stdout.writeln('状态文件记录   : ${expected ?? '（无）'}');
  stdout.writeln('pubspec.yaml   : $actual');
  if (expected == null) {
    stderr.writeln('状态文件中没有该版本的记录，请先运行一次分配。');
    exit(1);
  }
  if (actual != expected) {
    stderr.writeln('!! 不一致：pubspec.yaml 与 tool/$_stateFileName 对不上');
    exit(1);
  }
  stdout.writeln('一致 ✓');
}

/// 下一个编号：取已有最大值加步长，且不小于起始值。
int _nextCode(Iterable<int> values, int start, int step) {
  var max = start;
  for (final value in values) {
    if (value > max) max = value;
  }
  return max + step;
}

String _versionNameFromPubspec(File pubspecFile) {
  final version = _rawVersionFromPubspec(pubspecFile);
  final plus = version.indexOf('+');
  return plus < 0 ? version : version.substring(0, plus);
}

int? _versionCodeFromPubspec(File pubspecFile) {
  final version = _rawVersionFromPubspec(pubspecFile);
  final plus = version.indexOf('+');
  if (plus < 0) return null;
  return int.tryParse(version.substring(plus + 1));
}

String _rawVersionFromPubspec(File pubspecFile) {
  final text = pubspecFile.readAsStringSync(encoding: utf8);
  final match = RegExp(
    r'^version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(text);
  if (match == null) {
    stderr.writeln('未在 pubspec.yaml 中找到 version 行。');
    exit(64);
  }
  return match.group(1)!;
}

void _writeVersionToPubspec(File pubspecFile, String version) {
  final text = pubspecFile.readAsStringSync(encoding: utf8);
  final pattern = RegExp(r'^version:\s*\S+\s*$', multiLine: true);
  if (!pattern.hasMatch(text)) {
    stderr.writeln('未在 pubspec.yaml 中找到 version 行，无法写入。');
    exit(64);
  }
  pubspecFile.writeAsStringSync(
    text.replaceFirstMapped(pattern, (Match m) => 'version: $version'),
    encoding: utf8,
  );
}

Map<String, Object?> _loadState(File stateFile) {
  if (!stateFile.existsSync()) {
    return <String, Object?>{
      'start': _defaultStart,
      'step': _defaultStep,
      'codes': <String, int>{},
      'history': <Object>[],
    };
  }
  final decoded = jsonDecode(stateFile.readAsStringSync(encoding: utf8));
  if (decoded is! Map) {
    stderr.writeln('状态文件 $stateFile 格式不正确。');
    exit(64);
  }
  return <String, Object?>{
    'start': decoded['start'],
    'step': decoded['step'],
    'codes': decoded['codes'],
    'history': decoded['history'],
  };
}

Map<String, int> _codesFromState(Map<String, Object?> state) {
  final raw = state['codes'];
  if (raw is! Map) return <String, int>{};
  return raw.map(
    (Object? key, Object? value) =>
        MapEntry<String, int>('$key', (value as num).toInt()),
  );
}

List<Map<String, Object?>> _historyFromState(Map<String, Object?> state) {
  final raw = state['history'];
  if (raw is! List) return <Map<String, Object?>>[];
  return raw
      .whereType<Map>()
      .map((Map item) => Map<String, Object?>.from(item))
      .toList();
}

void _writeState(File stateFile, Map<String, Object?> state) {
  const encoder = JsonEncoder.withIndent('  ');
  stateFile.writeAsStringSync('${encoder.convert(state)}\n', encoding: utf8);
}

Future<String?> _gitCommit(Directory root) async {
  try {
    final result = await Process.run(
      'git',
      <String>['rev-parse', '--short', 'HEAD'],
      workingDirectory: root.path,
    );
    if (result.exitCode != 0) return null;
    return '${result.stdout}'.trim();
  } on ProcessException {
    return null;
  }
}

Directory _repoRoot() {
  final script = File(Platform.script.toFilePath());
  return script.parent.parent;
}

String _join(String base, String part, [String? third]) {
  var path = '$base${Platform.pathSeparator}$part';
  if (third != null) {
    path = '$path${Platform.pathSeparator}$third';
  }
  return path;
}

String _mb(int bytes) => (bytes / 1024 / 1024).toStringAsFixed(1);

class _Artifact {
  const _Artifact({required this.path, required this.bytes});
  final String path;
  final int bytes;
}

class _Options {
  const _Options({
    required this.bump,
    required this.noBuild,
    required this.dryRun,
    required this.verify,
    required this.formats,
    required this.start,
    required this.step,
    required this.showHelp,
  });

  /// null = 自动；true = 强制递增；false = 不递增。
  final bool? bump;
  final bool noBuild;
  final bool dryRun;
  final bool verify;
  final List<String> formats;
  final int? start;
  final int? step;
  final bool showHelp;

  factory _Options.fromArgs(List<String> args) {
    bool? bumpOverride;
    final envBump = Platform.environment['RELEASE_BUMP'];
    if (envBump == '1') bumpOverride = true;
    if (envBump == '0') bumpOverride = false;

    var noBuild = false;
    var dryRun = false;
    var verify = false;
    var showHelp = false;
    var bump = bumpOverride;
    final formats = <String>['apk'];
    int? start;
    int? step;

    for (final arg in args) {
      if (arg == '--bump') {
        bump = true;
      } else if (arg == '--no-bump') {
        bump = false;
      } else if (arg == '--no-build') {
        noBuild = true;
      } else if (arg == '--dry-run') {
        dryRun = true;
      } else if (arg == '--verify') {
        verify = true;
      } else if (arg == '-h' || arg == '--help') {
        showHelp = true;
      } else if (arg.startsWith('--format=')) {
        final value = arg.substring('--format='.length);
        formats
          ..clear()
          ..addAll(
            value == 'both' ? <String>['apk', 'appbundle'] : <String>[value],
          );
      } else if (arg.startsWith('--start=')) {
        start = int.tryParse(arg.substring('--start='.length));
      } else if (arg.startsWith('--step=')) {
        step = int.tryParse(arg.substring('--step='.length));
      } else {
        stderr.writeln('未知参数：$arg\n请使用 --help 查看用法。');
        exit(64);
      }
    }

    return _Options(
      bump: bump,
      noBuild: noBuild,
      dryRun: dryRun,
      verify: verify,
      formats: formats,
      start: start,
      step: step,
      showHelp: showHelp,
    );
  }
}
