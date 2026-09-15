import '../models/update_info.dart';
import 'dart:io';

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
  }) async {
    final directory = Directory(downloadDirectoryPath);
    await directory.create(recursive: true);

    final normalizedVersion = normalizeVersion(
      remoteVersion,
    ).replaceAll('+', '-').replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final file = File(
      '${directory.path}${Platform.pathSeparator}njust_schedule_$normalizedVersion.apk',
    );
    final downloadUrl = downloadUrlTemplate.replaceAll(
      '{new_version}',
      remoteVersion,
    );

    await _downloadFile(downloadUrl, file);

    final openResult = await OpenFilex.open(file.path);
    if (openResult.type != ResultType.done) {
      throw Exception('安装包已下载到 ${file.path}，但无法自动打开：${openResult.message}');
    }
    return '安装包已下载到：${file.path}';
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

  Future<void> _downloadFile(String url, File file) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception('安装包下载失败 (${response.statusCode})');
      }

      if (await file.exists()) {
        await file.delete();
      }
      final sink = file.openWrite();
      try {
        await response.stream.pipe(sink);
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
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
