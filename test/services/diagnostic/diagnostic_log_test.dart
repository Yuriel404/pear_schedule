import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/alert_center.dart';
import 'package:njust_schedule/services/diagnostic/response_body.dart';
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

    test('正文完整落盘，与原文逐字符一致', () {
      final entry = Map<String, dynamic>.from(
        jsonDecode(persisted.trim()) as Map,
      );
      final record = DiagnosticHttpRecord.fromJson(
        Map<String, dynamic>.from(entry['http'] as Map),
      );
      expect(record.response!.body, body);
      expect(persisted, contains('"bodyTruncated":false'));
      expect(persisted, contains('"byteLength":4078'));
    });

    test('保留可定位的证据：URL、状态码、大小、耗时', () {
      expect(persisted, contains('xskb_list.do'));
      expect(persisted, contains('"statusCode":200'));
      expect(persisted, contains('"byteLength":'));
      expect(persisted, contains('"ttfbMs":180'));
      expect(persisted, contains('"downloadMs":140'));
      expect(persisted, contains('"redirectCount":2'));
    });

    test('请求与响应一律按原样落盘，不做脱敏', () {
      // 一旦改写，用户就没法拿这份日志复现问题。
      expect(persisted, contains('secret123'));
      expect(persisted, contains('ABC123456789XYZ'));
      expect(persisted, contains('abcdef1234567890'));
      expect(persisted, contains('tok_123456'));
    });

    test('学号原样保留', () {
      expect(persisted, contains('202312345678'));
      expect(persisted, contains('922110800724'));
    });

    test('报告按原样输出，并如实说明未脱敏', () async {
      final report = await log.buildReport(appVersion: '1.1.5');
      expect(report, contains('secret123'));
      expect(report, contains('ABC123456789XYZ'));
      expect(report, contains('未做脱敏'));
    });
  });

  group('schema 兼容', () {
    test('旧段落里的完整响应体原样读回', () {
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
      expect(legacy.response!.body, contains('secret123'));
    });

    test('旧段落正文不再被二次截断', () {
      final huge = 'z' * (defaultBodyLimit + 100);
      final record = DiagnosticHttpRecord.fromJson({
        'method': 'GET',
        'url': 'https://example.com/a',
        'responseBody': huge,
        'responseByteLength': huge.length,
      });
      expect(record.response!.bodyTruncated, isFalse);
      expect(record.response!.body.length, huge.length);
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

  group('Clarity 日志转投', () {
    late _MemoryStore store;
    late DiagnosticLog log;

    setUp(() async {
      store = _MemoryStore();
      log = DiagnosticLog(_FakeStorage(), store);
      await log.setEnabled(true);
    });

    test('I 级进入诊断日志，来源标记为 Clarity', () {
      log.addClarityLine(
        '[Clarity] I: Clarity activated! with user Configs '
        'ProjectConfig{activate: true}',
      );
      final entry = log.recentFirst.first;
      expect(entry.step, 'Clarity');
      expect(entry.effectiveLevel, LogLevel.info);
      // 前缀已由 step 表达，正文里不再重复一段 `[Clarity] I:`。
      expect(entry.detail, startsWith('Clarity activated!'));
      expect(entry.toLine(), contains('Clarity activated!'));
    });

    test('V 级逐帧噪声丢弃', () {
      log.addClarityLine(
        '[Clarity] V: [proxy_box.dart::paint] Ignoring RenderSemanticsAnnotations',
      );
      expect(log.isEmpty, isTrue);
    });

    test('非 Clarity 的 print 不掺进来', () {
      log.addClarityLine('I/flutter ( 123): 框架自己的输出');
      log.addClarityLine('没有前缀的普通文本');
      expect(log.isEmpty, isTrue);
    });

    test('E 级标失败、W 级标告警', () {
      log.addClarityLine('[Clarity] E: upload failed');
      log.addClarityLine('[Clarity] W: retrying');
      expect(log.recentFirst[1].tag, '[失败] ');
      expect(log.recentFirst[0].tag, '[告警] ');
    });

    test('多行输出整段保留', () {
      log.addClarityLine('[Clarity] E: boom\nstack line 1\nstack line 2');
      expect(log.recentFirst.first.detail, contains('stack line 2'));
    });

    test('转投内容会落盘，导出报告里能看到', () async {
      log.addClarityLine('[Clarity] I: Clarity activated!');
      expect(await _drain(store), contains('Clarity activated!'));
      final report = await log.buildReport(appVersion: '1.1.8');
      expect(report, contains('Clarity'));
    });

    test('日志关闭时不记录', () {
      final disabled = DiagnosticLog(_FakeStorage(), _MemoryStore());
      disabled.addClarityLine('[Clarity] I: Clarity activated!');
      expect(disabled.isEmpty, isTrue);
      disabled.dispose();
    });

    test('构造时登记为 current，dispose 后清空', () {
      expect(identical(DiagnosticLog.current, log), isTrue);
      log.dispose();
      expect(DiagnosticLog.current, isNull);
    });
  });

  group('控制台调试输出转投', () {
    late DiagnosticLog log;

    setUp(() async {
      log = DiagnosticLog(_FakeStorage(), _MemoryStore());
      await log.setEnabled(true);
    });

    test('带标签的应用调试行记为调试级别，完整保留正文', () {
      log.addConsoleLine('[image-cache] 下载 分层校验环.png 12345 字节');
      final entry = log.recentFirst.single;
      expect(entry.step, '控制台');
      expect(entry.effectiveLevel, LogLevel.debug);
      expect(entry.detail, contains('分层校验环.png'));
      expect(entry.detail, contains('12345'));
    });

    test('Clarity 仍走原路径，[diag] 镜像与无标签框架输出不记录', () {
      log.addConsoleLine('[Clarity] E: upload failed');
      log.addConsoleLine('[diag] 诊断日志自己的镜像');
      log.addConsoleLine('I/flutter ( 123): 框架自己的输出');
      expect(log.entries, hasLength(1));
      expect(log.recentFirst.single.step, 'Clarity');
      expect(log.recentFirst.single.effectiveLevel, LogLevel.error);
    });
  });
}
