import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic_log.dart';
import 'package:njust_schedule/services/diagnostic_store_types.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _FakeStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _MemoryStore extends DiagnosticStore {
  final Map<String, String> segments = {};

  String get all => segments.values.join();

  @override
  Future<List<DiagnosticSegment>> listSegments() async {
    final ids = segments.keys.toList()..sort();
    return [
      for (final id in ids) DiagnosticSegment.fromId(id, segments[id]!.length),
    ];
  }

  @override
  Future<String> readSegment(String id) async => segments[id] ?? '';

  @override
  Future<void> appendSegment(String id, String chunk) async {
    segments[id] = (segments[id] ?? '') + chunk;
  }

  @override
  Future<void> deleteSegment(String id) async {
    segments.remove(id);
  }
}

/// 写盘是排队的，等它落下去。
Future<String> _drain(_MemoryStore store) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    if (store.all.isNotEmpty) return store.all;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return store.all;
}

void main() {
  group('addHttp 落盘内容', () {
    late _FakeStorage storage;
    late _MemoryStore store;
    late DiagnosticLog log;
    late String body;
    late String persisted;

    setUp(() async {
      storage = _FakeStorage();
      store = _MemoryStore();
      log = DiagnosticLog(storage, store);
      await log.setEnabled(true);

      body =
          '<html><body>${'x' * 4000}'
          '登录用户 922110800724，{"password":"secret123"}</body></html>';

      log.addHttp(
        method: 'post',
        url:
            'https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?token=tok_123456',
        requestHeaders: const {
          'Cookie': 'JSESSIONID=ABC123456789XYZ',
          'Authorization': 'Bearer abcdef1234567890',
        },
        requestBody: 'username=202312345678&password=secret123',
        responseHeaders: const {'content-type': 'text/html;charset=GBK'},
        responseBytes: utf8.encode(body),
        statusCode: 200,
        durationMs: 320,
        ttfbMs: 180,
        downloadMs: 140,
        redirectCount: 2,
      );
      persisted = await _drain(store);
    });

    test('不保存响应体全文', () {
      expect(persisted, isNotEmpty);
      expect(body.length, greaterThan(4000));
      // 样本被截断，落盘体积远小于「原文 + 元数据」
      expect(persisted, contains('"sampleTruncated":true'));
      final sampleLength = 2048;
      expect(persisted.length, lessThan(body.length + sampleLength));
      expect(persisted.length, lessThan(6000));
    });

    test('保留可定位的证据：URL、状态码、大小、sha256、耗时', () {
      expect(persisted, contains('xskb_list.do'));
      expect(persisted, contains('"statusCode":200'));
      expect(persisted, contains('"byteLength":'));
      expect(persisted, contains('"sha256"'));
      expect(persisted, contains('"ttfbMs":180'));
      expect(persisted, contains('"downloadMs":140'));
      expect(persisted, contains('"redirectCount":2'));
    });

    test('凭证类内容一律不落盘', () {
      expect(persisted, isNot(contains('secret123')));
      expect(persisted, isNot(contains('ABC123456789XYZ')));
      expect(persisted, isNot(contains('abcdef1234567890')));
      expect(persisted, isNot(contains('tok_123456')));
      expect(persisted, contains('[sha256:'));
    });

    test('学号被打码', () {
      expect(persisted, isNot(contains('202312345678')));
      expect(persisted, isNot(contains('922110800724')));
      expect(persisted, contains('2023123*****'));
    });

    test('报告里也不出现明文凭证', () async {
      final report = await log.buildReport(appVersion: '1.1.5');
      expect(report, isNot(contains('secret123')));
      expect(report, isNot(contains('ABC123456789XYZ')));
      expect(report, contains('脱敏'));
    });
  });

  group('schema 兼容', () {
    test('旧段落里的完整响应体在读取时降级为脱敏样本', () {
      final legacy = DiagnosticHttpRecord.fromJson({
        'method': 'GET',
        'url': 'https://example.com/a',
        'responseBody': '${'y' * 5000}password=secret123',
        'responseByteLength': 5018,
        'statusCode': 200,
      });
      expect(legacy.response, isNotNull);
      expect(legacy.response!.kind, 'text');
      expect(legacy.response!.byteLength, 5018);
      expect(legacy.response!.sampleTruncated, isTrue);
      expect(legacy.response!.sample.length, 2048);
      expect(legacy.response!.sample, isNot(contains('secret123')));
      expect(legacy.response!.fields['legacy_full_body_dropped'], isTrue);
    });

    test('新格式序列化后不再写出 responseBody', () {
      final record = DiagnosticHttpRecord(
        method: 'GET',
        url: 'https://example.com/a',
        statusCode: 200,
        durationMs: 100,
        ttfbMs: 60,
        redirectCount: 1,
        response: null,
      );
      final json = record.toJson();
      expect(json.containsKey('responseBody'), isFalse);
      expect(json['ttfbMs'], 60);
      expect(record.responseByteLength, 0);
      expect(record.timingLabel, contains('TTFB 60ms'));
      expect(record.timingLabel, contains('跳转 1 次'));
    });
  });
}
