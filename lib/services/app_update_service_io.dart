import '../models/update_info.dart';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateService {
  static const _updateInstallerChannel = MethodChannel(
    'njust_schedule/update_installer',
  );

  bool get shouldShowApkUpdate => true;

  Future<UpdateDownloadPreparation> prepareUpdateDownload(
    String remoteVersion,
  ) async {
    if (!Platform.isAndroid) {
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '当前平台不支持自动下载安装 APK。',
      );
    }

    final downloadDirectoryPath = await _resolveAndroidUpdateDirectoryPath();
    if (downloadDirectoryPath == null || downloadDirectoryPath.isEmpty) {
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '当前设备无法定位可写入的安装包目录，不能自动下载安装 APK。',
      );
    }

    final canInstallApk = await _canRequestPackageInstalls();
    if (!canInstallApk) {
      await _openManageUnknownAppSources();
      return const UpdateDownloadPreparation(
        canDownloadAndInstall: false,
        message: '请先在系统设置中允许本应用安装未知来源应用，然后重新检测更新。',
      );
    }

    return UpdateDownloadPreparation(
      canDownloadAndInstall: true,
      message: '正在下载安装包...',
      downloadDirectoryPath: downloadDirectoryPath,
    );
  }

  Future<String> downloadAndOpenUpdateApk(
    String remoteVersion, {
    required String downloadUrlTemplate,
    required String downloadDirectoryPath,
    required String Function(String version) normalizeVersion,
    int? versionCode,
    String? expectedSha256,
    void Function(int received, int? total)? onProgress,
  }) async {
    final directory = Directory(downloadDirectoryPath);
    await directory.create(recursive: true);

    // 先清掉上次下载残留（没装成或装完没删）的安装包：否则这次可能误打开
    // 之前那一版，用户看到的是"装了却还是旧版本"。
    await clearDownloadedUpdates();

    final normalizedVersion = normalizeVersion(
      remoteVersion,
    ).replaceAll('+', '-').replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final file = File(
      '${directory.path}${Platform.pathSeparator}njust_schedule_$normalizedVersion.apk',
    );
    var downloadUrl = downloadUrlTemplate.replaceAll(
      '{new_version}',
      remoteVersion,
    );
    // 远端若给了构建号，同时支持 {versionCode} 占位符；没有值时保留占位符原样
    // （宁可让地址明显不可用，也不要静默拼出一个错误地址）。
    final code = versionCode;
    if (code != null) {
      downloadUrl = downloadUrl.replaceAll('{versionCode}', code.toString());
    }

    await _downloadFile(downloadUrl, file, onProgress);

    // 远端提供了 SHA-256 才校验：不匹配说明下载被截断或篡改，删掉让用户重试。
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      await _verifySha256(file, expectedSha256);
    }

    final openResult = await OpenFilex.open(file.path);
    if (openResult.type != ResultType.done) {
      throw Exception('安装包已下载到 ${file.path}，但无法自动打开：${openResult.message}');
    }
    return '安装包已下载到：${file.path}';
  }

  /// 已下载安装包的占用字节数。
  Future<int> downloadedUpdatesBytes() =>
      _scanUpdateFiles(delete: false);

  /// 删除已下载但尚未安装（或装完残留）的安装包，返回释放的字节数。
  ///
  /// 只认应用自己的文件名（`njust_schedule_<version>.apk`）：下载目录是公共
  /// 目录，绝不能顺手删掉别人的文件。
  Future<int> clearDownloadedUpdates() => _scanUpdateFiles(delete: true);

  Future<int> _scanUpdateFiles({required bool delete}) async {
    var total = 0;
    for (final directory in await _updateDirectoryCandidates()) {
      if (!await directory.exists()) continue;
      try {
        final entities = await directory.list().toList();
        for (final entity in entities) {
          if (entity is! File) continue;
          if (!_isUpdateApk(entity)) continue;
          try {
            total += await entity.length();
            if (delete) await entity.delete();
          } on FileSystemException {
            // 单个文件读不到 / 删不掉就跳过，不影响其余条目。
          }
        }
      } on FileSystemException {
        // 目录列不出来就当它没有。
      }
    }
    return total;
  }

  bool _isUpdateApk(File file) {
    final name = file.path.split(Platform.pathSeparator).last;
    return name.startsWith('njust_schedule_') && name.endsWith('.apk');
  }

  /// 更新时可能落盘的全部目录：公共下载目录、应用私有 updates、文档目录。
  Future<List<Directory>> _updateDirectoryCandidates() async {
    final directories = <Directory>[];
    final downloads = await getExternalStorageDirectories(
      type: StorageDirectory.downloads,
    );
    if (downloads != null) directories.addAll(downloads);
    final external = await getExternalStorageDirectory();
    if (external != null) {
      directories.add(
        Directory('${external.path}${Platform.pathSeparator}updates'),
      );
    }
    directories.add(await getApplicationDocumentsDirectory());
    return directories;
  }

  Future<String?> _resolveAndroidUpdateDirectoryPath() async {
    final androidDownloadDirs = await getExternalStorageDirectories(
      type: StorageDirectory.downloads,
    );
    if (androidDownloadDirs != null && androidDownloadDirs.isNotEmpty) {
      for (final directory in androidDownloadDirs) {
        if (await directory.exists()) {
          return directory.path;
        }
      }
      return androidDownloadDirs.first.path;
    }

    final externalDirectory = await getExternalStorageDirectory();
    if (externalDirectory != null) {
      return '${externalDirectory.path}${Platform.pathSeparator}updates';
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    return documentsDirectory.path;
  }

  Future<void> _downloadFile(
    String url,
    File file,
    void Function(int received, int? total)? onProgress,
  ) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception('安装包下载失败 (${response.statusCode})');
      }

      // 服务端可能不给 Content-Length：此时 total 为 null，界面回退到不确定进度。
      final total = response.contentLength;
      if (await file.exists()) {
        await file.delete();
      }
      final sink = file.openWrite();
      var received = 0;
      onProgress?.call(received, total);
      try {
        // 自己逐块搬运（而不是 stream.pipe），顺便统计已下载字节上报进度。
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
  }

  /// 校验已下载文件的 SHA-256；不匹配则删除文件并抛异常。
  Future<void> _verifySha256(File file, String expected) async {
    final bytes = await file.readAsBytes();
    final actual = sha256.convert(bytes).toString();
    if (actual.toLowerCase() != expected.toLowerCase()) {
      try {
        await file.delete();
      } on FileSystemException {
        // 删不掉也不影响"判定失败"这个结论。
      }
      throw Exception('安装包校验失败（SHA-256 不匹配），已删除，请重试');
    }
  }

  Future<bool> _canRequestPackageInstalls() async {
    if (!Platform.isAndroid) {
      return false;
    }
    try {
      final result = await _updateInstallerChannel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> _openManageUnknownAppSources() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await _updateInstallerChannel.invokeMethod<void>(
        'openManageUnknownAppSources',
      );
    } on PlatformException {
      return;
    }
  }
}
