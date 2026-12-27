import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/remote_content_service.dart';
import 'package:njust_schedule/services/server_clock.dart';

/// 用真实 UTF-8 字节构造响应，避免 http.Response 默认的 latin1 编码干扰中文。
http.Response jsonResponse(Object? payload, {int status = 200}) {
  return http.Response.bytes(utf8.encode(jsonEncode(payload)), status);
}

void main() {
  group('服务器时间校准', () {
    /// 设备时间固定在 12:00，响应的 `Date` 决定偏差。
    ServerClock clock() =>
        ServerClock(localNow: () => DateTime.utc(2026, 10, 15, 12));

    RemoteContentService service(ServerClock clock, http.Response response) =>
        RemoteContentService(
          client: MockClient((request) async => response),
          clock: clock,
        );

    test('成功响应会把 Date 交给校准器', () async {
      final c = clock();
      final update = await service(
        c,
        http.Response.bytes(
          utf8.encode(jsonEncode({'version': '1.1.9'})),
          200,
          headers: {'date': 'Thu, 15 Oct 2026 12:30:00 GMT'},
        ),
      ).fetchUpdate();
      expect(update, isNotNull);
      expect(c.hasSynced, isTrue);
      expect(c.offset, const Duration(minutes: 30));
    });

    test('失败响应（404）同样参与校准：Date 来自同一台服务器', () async {
      final c = clock();
      expect(
        await service(
          c,
          http.Response(
            'nope',
            404,
            headers: {'date': 'Thu, 15 Oct 2026 13:00:00 GMT'},
          ),
        ).fetchUpdate(),
        isNull,
      );
      expect(c.offset, const Duration(hours: 1));
    });

    test('Age 头一起交给校准器', () async {
      final c = clock();
      await service(
        c,
        http.Response(
          '{}',
          200,
          headers: {'date': 'Thu, 15 Oct 2026 12:20:00 GMT', 'age': '600'},
        ),
      ).fetchNotices();
      expect(c.offset, const Duration(minutes: 30));
    });

    test('没有 Date 头时静默跳过，不影响调用方', () async {
      final c = clock();
      expect(
        await service(c, http.Response('{}', 200)).fetchNotices(),
        isEmpty,
      );
      expect(c.hasSynced, isFalse);
      expect(c.offset, Duration.zero);
    });

    test('不传 clock 时行为与从前一致', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse({
            'items': [
              {'title': 'A'},
            ],
          }),
        ),
      );
      expect(await service.fetchNotices(), hasLength(1));
    });
  });

  group('更新信息拉取', () {
    test('正常返回时解析出字段', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async =>
              jsonResponse({'version': '1.1.6', 'notes': '修复课表解析'}),
        ),
      );
      final update = await service.fetchUpdate();
      expect(update, isNotNull);
      expect(update!.version, '1.1.6');
      expect(update.notes, '修复课表解析');
    });

    test('请求的是 package_info.json', () async {
      late Uri requested;
      final service = RemoteContentService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse({'version': '1.0'});
        }),
      );
      await service.fetchUpdate();
      expect(requested.path, endsWith('package_info.json'));
    });

    test('非 200 → null，不抛异常', () async {
      for (final status in [301, 404, 500, 502]) {
        final service = RemoteContentService(
          client: MockClient((request) async => http.Response('nope', status)),
        );
        expect(await service.fetchUpdate(), isNull, reason: 'HTTP $status');
      }
    });

    test('响应为空 → null', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => http.Response.bytes(const [], 200),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('返回 HTML（网关插页 / 被劫持）→ null', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async =>
              http.Response('<html><body>502</body></html>', 200),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('JSON 结构不对（不是对象）→ null', () async {
      final service = RemoteContentService(
        client: MockClient((request) async => jsonResponse(['1.1.6'])),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('网络异常 → null，不上抛', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => throw http.ClientException('boom'),
        ),
      );
      expect(await service.fetchUpdate(), isNull);
    });

    test('超时 → null，不上抛', () async {
      final service = RemoteContentService(
        client: MockClient((request) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return jsonResponse({'version': '1.1.6'});
        }),
        timeout: const Duration(milliseconds: 20),
      );
      expect(await service.fetchUpdate(), isNull);
    });
  });

  group('公告拉取', () {
    test('正常返回时解析出列表', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse({
            'items': [
              {'id': 'n-1', 'title': '选课提醒', 'body': '明天开始选课'},
            ],
          }),
        ),
      );
      final notices = await service.fetchNotices();
      expect(notices, hasLength(1));
      expect(notices.single.title, '选课提醒');
    });

    test('请求的是 notice.json', () async {
      late Uri requested;
      final service = RemoteContentService(
        client: MockClient((request) async {
          requested = request.url;
          return jsonResponse({'items': <Object?>[]});
        }),
      );
      await service.fetchNotices();
      expect(requested.path, endsWith('notice.json'));
    });

    test('各类失败一律返回空列表', () async {
      final failures = <RemoteContentService>[
        RemoteContentService(
          client: MockClient((request) async => http.Response('nope', 404)),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => http.Response.bytes(const [], 200),
          ),
        ),
        RemoteContentService(
          client: MockClient((request) async => http.Response('not json', 200)),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => throw http.ClientException('boom'),
          ),
        ),
        RemoteContentService(
          client: MockClient((request) async => jsonResponse({'items': 'x'})),
        ),
      ];
      for (final service in failures) {
        expect(await service.fetchNotices(), isEmpty);
      }
    });
  });

  group('两个接口互相独立', () {
    test('更新接口挂了不影响公告接口', () async {
      final service = RemoteContentService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('package_info.json')) {
            return http.Response('nope', 500);
          }
          return jsonResponse({
            'items': [
              {'title': '公告照常'},
            ],
          });
        }),
      );
      expect(await service.fetchUpdate(), isNull);
      expect((await service.fetchNotices()).single.title, '公告照常');
    });
  });

  group('智慧理工教学周历', () {
    ServerClock fixedClock() =>
        ServerClock(localNow: () => DateTime(2026, 12, 18, 12));

    Map<String, Object?> payload(
      String qsrq, {
      String term = '2026-2027-1',
      Object code = 10000,
      String qszc = '1',
    }) {
      return {
        'code': code,
        'message': code == 10000 ? 'ok' : 'error',
        'result': {
          'data': [
            {'XNXQH': term, 'QSRQ': qsrq, 'QSZC': qszc, 'JSZC': '21'},
          ],
        },
      };
    }

    test('POST JSON 请求 XNXQH，并解析已发布的周一日期', () async {
      late http.Request captured;
      final service = RemoteContentService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse(payload('2026-08-24'));
        }),
        clock: fixedClock(),
      );
      final date = await service.fetchTeachingWeekStartDate(' 2026-2027-1 ');
      expect(date, DateTime(2026, 8, 24));
      expect(captured.method, 'POST');
      expect(captured.url.path, contains('/cus/open_api/customizationnew/'));
      expect(captured.headers['Content-Type'], 'application/json');
      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['XNXQH'], '2026-2027-1');
      expect(body['page'], 1);
      expect(body['per_page'], 10);
      expect(body['order'], {'QSRQ': 'desc'});
    });

    test('研究生秋学期 / 春学期先归一成 -1 / -2 再作为 XNXQH 请求', () async {
      final cases = {
        '2026-2027秋学期': ('2026-2027-1', '2026-08-24'),
        '2025-2026春学期': ('2025-2026-2', '2026-02-23'),
      };
      for (final entry in cases.entries) {
        late http.Request captured;
        final service = RemoteContentService(
          client: MockClient((request) async {
            captured = request;
            return jsonResponse(payload(entry.value.$2, term: entry.value.$1));
          }),
          clock: fixedClock(),
        );
        final date = await service.fetchTeachingWeekStartDate(entry.key);
        expect(date, isNotNull);
        final body = jsonDecode(captured.body) as Map<String, Object?>;
        expect(body['XNXQH'], entry.value.$1);
      }
    });

    test('业务码不是 10000、结构不对、HTML、网络异常一律 null 不抛', () async {
      final cases = <RemoteContentService>[
        RemoteContentService(
          client: MockClient(
            (request) async => jsonResponse(payload('2026-08-24', code: 99999)),
          ),
          clock: fixedClock(),
        ),
        RemoteContentService(
          client: MockClient((request) async => jsonResponse({'code': 20013})),
          clock: fixedClock(),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => http.Response('<html>error</html>', 200),
          ),
          clock: fixedClock(),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => http.Response.bytes(const [], 200),
          ),
          clock: fixedClock(),
        ),
        RemoteContentService(
          client: MockClient(
            (request) async => throw http.ClientException('boom'),
          ),
          clock: fixedClock(),
        ),
      ];
      for (final service in cases) {
        expect(await service.fetchTeachingWeekStartDate('2026-2027-1'), isNull);
      }
    });

    test('忽略未发布的未来行（预填数据不可信）', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse(payload('2027-03-01')),
        ),
        clock: fixedClock(),
      );
      expect(await service.fetchTeachingWeekStartDate('2026-2027-2'), isNull);
    });

    test('忽略非周一、起始周次不是 1、学期不匹配的行', () async {
      final badRows = <Map<String, Object?>>[
        payload('2026-08-25'), // 周二
        payload('2026-08-24', qszc: '2'),
        payload('2026-08-24', term: '2025-2026-1'),
      ];
      for (final row in badRows) {
        final service = RemoteContentService(
          client: MockClient((request) async => jsonResponse(row)),
          clock: fixedClock(),
        );
        expect(await service.fetchTeachingWeekStartDate('2026-2027-1'), isNull);
      }
    });

    test('同一学期出现两个矛盾的可信日期时 fail-closed 返回 null', () async {
      final service = RemoteContentService(
        client: MockClient(
          (request) async => jsonResponse({
            'code': 10000,
            'result': {
              'data': [
                {'XNXQH': '2026-2027-1', 'QSRQ': '2026-08-24', 'QSZC': '1'},
                {'XNXQH': '2026-2027-1', 'QSRQ': '2026-08-31', 'QSZC': '1'},
              ],
            },
          }),
        ),
        clock: fixedClock(),
      );
      expect(await service.fetchTeachingWeekStartDate('2026-2027-1'), isNull);
    });

    test('空学期不发请求直接返回 null', () async {
      var requests = 0;
      final service = RemoteContentService(
        client: MockClient((request) async {
          requests++;
          return jsonResponse(payload('2026-08-24'));
        }),
        clock: fixedClock(),
      );
      expect(await service.fetchTeachingWeekStartDate('  '), isNull);
      expect(requests, 0);
    });
  });
}
