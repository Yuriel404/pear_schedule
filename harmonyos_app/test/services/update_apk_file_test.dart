import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/update_apk_file.dart';

const _version = '1.1.8';
const _code = 10110;

String _digestOf(List<int> bytes) => sha256.convert(bytes).toString();

List<int> _sampleBytes() => List<int>.generate(1024, (index) => index % 251);

String _finalName(String digest, {int? versionCode}) =>
    updateApkFinalName(_version, versionCode: versionCode, sha256Hex: digest);

Future<File> _writeFile(
  Directory directory,
  String name,
  List<int> bytes,
) async {
  final file = File('${directory.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes);
  return file;
}

void main() {
  group('update_apk_file 命名规则', () {
    test('临时名 = 版本名（+ 构建号），且属于"自己的文件"', () {
      expect(updateApkWorkingName(_version), 'njust_schedule_1.1.8.apk');
      expect(
        updateApkWorkingName(_version, versionCode: _code),
        'njust_schedule_1.1.8_$_code.apk',
      );
      for (final name in <String>[
        updateApkWorkingName(_version),
        updateApkWorkingName(_version, versionCode: _code),
      ]) {
        expect(isUpdateApkFileName(name), isTrue, reason: name);
      }
    });

    test('最终名 = 版本名 + 构建号 + 短摘要，大写摘要归一为小写', () {
      final digest = _digestOf(_sampleBytes());
      expect(
        updateApkFinalName(
          _version,
          versionCode: _code,
          sha256Hex: digest.toUpperCase(),
        ),
        'njust_schedule_1.1.8_${_code}_${digest.substring(0, 8)}.apk',
      );
    });

    test('摘要只取 8 位，完整 64 位摘要不会进文件名', () {
      final digest = _digestOf(_sampleBytes());
      final name = _finalName(digest);
      expect(name, contains(digest.substring(0, 8)));
      expect(name, isNot(contains(digest)));
      expect(name, contains(shortSha256(digest)));
    });

    test('远端没给构建号时略过该段，不留多余下划线', () {
      final digest = _digestOf(_sampleBytes());
      expect(
        _finalName(digest),
        'njust_schedule_1.1.8_${digest.substring(0, 8)}.apk',
      );
      expect(
        updateApkWorkingName(_version),
        isNot(endsWith('_$updateApkExtension')),
      );
    });

    test('同一版本号下内容不同则文件名不同（短摘要的目的）', () {
      final nameA = _finalName(_digestOf([1, 2, 3]), versionCode: _code);
      final nameB = _finalName(_digestOf([3, 2, 1]), versionCode: _code);
      expect(nameA, isNot(nameB));
    });

    test('同一版本号下构建号不同则文件名不同', () {
      final digest = _digestOf(_sampleBytes());
      expect(_finalName(digest, versionCode: _code), isNot(_finalName(digest)));
      expect(
        _finalName(digest, versionCode: _code),
        isNot(_finalName(digest, versionCode: _code + 1)),
      );
    });

    test('版本名 + 构建号 + 内容都相同则文件名稳定，重复下载不会堆积', () {
      final digest = _digestOf(_sampleBytes());
      expect(
        _finalName(digest, versionCode: _code),
        _finalName(digest, versionCode: _code),
      );
    });

    test('版本名与构建号在名字里都看得见', () {
      final name = _finalName(_digestOf(_sampleBytes()), versionCode: _code);
      expect(name, startsWith('njust_schedule_${_version}_${_code}_'));
    });

    test('摘要短于 8 位时原样保留，不抛越界', () {
      expect(shortSha256('a1b2'), 'a1b2');
      expect(
        updateApkFinalName(_version, versionCode: _code, sha256Hex: 'a1b2'),
        'njust_schedule_1.1.8_${_code}_a1b2.apk',
      );
    });

    test('最终名仍能被清理识别，不会漏掉自己下载的包', () {
      expect(
        isUpdateApkFileName(_finalName(_digestOf([9]), versionCode: _code)),
        isTrue,
      );
    });

    test('公共下载目录里别人的文件不会被误认', () {
      for (final name in <String>[
        'other_schedule_1.1.8.apk',
        'njust_schedule_1.1.8.zip',
        'njust_schedule_',
        'njust_schedule_1.1.8.apk.part0',
      ]) {
        expect(isUpdateApkFileName(name), isFalse, reason: name);
      }
    });

    test('分段下载留下的分片能被认出来（清理不会漏）', () {
      for (final name in <String>[
        'njust_schedule_1.1.8.apk.part0',
        'njust_schedule_1.1.8_10110.apk.part3',
        'njust_schedule_1.1.8_10110_a3f9c1d2.apk.part1',
      ]) {
        expect(isUpdateApkPartFileName(name), isTrue, reason: name);
      }
    });

    test('成品包与别人的文件不会被当成分片', () {
      for (final name in <String>[
        'njust_schedule_1.1.8.apk',
        'njust_schedule_1.1.8_10110_a3f9c1d2.apk',
        'njust_schedule_1.1.8.apk.part',
        'njust_schedule_1.1.8.apk.partX',
        'njust_schedule_1.1.8.apk.part0.tmp',
        'other_schedule_1.1.8.apk.part0',
      ]) {
        expect(isUpdateApkPartFileName(name), isFalse, reason: name);
      }
    });
  });

  group('finalizeDownloadedApk', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('update_apk_file');
    });

    tearDown(() async {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    });

    test('远端值匹配时改名成「版本_构建号_短摘要」，临时名不再残留', () async {
      final bytes = _sampleBytes();
      final digest = _digestOf(bytes);
      final file = await _writeFile(
        directory,
        updateApkWorkingName(_version, versionCode: _code),
        bytes,
      );

      final result = await finalizeDownloadedApk(
        file,
        normalizedVersion: _version,
        versionCode: _code,
        expectedSha256: digest,
      );

      expect(
        result.path,
        '${directory.path}${Platform.pathSeparator}'
        '${_finalName(digest, versionCode: _code)}',
      );
      expect(await result.readAsBytes(), bytes);
      expect(await file.exists(), isFalse);
    });

    test('远端值大小写混杂也算匹配', () async {
      final bytes = _sampleBytes();
      final digest = _digestOf(bytes);
      final file = await _writeFile(
        directory,
        updateApkWorkingName(_version, versionCode: _code),
        bytes,
      );

      final result = await finalizeDownloadedApk(
        file,
        normalizedVersion: _version,
        versionCode: _code,
        expectedSha256: digest.toUpperCase(),
      );

      expect(result.path, contains(_finalName(digest, versionCode: _code)));
    });

    test('远端值不匹配时删掉文件并抛错', () async {
      final bytes = _sampleBytes();
      final file = await _writeFile(
        directory,
        updateApkWorkingName(_version, versionCode: _code),
        bytes,
      );

      await expectLater(
        finalizeDownloadedApk(
          file,
          normalizedVersion: _version,
          versionCode: _code,
          expectedSha256: _digestOf([1, 2, 3]),
        ),
        throwsA(isA<Exception>()),
      );
      expect(await file.exists(), isFalse);
    });

    test('远端没给值（null 或空串）时仍按本地摘要命名，不校验', () async {
      final bytes = _sampleBytes();
      final short = shortSha256(_digestOf(bytes));

      for (final expected in <String?>[null, '']) {
        final file = await _writeFile(
          directory,
          updateApkWorkingName(_version, versionCode: _code),
          bytes,
        );
        final result = await finalizeDownloadedApk(
          file,
          normalizedVersion: _version,
          versionCode: _code,
          expectedSha256: expected,
        );
        expect(result.path, contains(short), reason: 'expected=$expected');
        expect(await file.exists(), isFalse, reason: 'expected=$expected');
      }
    });

    test('同名目标已存在时以这次校验过的文件为准（覆盖，不信任磁盘上那份）', () async {
      final bytes = _sampleBytes();
      final digest = _digestOf(bytes);
      final existing = await _writeFile(
        directory,
        _finalName(digest, versionCode: _code),
        bytes,
      );
      final file = await _writeFile(
        directory,
        updateApkWorkingName(_version, versionCode: _code),
        bytes,
      );

      final result = await finalizeDownloadedApk(
        file,
        normalizedVersion: _version,
        versionCode: _code,
        expectedSha256: digest,
      );

      expect(result.path, existing.path);
      expect(await file.exists(), isFalse);
      expect(await existing.exists(), isTrue);
    });
  });
}
