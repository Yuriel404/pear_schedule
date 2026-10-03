/// 更新安装包在本地的命名与落盘规则。
///
/// 最终文件名 = **版本名 + 构建号 + 短摘要**：
/// `njust_schedule_1.1.8_10110_a3f9c1d2.apk`。远端没给构建号时略过那一段：
/// `njust_schedule_1.1.8_a3f9c1d2.apk`。
///
/// 三段各有分工：
///
/// - **版本名 / 构建号**（身份）：一眼看出这是哪个版本、哪个构建；
/// - **短摘要**（指纹）：版本号会重发——同一个 `1.1.8` 补个热修重传、或本地反复出
///   同一版本的调试包，内容变了而版本号没变。摘要取自**下载到本地的字节**，所以
///   "摘要段不同"必然对应"内容不同"，这些包不会共用一个文件名，也不会被当成
///   "还是旧的那个"；
/// - 顺带一个好处：残留包无法被误当成这次的包打开，正确性不再依赖"下载前先清理"。
///
/// 摘要只取前 [updateApkShortHashLength] 位（够区分同版本号下的不同构建，又不至于
/// 让文件名长得没法看）。它的用途是**区分**，不是替代校验：完整 SHA-256 的比对在
/// [finalizeDownloadedApk] 里做。
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

/// 本应用下载的安装包统一前缀。
///
/// 清理时只认这个前缀：下载目录是公共目录，绝不能顺手删掉别人的文件。
const String updateApkPrefix = 'njust_schedule_';

/// 安装包扩展名。
const String updateApkExtension = '.apk';

/// 文件名里短摘要的长度（十六进制位数）。
///
/// 8 位 = 32 bit：同一个版本号要撞名得攒下几万个不同构建，实际不可能；
/// 同时文件名仍然短到可以一眼扫过。
const int updateApkShortHashLength = 8;

/// 下载过程中的临时文件名：`njust_schedule_<版本>[_<构建号>].apk`。
///
/// 它是**过程态**，同样带 [updateApkPrefix]，所以中途夭折（断电、进程被杀）
/// 留下的残包会在下次更新时被清理掉。
String updateApkWorkingName(String normalizedVersion, {int? versionCode}) =>
    '${_updateApkNameStem(normalizedVersion, versionCode)}$updateApkExtension';

/// 下载完成后的最终文件名：
/// `njust_schedule_<版本>[_<构建号>]_<短摘要>.apk`。
///
/// 与 [updateApkWorkingName] 共用一个名字主干，所以最终名就是"临时名 + 摘要段"。
String updateApkFinalName(
  String normalizedVersion, {
  int? versionCode,
  required String sha256Hex,
}) =>
    '${_updateApkNameStem(normalizedVersion, versionCode)}'
    '_${shortSha256(sha256Hex)}$updateApkExtension';

/// 两个阶段共用的名字主干：版本名，有构建号时再缀上构建号。
String _updateApkNameStem(String normalizedVersion, int? versionCode) {
  final stem = '$updateApkPrefix$normalizedVersion';
  return versionCode == null ? stem : '${stem}_$versionCode';
}

/// 完整 SHA-256 取前 [updateApkShortHashLength] 位，作为文件名里的构建指纹。
String shortSha256(String sha256Hex) {
  final normalized = sha256Hex.toLowerCase();
  return normalized.length <= updateApkShortHashLength
      ? normalized
      : normalized.substring(0, updateApkShortHashLength);
}

/// 是否是本应用下载的安装包。
bool isUpdateApkFileName(String fileName) =>
    fileName.startsWith(updateApkPrefix) &&
    fileName.endsWith(updateApkExtension);

/// 是否是分段下载留下的临时分片：`njust_schedule_<...>.apk.part<序号>`。
///
/// 分片只在下载过程中存在，正常路径收尾时会删掉；进程被杀或断电才会留下。
/// 清理时要一并认走，否则会白占一份安装包大小的空间。
bool isUpdateApkPartFileName(String fileName) {
  if (!fileName.startsWith(updateApkPrefix)) return false;
  const marker = '$updateApkExtension.part';
  final index = fileName.lastIndexOf(marker);
  if (index < 0) return false;
  final suffix = fileName.substring(index + marker.length);
  return suffix.isNotEmpty && int.tryParse(suffix) != null;
}

/// 流式计算文件 SHA-256：安装包动辄上百 MB，不能整份读进内存。
Future<String> sha256OfFile(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}

/// 校验失败：下载到的字节与远端公布的 SHA-256 不一致（文件已删除）。
///
/// 单独定义类型，是为了让调用方能把它跟"下载过程本身出错"分开记录——两者对用户
/// 的含义不同：前者是包不对，后者是没下下来。
class UpdateApkChecksumException implements Exception {
  const UpdateApkChecksumException({
    required this.expected,
    required this.actual,
  });

  /// 远端公布的值（小写十六进制）。
  final String expected;

  /// 本地重算出来的值（小写十六进制）。
  final String actual;

  @override
  String toString() => '安装包校验失败（SHA-256 不匹配），已删除，请重试';
}

/// 收尾三步：算摘要 →（远端给了值就）与远端比对 → 改名成
/// 「版本_构建号_短摘要」。
///
/// [normalizedVersion] / [versionCode] 只用于拼文件名，应与下载时用的那两个完全
/// 一致（构建号就是远端给的那个，没给就传 null）。
/// [expectedSha256] 为空表示远端没提供参照值：此时仍按本地摘要命名，但那只能
/// 说明"内容此后没变过"，**不构成**可信校验——别把两件事混为一谈。
///
/// 校验不通过会删掉文件并抛 [UpdateApkChecksumException]；改名失败则退回原名
/// （仍是可安装的完整包）——内容已经过校验，不值得因为改名失败让用户重下一遍。
Future<File> finalizeDownloadedApk(
  File file, {
  required String normalizedVersion,
  int? versionCode,
  String? expectedSha256,
}) async {
  final digest = await sha256OfFile(file);
  final expected = expectedSha256?.toLowerCase();
  if (expected != null && expected.isNotEmpty && digest != expected) {
    await deleteQuietly(file);
    throw UpdateApkChecksumException(expected: expected, actual: digest);
  }
  return _renameToFinal(file, normalizedVersion, versionCode, digest);
}

Future<File> _renameToFinal(
  File file,
  String normalizedVersion,
  int? versionCode,
  String digest,
) async {
  final name = updateApkFinalName(
    normalizedVersion,
    versionCode: versionCode,
    sha256Hex: digest,
  );
  final target = File('${file.parent.path}${Platform.pathSeparator}$name');
  if (target.path == file.path) return file;
  try {
    // 同名目标一律以这次校验过的文件为准，直接覆盖。
    // 不能"看到同名就留下它、丢掉自己这份"：同名只说明名字里那串摘要一样，磁盘上那份
    // 可能被换过或损坏（名字对、内容不对），那样等于把刚校验过的包换成一个坏包。
    if (await target.exists()) {
      await deleteQuietly(target);
    }
    return await file.rename(target.path);
  } on FileSystemException {
    // 改名失败就退回临时名：内容已经算过摘要、可以安装，不值得让用户重下一遍。
    return file;
  }
}

/// 删掉文件；删不掉也不抛错。
///
/// 清理动作（校验失败、覆盖同名旧包、下载失败）本身不该变成新的报错来源：
/// 没删掉最坏的后果只是多占一点空间，下次更新还会再清一遍。
Future<void> deleteQuietly(File file) async {
  try {
    await file.delete();
  } on FileSystemException {
    // 忽略：没删掉不影响判定结论。
  }
}
