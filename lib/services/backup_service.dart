import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 备份内容概览，用于在界面上告诉用户备份了什么。
class BackupReport {
  const BackupReport({
    required this.entryCount,
    required this.bytes,
    required this.createdAt,
    this.skippedCount = 0,
  });

  final int entryCount;
  final int bytes;
  final DateTime createdAt;
  final int skippedCount;
}

enum BackupRestorePolicy {
  /// 用备份中的值覆盖本机同名项。
  overwrite,

  /// 只写入本机缺失的项，保留现有设置与内容。
  keepExisting,
}

/// 本地备份：把「重装后拿不回来」的数据打包加密成单个文件。
///
/// 只备份用户自己产生的东西——自定义课程、备注、调课、背景图、设置、同学课表。
/// 教务课表、成绩、考试都能重新拉取，不进备份；账号密码与同步状态也不进。
class BackupService {
  static const String fileNamePrefix = 'LiKeCheng';
  static const String fileExtension = 'likecheng';
  static const String mimeType = 'application/x-likecheng-backup';

  /// 生成不含中文的备份文件名，避免部分文件管理器和分享目标改写中文附件名。
  static String fileNameFor(DateTime now) {
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return '$fileNamePrefix-$stamp.$fileExtension';
  }

  /// 文件头，用来快速识别「这不是备份文件」。
  static const List<int> _magic = [0x4C, 0x49, 0x51, 0x42, 0x4B]; // LIQBK

  static const int _version = 1;
  static const int _iterations = 60000;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _keyLength = 32;
  static const int _tagBits = 128;
  static const Set<String> _backgroundKeys = {
    'schedule_background_base64',
    'schedule_background_transform',
    'schedule_background_opacity',
  };

  /// 不进备份的键。
  ///
  /// - `saved_password`：账号密码不该随备份文件流转；
  /// - `saved_accounts_v1`：多账号凭据列表，同 `saved_password` 的理由。
  ///   备份文件是要被复制、传给别人、丢到网盘上的东西，凭据哪怕混淆过也
  ///   不该跟着走；恢复后重新登录一次即可，代价远小于泄露；
  /// - `online_courses`：教务课表能从服务器重新拉；
  /// - `background_sync_*`：后台同步的运行状态，恢复后应由系统自己重建。
  static bool _skip(String key) {
    if (key == 'saved_password') return true;
    if (key == 'saved_accounts_v1') return true;
    if (key == 'online_courses') return true;
    if (key.startsWith('background_sync_')) return true;
    if (key.startsWith('last_login')) return true;
    return false;
  }

  /// 生成加密备份。口令由用户设定，忘记即无法恢复。
  Future<({Uint8List bytes, BackupReport report})> export({
    required String password,
    bool includeBackgroundBytes = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      if (_skip(key)) continue;
      if (!includeBackgroundBytes && key == 'schedule_background_base64') {
        continue;
      }
      final value = prefs.get(key);
      if (_isSupported(value)) data[key] = value;
    }
    final payload = <String, Object?>{
      'createdAt': DateTime.now().toIso8601String(),
      'entries': data.length,
      'data': data,
    };
    final bytes = await compute(_encodeBackupInBackground, {
      'payload': payload,
      'password': password,
    });
    return (
      bytes: bytes,
      report: BackupReport(
        entryCount: data.length,
        bytes: bytes.length,
        createdAt: DateTime.now(),
      ),
    );
  }

