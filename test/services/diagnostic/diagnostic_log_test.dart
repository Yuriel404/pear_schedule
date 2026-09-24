import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/alert_center.dart';
import 'package:njust_schedule/services/diagnostic/body_summary.dart';
import 'package:njust_schedule/services/diagnostic/diagnostic_level.dart';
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

    test('正文完整落盘，页面内容看得见', () {
      expect(persisted, isNotEmpty);
      expect(body.length, greaterThan(4000));
      // 样本被截断，落盘体积远小于「原文 + 元数据」
      expect(persisted, contains('"bodyTruncated":false'));
      // 页面实际内容必须能看到——这正是"怎么判断是不是改版"的依据
      expect(persisted, contains('登录用户'));
      expect(persisted, contains('"byteLength":4078'));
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
      expect(legacy.response!.bodyTruncated, isFalse);
      expect(legacy.response!.body, isNot(contains('secret123')));
      expect(legacy.response!.fields['legacy_body_redacted'], isTrue);
    });

    test('只有超大正文才被截断', () {
      final huge = 'z' * (defaultBodyLimit + 100);
      final record = DiagnosticHttpRecord.fromJson({
        'method': 'GET',
        'url': 'https://example.com/a',
        'responseBody': huge,
        'responseByteLength': huge.length,
      });
      expect(record.response!.bodyTruncated, isTrue);
      expect(record.response!.body.length, defaultBodyLimit);
      expect(record.response!.byteLength, huge.length);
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

  group('告警接线', () {
    late _MemoryStore store;
    late DiagnosticAlertCenter alertCenter;
    late DiagnosticLog log;

    setUp(() async {
      store = _MemoryStore();
      alertCenter = DiagnosticAlertCenter();
      log = DiagnosticLog(_FakeStorage(), store, alerts: alertCenter);
      await log.setEnabled(true);
    });

    test('WARN 事件进告警流，条目带级别与模块', () {
      final fresh = log.addEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: '解析不完整',
        detail: '47 个课块只解析出 41 门',
      );
      expect(fresh, isTrue);
      expect(log.hasAlerts, isTrue);
      expect(log.alerts, hasLength(1));

      final entry = log.recentFirst.first;
      expect(entry.effectiveLevel, LogLevel.warn);
      expect(entry.module, 'parse');
      expect(entry.eventType, 'parse_incomplete');
      expect(entry.tag, '[告警] ');
    });

    test('同一问题重复只算一条告警，计数累加', () {
      log.addEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: 'a',
      );
      final fresh = log.addEvent(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        step: 'b',
      );
      expect(fresh, isFalse);
      expect(log.alerts, hasLength(1));
      expect(log.alerts.first.count, 2);
    });

    test('INFO 事件不产生告警', () {
      final fresh = log.addEvent(
        module: LogModule.parse,
        eventType: 'empty_result',
        step: '接口返回空结果',
      );
      expect(fresh, isFalse);
      expect(log.hasAlerts, isFalse);
      expect(log.recentFirst.first.effectiveLevel, LogLevel.info);
    });

    test('ERROR 事件标记为错误', () {
      log.addEvent(
        module: LogModule.http,
        eventType: 'network_failed',
        step: '网络失败',
      );
      expect(log.alerts.first.isError, isTrue);
      expect(log.recentFirst.first.tag, '[失败] ');
    });

    test('报告包含告警汇总', () async {
      log.addEvent(
        module: LogModule.sync,
        eventType: 'cache_fallback',
        step: '同步失败，继续展示本地缓存',
      );
      final report = await log.buildReport(appVersion: '1.1.5');
      expect(report, contains('== 告警汇总（1）=='));
      expect(report, contains('退回缓存'));
    });

    test('清空日志时一并清空告警', () async {
      log.addEvent(
        module: LogModule.http,
        eventType: 'network_failed',
        step: 'x',
      );
      await log.clear();
      expect(log.hasAlerts, isFalse);
    });

    test('日志关闭时不产生事件与告警', () async {
      final disabled = DiagnosticLog(
        _FakeStorage(),
        _MemoryStore(),
        alerts: DiagnosticAlertCenter(),
      );
      final fresh = disabled.addEvent(
        module: LogModule.http,
        eventType: 'network_failed',
        step: 'x',
      );
      expect(fresh, isFalse);
      expect(disabled.hasAlerts, isFalse);
    });
  });
}
