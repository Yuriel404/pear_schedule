import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/yff_energy_service.dart';

http.Response jsonResponse(Object? payload, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(payload)), status);

http.Response textResponse(String body, {int status = 400}) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'text/plain; charset=utf-8'},
);

Map<String, Object?> homePayload({double balance = 135.15}) => {
  'ownerId': '2025082718534717504731569770498',
  'userNo': '0010009',
  'userName': '10103',
  'isTogether': false,
  'roomList': [
    {
      'ownerDtsId': '2025082718534717504731570982913',
      'roomNo': '10-103',
      'balance': balance,
      'yestodayPowerUse': 3.5,
      'statusName': '正常',
      'openOrClose': '合闸',
      'online': true,
      'meterSN': '825051501176',
    },
  ],
};

void main() {
  group('Login', () {
    test('只传宿舍号与 ip，返回令牌', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse({'token': 'abc.def.ghi', 'username': '10103'});
        }),
      );

      final token = await service.login('10103');
      expect(token, 'abc.def.ghi');
      expect(captured.url.toString(), 'https://yff.njust.edu.cn/api/Main/Login');
      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['userName'], '10103');
      expect(body['ip'], 'https://yff.njust.edu.cn');
      // 无密码字段：江阴只凭宿舍号登录。
      expect(body.containsKey('password'), isFalse);
    });

    test('「未查询到宿舍」映射为房号不存在', () async {
      final service = YffEnergyService(
        client: MockClient((_) async => textResponse('未查询到宿舍')),
      );
      await expectLater(
        service.login('99999'),
        throwsA(isA<YffRoomNotFoundException>()),
      );
    });

    test('其它 400 提示格式', () async {
      final service = YffEnergyService(
        client: MockClient((_) async => textResponse('bad request')),
      );
      await expectLater(
        service.login('abc'),
        throwsA(
          isA<YffEnergyException>().having(
            (error) => error.message,
            'message',
            '宿舍号格式不对，请按提示重新填写',
          ),
        ),
      );
    });
  });

  group('GetHomeData', () {
    test('带 Bearer 头并解析房间', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse(homePayload());
        }),
      );

      final room = await service.fetchRoom('tok', '10103');
      expect(room.roomNo, '10-103');
      expect(room.balance, 135.15);
      expect(captured.headers['Authorization'], 'Bearer tok');
      expect(captured.url.queryParameters['ip'], 'https://yff.njust.edu.cn');
    });

    test('401 映射为会话失效', () async {
      final service = YffEnergyService(
        client: MockClient((_) async => http.Response('', 401)),
      );
      await expectLater(
        service.fetchRoom('bad', '10103'),
        throwsA(isA<YffUnauthorizedException>()),
      );
    });

    test('500 提示稍后重试', () async {
      final service = YffEnergyService(
        client: MockClient((_) async => jsonResponse({'status': 500}, status: 400)),
      );
      await expectLater(
        service.fetchRoom('tok', '10103'),
        throwsA(
          isA<YffEnergyException>().having(
            (error) => error.message,
            'message',
            '查询失败，请稍后重试',
          ),
        ),
      );
    });
  });

  group('GetEnergyData', () {
    test('月用能传 type=2 与年份', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse({
            'roomNo': '10-103',
            'energyDate': '2026年',
            'totalPower': 2246.21,
            'energyList': [
              {'time': '01', 'powerUse': 325.27},
            ],
          });
        }),
      );

      final series = await service.fetchMonthly('tok', 'oid', '2026');
      expect(series.total, 2246.21);
      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['type'], 2);
      expect(body['energyDate'], '2026');
      expect(body['ownerDtsId'], 'oid');
    });

    test('日曲线传 type=1 与年月', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse({
            'roomNo': '10-103',
            'energyDate': '2026年11月',
            'totalPower': 108.74,
            'energyList': [
              {'time': '01', 'powerUse': 6.31},
            ],
          });
        }),
      );

      await service.fetchDaily('tok', 'oid', '2026-11');
      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['type'], 1);
      expect(body['energyDate'], '2026-11');
    });
  });

  group('GetSaleRecord', () {
    test('分页参数完整，负数金额保留', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return jsonResponse({
            'rows': [
              {
                'orderType': 1,
                'orderTime': '2026-10-30 12:05:11',
                'money': 200,
                'buyType': '微信',
                'remark': null,
              },
              {
                'orderType': 1,
                'orderTime': '2026-08-17 12:46:08',
                'money': -172,
                'buyType': '电费退补',
                'remark': '',
              },
            ],
            'totalCount': 2,
          });
        }),
      );

      final records = await service.fetchRecords(
        'tok',
        from: '2025-11-01',
        to: '2026-11-24',
      );
      expect(records.length, 2);
      expect(records.last.money, -172);

      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['startTime'], '2025-11-01');
      expect(body['endTime'], '2026-11-24');
      expect(body['orderType'], isA<int>());
      expect(body['pageSize'], 50);
    });

    test('rows 不是列表时返回空', () async {
      final service = YffEnergyService(
        client: MockClient((_) async => jsonResponse({'rows': null})),
      );
      final records = await service.fetchRecords(
        'tok',
        from: '2025-11-01',
        to: '2026-11-24',
      );
      expect(records, isEmpty);
    });
  });

  group('SubmitOrder', () {
    const payUrl =
        'https://enjoy.abchina.com/jf-open/payment/confirm/?from=yff.njust.edu.cn/bill';

    test('提交金额并取回裸链接', () async {
      late http.Request captured;
      final service = YffEnergyService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            payUrl,
            200,
            headers: {'content-type': 'text/plain; charset=utf-8'},
          );
        }),
      );

      final url = await service.submitOrder(
        'tok',
        ownerDtsId: 'oid',
        roomNo: '01101',
        amount: 0.01,
      );
      expect(url, payUrl);
      final body = jsonDecode(captured.body) as Map<String, Object?>;
      expect(body['orderAmount'], 0.01);
      expect(body['roomNo'], '01101');
      expect(body['ownerDtsId'], 'oid');
    });

    test('JSON 字符串与对象两种包装都能取', () async {
      // 三种返回形态：带引号的 JSON 字符串、包在 data 里、包在 url 里。
      final responses = <http.Response>[
        http.Response.bytes(
          utf8.encode(jsonEncode(payUrl)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
        jsonResponse({'data': payUrl}),
        jsonResponse({'url': payUrl}),
      ];
      for (final response in responses) {
        final service = YffEnergyService(
          client: MockClient((_) async => response),
        );
        final url = await service.submitOrder(
          'tok',
          ownerDtsId: 'oid',
          roomNo: '01101',
          amount: 1,
        );
        expect(url, payUrl, reason: response.body);
      }
    });

    test('返回内容不是链接时报错', () async {
      final service = YffEnergyService(
        client: MockClient(
          (_) async => http.Response(
            '未开通在线支付',
            200,
            headers: {'content-type': 'text/plain; charset=utf-8'},
          ),
        ),
      );
      await expectLater(
        service.submitOrder('tok', ownerDtsId: 'oid', roomNo: '01101', amount: 1),
        throwsA(
          isA<YffEnergyException>().having(
            (error) => error.message,
            'message',
            '生成付款链接失败，请稍后重试',
          ),
        ),
      );
    });
  });
}
