import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/network_retry.dart';

/// 用户遇到的那条原始错误。
const _closedBeforeHeader =
    'HttpConnection closed before full header was received, '
    'uri = https://ids.njust.edu.cn/authserver/login'
    '?service=https%3A%2F%2Fehall2.njust.edu.cn%2Flogin';

void main() {
  group('瞬时错误判定', () {
    test('响应头没读完就断 → 值得重试', () {
      expect(isTransientNetworkError(HttpException(_closedBeforeHeader)), isTrue);
      expect(isTransientNetworkError(Exception(_closedBeforeHeader)), isTrue);
    });

    test('Socket / 超时 / 握手 / DNS → 值得重试', () {
      expect(
        isTransientNetworkError(
          const SocketException('Failed host lookup: ids.njust.edu.cn'),
        ),
        isTrue,
      );
      expect(
        isTransientNetworkError(TimeoutException('连接超时', const Duration(seconds: 20))),
        isTrue,
      );
      expect(
        isTransientNetworkError(
          const HandshakeException('Handshake error in client'),
        ),
        isTrue,
      );
      expect(
        isTransientNetworkError(Exception('Connection reset by peer')),
        isTrue,
      );
      expect(
        isTransientNetworkError(Exception('XMLHttpRequest error')),
        isTrue,
      );
    });

    test('业务类失败不重试（避免重复提交登录）', () {
      expect(isTransientNetworkError(Exception('用户名或密码错误')), isFalse);
      expect(isTransientNetworkError(Exception('统一身份认证需要验证码')), isFalse);
      expect(isTransientNetworkError(Exception('会话已失效，请重新登录')), isFalse);
    });
  });

  group('静默重试执行器', () {
    test('第一次就成功：不重试', () async {
      var calls = 0;
      final value = await runWithNetworkRetry(() async {
        calls++;
        return 'ok';
      });
      expect(value, 'ok');
      expect(calls, 1);
    });

    test('抖一下：第二次成功后返回', () async {
      var calls = 0;
      final retried = <int>[];
      final value = await runWithNetworkRetry(
        () async {
          calls++;
          if (calls == 1) throw HttpException(_closedBeforeHeader);
          return 'ok';
        },
        delays: const [Duration.zero, Duration.zero],
        onRetry: (error, attempt, delay) => retried.add(attempt),
      );
      expect(value, 'ok');
      expect(calls, 2);
      expect(retried, [1]);
    });

    test('一直抖：最多 attempts 次', () async {
      var calls = 0;
      await expectLater(
        runWithNetworkRetry(
          () async {
            calls++;
            throw HttpException(_closedBeforeHeader);
          },
          attempts: 3,
          delays: const [Duration.zero, Duration.zero],
        ),
        throwsA(isA<HttpException>()),
      );
      expect(calls, 3);
    });

    test('重试耗尽后抛出的是原始异常（不改写）', () async {
      Object? thrown;
      try {
        await runWithNetworkRetry(
          () async => throw HttpException(_closedBeforeHeader),
          delays: const [Duration.zero, Duration.zero],
        );
      } catch (error) {
        thrown = error;
      }
      expect(thrown, isA<HttpException>());
      expect(thrown.toString(), contains('HttpConnection closed'));
      expect(thrown.toString(), contains('uri ='));
    });

    test('确定性失败一次就够，不重试', () async {
      var calls = 0;
      await expectLater(
        runWithNetworkRetry(
          () async {
            calls++;
            throw Exception('用户名或密码错误');
          },
          delays: const [Duration.zero, Duration.zero],
        ),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('用户名或密码错误'),
          ),
        ),
      );
      expect(calls, 1);
    });
  });
}
