import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:njust_schedule/services/exam_info_key_codec.dart';

import 'gen_release_notes.dart';
import 'sync_web_version.dart';

/// 发布构建脚本：管理 Android versionCode 的递增，并触发 release 构建。
///
/// versionCode 取自 pubspec.yaml 的 `version: <名称>+<编号>`，由 Flutter 写入
/// APK / AAB。本脚本负责：
///
/// - 为新版本分配 versionCode：取 pubspec.yaml 中当前编号 + 步长（默认 1）
/// - **硬约束：同一个 versionCode 不得分配给两个不同版本**（重复会让升级判定
///   出错）。编号本身允许跳号——只要不与历史重复、且比已安装用户的更大即可
/// - `--no-bump` 可保持当前编号（用于同版本重新打包 / 重签名）
/// - pubspec.yaml 未带 `+编号` 时按「历史已分配的最大编号 + 步长」分配，
///   不会退回起始值——否则 versionCode 会变小，已安装用户装不上新包
/// - 把每次发布写入版本历史，便于追溯
/// - 为构建注入 `BUILD_TIME`（App 内长按应用页「设置」卡片可查看）
/// - 构建后校验产物中的 versionCode 是否与分配值一致
/// - 构建出 APK 后自动计算 SHA-256 并写入 `release/package_info.json`
///   （版本指针源副本：version / versionCode / sha256，保留 notes 等人工字段）；
///   可用 `--no-package-info` 关闭
/// - 默认只为 `android-arm` / `android-arm64` 构建；`x86_64` 只存在于模拟器，
///   放进发布包会白占约 21MB（可用 `--target-platform` 覆盖）
///
/// 用法见 [_usage]。
const String _stateFileName = 'release_version.json';
const int _defaultStep = 1;
const int _defaultStart = 10105;

/// 默认只为真实设备的两种 ARM ABI 构建：`x86_64` 只有模拟器会用到。
const String _defaultTargetPlatform = 'android-arm,android-arm64';

/// 考试信息服务密钥的本地文件（相对 tool 目录），已写入 .gitignore。
const String _examInfoKeyFile = 'exam_info_key.local';

