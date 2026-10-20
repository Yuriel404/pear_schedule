import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/diagnostic/alert_center.dart';
import 'package:njust_schedule/services/diagnostic/diagnostic_level.dart';

void main() {
  group('强制级别规则', () {
    test('解析类：空结果是 INFO，不完整是 WARN，失败是 ERROR', () {
      expect(levelForEvent('empty_result'), LogLevel.info);
      expect(levelForEvent('parse_incomplete'), LogLevel.warn);
      expect(levelForEvent('parse_failed'), LogLevel.error);
    });

    test('「最终成功但过程异常」必须留痕为 WARN', () {
      expect(levelForEvent('retry_succeeded'), LogLevel.warn);
      expect(levelForEvent('timeout_succeeded'), LogLevel.warn);
      expect(levelForEvent('cache_fallback'), LogLevel.warn);
      expect(levelForEvent('session_reuse_anomaly'), LogLevel.warn);
    });

    test('存储类：写库失败是 ERROR，日志降级是 WARN', () {
      expect(levelForEvent('db_write_failed'), LogLevel.error);
      expect(levelForEvent('log_write_failed'), LogLevel.warn);
    });

    test('更新类：回退与前置拦截是 WARN，校验/下载/安装失败是 ERROR', () {
      expect(levelForEvent('update_multipart_fallback'), LogLevel.warn);
      expect(levelForEvent('update_download_blocked'), LogLevel.warn);
      expect(levelForEvent('update_sha256_mismatch'), LogLevel.error);
      expect(levelForEvent('update_download_failed'), LogLevel.error);
      expect(levelForEvent('update_install_open_failed'), LogLevel.error);
      expect(levelForEvent('update_download_reused'), LogLevel.info);
      expect(levelForEvent('update_download_started'), LogLevel.info);
      expect(levelForEvent('update_download_finished'), LogLevel.info);
    });

    test('未登记的事件按 INFO 处理', () {
      expect(levelForEvent('something_new'), LogLevel.info);
    });
  });

  group('告警流与去重', () {
    late DiagnosticAlertCenter center;

    setUp(() {
      center = DiagnosticAlertCenter(window: const Duration(minutes: 10));
    });

    test('INFO 不进告警流', () {
      final fresh = center.record(
        module: LogModule.parse,
        eventType: 'empty_result',
        message: '接口返回 0 条',
      );
      expect(fresh, isFalse);
      expect(center.active, isEmpty);
    });

    test('WARN 首次进流，窗口内重复只累加计数', () {
      final start = DateTime(2026, 9, 23, 10);
      final scoped = DiagnosticAlertCenter(clock: () => start);
      final first = scoped.record(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        message: '47 个课块只解析出 41 门',
        at: start,
      );
      final second = scoped.record(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        message: '48 个课块只解析出 42 门',
        at: start.add(const Duration(seconds: 30)),
      );

      expect(first, isTrue);
      expect(second, isFalse);
      expect(scoped.active, hasLength(1));
      expect(scoped.active.first.count, 2);
      expect(scoped.active.first.displayTitle, '解析不完整 ×2');
      // 消息取最新一条
      expect(scoped.active.first.message, contains('48'));
    });

    test('不同模块或不同事件各自独立', () {
      center.record(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        message: 'a',
      );
      center.record(
        module: LogModule.http,
        eventType: 'parse_incomplete',
        message: 'b',
      );
      center.record(
        module: LogModule.parse,
        eventType: 'cache_fallback',
        message: 'c',
      );
      expect(center.active, hasLength(3));
    });

    test('有 trace_id 时按「一次操作 + 事件类型」去重', () {
      center.record(
        module: LogModule.http,
        eventType: 'retry_succeeded',
        message: 'a',
        traceId: 't-1',
      );
      center.record(
        module: LogModule.http,
        eventType: 'retry_succeeded',
        message: 'b',
        traceId: 't-2',
      );
      expect(center.active, hasLength(2));
    });

    test('超出窗口后再次出现算新告警', () {
      final start = DateTime(2026, 9, 23, 10);
      final later = start.add(const Duration(minutes: 11));
      final scoped = DiagnosticAlertCenter(clock: () => later);
      scoped.record(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        message: 'a',
        at: start,
      );
      final again = scoped.record(
        module: LogModule.parse,
        eventType: 'parse_incomplete',
        message: 'b',
        at: later,
      );
      expect(again, isTrue);
      expect(scoped.active, hasLength(1));
      expect(scoped.active.first.count, 1);
    });

    test('过期告警不再展示', () {
      final start = DateTime(2026, 9, 23, 10);
      center.record(
        module: LogModule.db,
        eventType: 'db_write_failed',
        message: 'a',
        at: start,
      );
      // 直接读取 active 会用「现在」判断窗口，所以这里用很短的窗口验证。
      final shortCenter = DiagnosticAlertCenter(window: Duration.zero);
      shortCenter.record(
        module: LogModule.db,
        eventType: 'db_write_failed',
        message: 'a',
        at: start,
      );
      expect(shortCenter.active, isEmpty);
    });

    test('ERROR 告警可标记为错误级别并支持解决', () {
      center.record(
        module: LogModule.http,
        eventType: 'network_failed',
        message: 'SocketException',
      );
      expect(center.active.first.isError, isTrue);
      center.resolve(center.active.first.key);
      expect(center.active, isEmpty);
    });

    test('clear 清空全部告警', () {
      center.record(
        module: LogModule.http,
        eventType: 'network_failed',
        message: 'a',
      );
      center.clear();
      expect(center.active, isEmpty);
    });
  });

  group('网络失败判定', () {
    test('真机断网的实际文案必须被认出来', () {
      // SocketException 在向上传递时被 replaceFirst('Exception: ', '') 截断，
      // 真机上看到的就是这个形态（已在模拟器上实测）。
      expect(
        looksLikeNetworkFailure(
          "SocketFailed host lookup: 'ids.njust.edu.cn' "
          '(OS Error: No address associated with hostname, errno = 7)',
        ),
        isTrue,
      );
    });

    test('未截断的异常类名同样认得出', () {
      expect(
        looksLikeNetworkFailure('SocketException: Connection refused'),
        isTrue,
      );
      expect(looksLikeNetworkFailure('TimeoutException after 0:00:05'), isTrue);
      expect(looksLikeNetworkFailure('HandshakeException: 证书校验失败'), isTrue);
      expect(looksLikeNetworkFailure('XMLHttpRequest error.'), isTrue);
    });

    test('内容类问题不应被误判成网络问题', () {
      expect(looksLikeNetworkFailure('页面可能已改版：HTTP 200'), isFalse);
      expect(looksLikeNetworkFailure('会话已失效，请重新登录'), isFalse);
      expect(looksLikeNetworkFailure('解析失败：找不到 #kbtable'), isFalse);
    });
  });
}
