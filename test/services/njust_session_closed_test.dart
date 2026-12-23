import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/services/njust_session.dart';
import 'package:njust_schedule/services/session_exception.dart';

/// 守的是并发换会话时的那条竞态：一个请求判定会话失效并把会话 close 掉，
/// 另一个还在排队的请求拿到同一个实例。底层会抛 `StateError: Client is closed`
/// （dart:io 原文是 "Client is closed"），它不是可恢复的会话问题，
/// 会原样冒到界面上，用户看到的就是 `Bad state: Client is closed`。
void main() {
  group('会话关闭后的请求', () {
    test('关闭标记与 close 幂等', () {
      final session = NjustSession();
      expect(session.isClosed, isFalse);
      session.close();
      expect(session.isClosed, isTrue);
      // 重复 close 不应抛（多条清理路径可能都调一次）。
      session.close();
      expect(session.isClosed, isTrue);
    });

    test('关闭后发请求抛会话失效，而不是 StateError', () async {
      final session = NjustSession();
      session.close();
      await expectLater(
        session.get(Uri.parse('https://example.invalid/')),
        throwsA(
          isA<SessionExpiredException>().having(
            (error) => error.message,
            'message',
            contains('会话已失效'),
          ),
        ),
      );
    });

    test('默认优雅关闭，不强制切断仍在读取正文的连接', () async {
      final probe = _CloseProbe();
      final session = NjustSession(client: probe);

      session.close();

      expect(probe.force, isFalse);
    });
  });
}

class _CloseProbe implements HttpClient {
  bool? force;

  @override
  void close({bool force = false}) {
    this.force = force;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