const String _usage =
    '''
发布构建脚本

  dart run tool/release.dart [选项]

选项：
  --bump              递增 versionCode（默认行为：当前值 + 步长）
  --no-bump           不递增，保持 pubspec.yaml 当前编号（同版本重打包/重签名）
  --no-build          只更新版本号，不执行构建
  --no-package-info   构建 APK 后不改写 release/package_info.json
  --format=<格式>     apk（默认）| appbundle | both
  --target-platform=<列表>
                      逗号分隔，默认 $_defaultTargetPlatform
                      （不含 x86_64：模拟器验证走 debug 构建）
                      可选值：android-arm / android-arm64 / android-x86 / android-x64
                      注意是 android-x64，不是 android-x86_64
  --start=<N>         设置 versionCode 起始值（用于初始化）
  --step=<N>          设置递增步长，默认 1
  --dry-run           只打印将要发生的变更，不写任何文件
  --verify            校验 pubspec.yaml 与版本状态是否一致
  -h, --help          显示本帮助

环境变量：
  RELEASE_BUMP=1      等价于 --bump
  RELEASE_BUMP=0      等价于 --no-bump

规则：同一个 versionCode 只能对应一个版本（禁止重复）；编号允许跳号。

密钥：考试信息服务的座位查询密钥放在 tool/$_examInfoKeyFile（不入库），
构建时编码后注入 --dart-define=EXAM_INFO_KEY。文件缺失不中断构建，App 内的
座位查询自动关闭，其余功能不受影响。CI 用同名文件或 Secret 提供。

状态与历史保存在 tool/release_version.json，随版本一起提交以便追溯。
构建 APK 后会自动把 version / versionCode / sha256 写入
release/package_info.json（保留 notes 等人工字段）。下载地址不必写进指针：
App 内置了按版本名拼接的地址模板，确有特例时再手工加 downloadUrl。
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
  final history = _historyFromState(state);
  final step = (state['step'] as int?) ?? _defaultStep;
  final start = (state['start'] as int?) ?? _defaultStart;

  if (options.verify) {
    _runVerify(pubspecFile, stateFile, versionName, codes);
    return;
  }

  final int? currentCode = _versionCodeFromPubspec(pubspecFile);
  final int target;
  final String action;
  if (currentCode == null) {
    // pubspec.yaml 尚未带 +编号。历史里可能已经用过比 start 更大的编号
    // （例如上一版是 1.1.5+10106），直接取 start 会让 versionCode 变小，
    // 已安装用户因此装不上新包，所以按「历史最大编号 + 步长」分配，
    // 并保证不小于起始值。
    final maxUsed = _maxAssignedCode(codes, history);
    final fromHistory = maxUsed == null ? start : maxUsed + step;
    target = fromHistory > start ? fromHistory : start;
    action = maxUsed == null ? '首版分配起始值' : '无编号：历史最大 $maxUsed +$step';
  } else if (options.bump == false) {
    // 保持当前编号：同版本重新打包 / 重签名时使用。
    target = currentCode;
    action = '保持当前编号';
  } else {
    // 默认：当前编号 + 步长（默认 1）。
    target = currentCode + step;
    action = '当前值 +$step';
  }

  // 硬约束：同一个 versionCode 不能分配给两个不同版本（允许跳号，但禁止重复）。
  final reusedBy = codes.entries
      .where(
        (MapEntry<String, int> e) => e.value == target && e.key != versionName,
      )
      .map((MapEntry<String, int> e) => e.key)
      .toList();
  if (reusedBy.isNotEmpty) {
    stderr.writeln(
      '!! versionCode $target 已被版本 ${reusedBy.join('、')} 占用，禁止重复分配。\n'
      '   编号允许跳号，但不能与历史版本重复；请改用未使用过的编号。',
    );
    exit(65);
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

  // Web 加载页显示的版本号取自 web/manifest.json，事实来源同样是 pubspec.yaml，
  // 顺手同步掉：这一步过去靠手工维护，实际漏过一次（加载页显示的是旧号）。
  syncWebVersionFromPubspec(root: root);

  if (options.noBuild) {
    stdout.writeln('\n已跳过构建（--no-build）。');
    return;
  }

  // 构建前把 RELEASE_NOTES.md 同步进 App：内页「软件日志」展示的就是它全文。
  generateReleaseNotes(root);

  for (final format in options.formats) {
    final artifact = await _buildRelease(root, format, options.targetPlatform);
    if (artifact == null) continue;
    entry['format'] = format;
    entry['artifact'] = artifact.path;
    entry['bytes'] = artifact.bytes;
    if (format == 'apk') {
      entry['verified'] = _verifyApkVersionCode(artifact.path, target);
      if (!options.noPackageInfo) {
        // 版本指针的 sha256 必须来自「这次要发布的那个包」：当场算、当场写、
        // 当场回读校验，不靠人记、也不依赖 CI 里另写一段脚本。
        final digest = await _sha256OfFile(File(artifact.path));
        entry['sha256'] = digest;
        await _writePackageInfo(
          File(_join(root.path, 'release', 'package_info.json')),
          versionName: versionName,
          versionCode: target,
          sha256Hex: digest,
        );
        stdout.writeln('已写入 release/package_info.json（sha256=$digest）');
      }
    }
    _writeState(stateFile, state);
  }

  stdout.writeln('\n完成。历史记录已写入 tool/$_stateFileName');
}

/// 构建 release 产物，返回产物信息（失败返回 null）。
Future<_Artifact?> _buildRelease(
  Directory root,
  String format,
  String targetPlatform,
) async {
  stdout.writeln('\n=== flutter build $format --release ===');
  // 构建时间：在发起构建的瞬间取样，注入 APK 供 App 内「构建信息」面板展示。
  // 用 UTC 写入、App 侧固定转成 UTC+8（北京时间）显示，与设备时区无关。
  final buildTime = DateTime.now().toUtc().toIso8601String();
  final examKeyHex = _readExamInfoKeyHex(root);
  final result = await Process.run(
    'flutter',
    <String>[
      'build',
      format,
      '--release',
      // 只打包真实设备用到的 ABI。注意：build.gradle.kts 里的 ndk.abiFilters
      // 对 Flutter 的 libflutter.so / libapp.so 无效，会被这里的参数覆盖，
      // 因此 ABI 必须在命令行指定。
      '--target-platform=$targetPlatform',
      '--dart-define=BUILD_TIME=$buildTime',
      if (examKeyHex.isNotEmpty) '--dart-define=EXAM_INFO_KEY=$examKeyHex',
    ],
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
      : <String>[
          'build',
          'app',
          'outputs',
          'bundle',
          'release',
          'app-release.aab',
        ];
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

/// 读取考试信息服务密钥，编码成给 `--dart-define` 的十六进制串。
///
/// 明文只存在 `tool/exam_info_key.local`（已 gitignore），仓库与源码里都不出现；
/// 产物里存的是编码后的十六进制串，运行时由 `decodeExamInfoKey` 还原。
/// 文件缺失或为空时返回空串：构建照常进行，App 内的座位查询自动关闭。
String _readExamInfoKeyHex(Directory root) {
  final file = File(_join(root.path, 'tool', _examInfoKeyFile));
  if (!file.existsSync()) {
    stdout.writeln('提示：未找到 tool/$_examInfoKeyFile，本次构建不含座位查询密钥。');
    return '';
  }
  final plain = file.readAsStringSync(encoding: utf8).trim();
  if (plain.isEmpty) {
    stderr.writeln('警告：tool/$_examInfoKeyFile 是空文件，座位查询将不可用。');
    return '';
  }
  return encodeExamInfoKey(plain);
}

/// 用 aapt2 读取 APK 实际的 versionCode，与期望值比对。
String _verifyApkVersionCode(String apkPath, int expected) {
  final aapt2 = _findAapt2();
  if (aapt2 == null) {
    return 'aapt2 未找到，已跳过校验';
  }
  final result = Process.runSync(aapt2, <String>[
    'dump',
    'badging',
    apkPath,
  ], runInShell: true);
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

/// 历史中已经分配过的最大 versionCode；从没有分配过则返回 null。
///
/// 同时看 `codes`（每个版本名对应的编号）与 `history`（每次发布的记录），
/// 两者取最大——只取其一都可能漏掉某次分配。
int? _maxAssignedCode(
  Map<String, int> codes,
  List<Map<String, Object?>> history,
) {
  var max = 0;
  var found = false;
  for (final code in codes.values) {
    if (!found || code > max) {
      max = code;
      found = true;
    }
  }
  for (final entry in history) {
    final raw = entry['versionCode'];
    if (raw is! num) continue;
    final code = raw.toInt();
    if (!found || code > max) {
      max = code;
      found = true;
    }
  }
  return found ? max : null;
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
  final text = '${encoder.convert(state)}\n';
  // 状态文件位于工作区，写盘瞬间可能被文件索引 / 安全扫描短暂映射占用
  //（Windows 会报 errno 1224）。构建本身耗时很长，这里宁可短暂重试，
  // 也不要因为一次瞬时占用让版本号已经改了、状态却没落盘。
  const maxAttempts = 50;
  for (var attempt = 1; ; attempt++) {
    try {
      stateFile.writeAsStringSync(text, encoding: utf8);
      return;
    } on FileSystemException catch (error) {
      if (attempt >= maxAttempts) rethrow;
      if (attempt == 1) {
        stderr.writeln('状态文件暂时被占用，重试写入：${error.message}');
      }
      sleep(const Duration(milliseconds: 200));
    }
  }
}

/// 计算文件的 SHA-256（小写十六进制）。
Future<String> _sha256OfFile(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}

/// 把版本 / 构建号 / 摘要写进版本指针源副本，保留其余字段（如 notes）。
///
/// 不写 `downloadUrl`：App 内置了按版本名拼接的地址模板，指针里不必重复；
/// 确有特例时再手工加。
///
/// 写入后**回读校验**：写进去的 sha256 必须与本次产物一致，否则直接失败——
/// 宁可不发布，也不要让 App 拿着错的摘要去校验下载。
Future<void> _writePackageInfo(
  File file, {
  required String versionName,
  required int versionCode,
  required String sha256Hex,
}) async {
  final existing = <String, Object?>{};
  if (file.existsSync()) {
    final decoded = jsonDecode(file.readAsStringSync(encoding: utf8));
    if (decoded is Map) {
      existing.addAll(Map<String, Object?>.from(decoded));
    }
  }
  // 机器维护的字段排前面；notes 等人工字段保持原有顺序与内容。
  final ordered = <String, Object?>{
    'version': 'v$versionName',
    'versionCode': versionCode,
    'sha256': sha256Hex,
  };
  for (final MapEntry<String, Object?> item in existing.entries) {
    if (ordered.containsKey(item.key)) continue;
    ordered[item.key] = item.value;
  }
  const encoder = JsonEncoder.withIndent('  ');
  await file.parent.create(recursive: true);
  file.writeAsStringSync('${encoder.convert(ordered)}\n', encoding: utf8);

  final roundTrip = jsonDecode(file.readAsStringSync(encoding: utf8));
  final written = roundTrip is Map ? roundTrip['sha256'] : null;
  if (written != sha256Hex) {
    stderr.writeln('!! package_info.json 回读的 sha256 与产物不一致，已中止');
    exit(70);
  }
}

Future<String?> _gitCommit(Directory root) async {
  try {
    final result = await Process.run('git', <String>[
      'rev-parse',
      '--short',
      'HEAD',
    ], workingDirectory: root.path);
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
    required this.noPackageInfo,
    required this.dryRun,
    required this.verify,
    required this.formats,
    required this.start,
    required this.step,
    required this.targetPlatform,
    required this.showHelp,
  });

  /// null = 自动；true = 强制递增；false = 不递增。
  final bool? bump;
  final bool noBuild;
  final bool noPackageInfo;
  final bool dryRun;
  final bool verify;
  final List<String> formats;
  final int? start;
  final int? step;

  /// 传给 `flutter build --target-platform` 的 ABI 列表。
  final String targetPlatform;
  final bool showHelp;

  factory _Options.fromArgs(List<String> args) {
    bool? bumpOverride;
    final envBump = Platform.environment['RELEASE_BUMP'];
    if (envBump == '1') bumpOverride = true;
    if (envBump == '0') bumpOverride = false;

    var noBuild = false;
    var noPackageInfo = false;
    var dryRun = false;
    var verify = false;
    var showHelp = false;
    var bump = bumpOverride;
    final formats = <String>['apk'];
    int? start;
    int? step;
    var targetPlatform = _defaultTargetPlatform;

    for (final arg in args) {
      if (arg == '--bump') {
        bump = true;
      } else if (arg == '--no-bump') {
        bump = false;
      } else if (arg == '--no-build') {
        noBuild = true;
      } else if (arg == '--no-package-info') {
        noPackageInfo = true;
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
      } else if (arg.startsWith('--target-platform=')) {
        targetPlatform = arg.substring('--target-platform='.length);
      } else {
        stderr.writeln('未知参数：$arg\n请使用 --help 查看用法。');
        exit(64);
      }
    }

    return _Options(
      bump: bump,
      noBuild: noBuild,
      noPackageInfo: noPackageInfo,
      dryRun: dryRun,
      verify: verify,
      formats: formats,
      start: start,
      step: step,
      targetPlatform: targetPlatform,
      showHelp: showHelp,
    );
  }
}