  /// 还原备份：写入本机后需要重启 App 才会全面生效。
  ///
  /// 返回写入的条目数；口令错误或文件损坏时抛 [BackupException]。
  Future<BackupReport> restore({
    required Uint8List bytes,
    required String password,
    BackupRestorePolicy policy = BackupRestorePolicy.overwrite,
    bool restoreBackground = true,
  }) async {
    final decodedResult = await compute(_decryptBackupInBackground, {
      'bytes': bytes,
      'password': password,
    });
    if (decodedResult['ok'] != true) {
      throw BackupException(decodedResult['error']?.toString() ?? '备份内容已损坏');
    }
    final decoded = decodedResult['payload'];
    if (decoded is! Map<String, dynamic>) {
      throw const BackupException('备份内容格式不正确');
    }
    final rawData = decoded['data'];
    if (rawData is! Map<String, dynamic>) {
      throw const BackupException('备份内容缺少数据段');
    }
    final prefs = await SharedPreferences.getInstance();
    var written = 0;
    var skipped = 0;
    for (final entry in rawData.entries) {
      final key = entry.key;
      if (_skip(key)) continue;
      if (!restoreBackground && _backgroundKeys.contains(key)) {
        skipped += 1;
        continue;
      }
      final value = entry.value;
      if (!_isSupported(value)) continue;
      if (policy == BackupRestorePolicy.keepExisting &&
          prefs.containsKey(key)) {
        skipped += 1;
        continue;
      }
      if (value is String) {
        await prefs.setString(key, value);
      } else if (value is bool) {
        await prefs.setBool(key, value);
      } else if (value is int) {
        await prefs.setInt(key, value);
      } else if (value is double) {
        await prefs.setDouble(key, value);
      } else if (value is List) {
        await prefs.setStringList(
          key,
          value.map((item) => item.toString()).toList(),
        );
      }
      written += 1;
    }
    final createdAt =
        DateTime.tryParse(decoded['createdAt']?.toString() ?? '') ??
        DateTime.now();
    return BackupReport(
      entryCount: written,
      bytes: bytes.length,
      createdAt: createdAt,
      skippedCount: skipped,
    );
  }

  /// SharedPreferences 读回来的列表常常是 `List<dynamic>`，
  /// 不能直接判 `is List<String>`，否则字符串列表会被整段漏掉。
  static bool _isSupported(Object? value) =>
      value is String ||
      value is bool ||
      value is int ||
      value is double ||
      (value is List && value.every((item) => item is String));

  /// 文件结构：magic(5) + version(1) + salt(16) + nonce(12) + 密文(含 16 字节 tag)。
  static Uint8List _encodeBackupInBackground(Map<String, Object?> args) {
    final payload = args['payload'] as Map<String, Object?>;
    final password = args['password'] as String;
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    return _encrypt(plain, password);
  }

  static Map<String, Object?> _decryptBackupInBackground(
    Map<String, Object?> args,
  ) {
    try {
      final plain = _decrypt(
        args['bytes'] as Uint8List,
        args['password'] as String,
      );
      final payload = jsonDecode(utf8.decode(plain));
      return {'ok': true, 'payload': payload};
    } catch (error) {
      return {
        'ok': false,
        'error': error is BackupException ? error.message : '备份内容已损坏',
      };
    }
  }

  static Uint8List _encrypt(Uint8List plain, String password) {
    final random = Random.secure();
    final salt = Uint8List.fromList(
      List.generate(_saltLength, (_) => random.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List.generate(_nonceLength, (_) => random.nextInt(256)),
    );
    final key = _deriveKey(password, salt);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters<KeyParameter>(
          KeyParameter(key),
          _tagBits,
          nonce,
          Uint8List(0),
        ),
      );
    final cipherText = cipher.process(plain);
    final out = BytesBuilder()
      ..add(_magic)
      ..addByte(_version)
      ..add(salt)
      ..add(nonce)
      ..add(cipherText);
    return out.toBytes();
  }

  static Uint8List _decrypt(Uint8List bytes, String password) {
    final headerLength = _magic.length + 1 + _saltLength + _nonceLength;
    if (bytes.length <= headerLength) {
      throw const BackupException('这不是有效的备份文件');
    }
    for (var index = 0; index < _magic.length; index += 1) {
      if (bytes[index] != _magic[index]) {
        throw const BackupException('这不是有效的备份文件');
      }
    }
    if (bytes[_magic.length] != _version) {
      throw const BackupException('备份文件版本不受支持');
    }
    var offset = _magic.length + 1;
    final salt = bytes.sublist(offset, offset + _saltLength);
    offset += _saltLength;
    final nonce = bytes.sublist(offset, offset + _nonceLength);
    offset += _nonceLength;
    final cipherText = bytes.sublist(offset);
    final key = _deriveKey(password, salt);
    try {
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters<KeyParameter>(
            KeyParameter(key),
            _tagBits,
            nonce,
            Uint8List(0),
          ),
        );
      return cipher.process(cipherText);
    } catch (_) {
      // GCM 校验失败只会是口令错或文件被改过，两者对用户是同一件事。
      throw const BackupException('口令不正确，或文件已损坏');
    }
  }

  static Uint8List _deriveKey(String password, Uint8List salt) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, _iterations, _keyLength));
    return derivator.process(Uint8List.fromList(utf8.encode(password)));
  }
}

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}
