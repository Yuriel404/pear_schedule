import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/exam_info_key.g.dart';
import 'package:njust_schedule/services/exam_info_key_codec.dart';
import 'package:njust_schedule/services/exam_info_service.dart';

void main() {
  group('考试信息服务密钥编解码', () {
    const plain =
        '9d36926d55131029e9f8aa61e53f96fdc5a89d61df418b5a797934a0d7ef15c6';

    test('编码后可无损还原', () {
      final encoded = encodeExamInfoKey(plain);
      expect(encoded, isNotEmpty);
      expect(encoded.length, plain.length * 2);
      expect(decodeExamInfoKey(encoded), plain);
    });

    test('密文不包含明文片段', () {
      final encoded = encodeExamInfoKey(plain);
      expect(encoded.contains(plain.substring(0, 16)), isFalse);
      expect(encoded.toLowerCase(), isNot(contains('9d3692')));
    });

    test('同一明文编码结果稳定', () {
      expect(encodeExamInfoKey(plain), encodeExamInfoKey(plain));
    });

    test('空输入与非法输入返回空串', () {
      expect(encodeExamInfoKey(''), '');
      expect(decodeExamInfoKey(''), '');
      expect(decodeExamInfoKey('   '), '');
      expect(decodeExamInfoKey('abc'), '');
      expect(decodeExamInfoKey('zz11'), '');
    });

    test('中文与符号也能还原', () {
      const text = '密钥-测试_2026';
      expect(decodeExamInfoKey(encodeExamInfoKey(text)), text);
    });

    test('写入源码的混淆密钥可直接解码，App 不再依赖构建期注入', () {
      final decoded = decodeExamInfoKey(kEncodedExamInfoKey);
      expect(decoded, isNotEmpty);
      expect(const ExamInfoService().isConfigured, isTrue);
    });
  });

  group('课程名归一化', () {
    test('全角罗马数字转 ASCII', () {
      expect(
        ExamSeatHit.normalizeCourseName('高等工程数学Ⅰ'),
        ExamSeatHit.normalizeCourseName('高等工程数学I'),
      );
      expect(ExamSeatHit.normalizeCourseName('大学物理Ⅱ'), '大学物理II');
    });

    test('去空白与括号并转大写', () {
      expect(ExamSeatHit.normalizeCourseName(' 高等 工程 数学 i '), '高等工程数学I');
      expect(ExamSeatHit.normalizeCourseName('英语（一）'), '英语一');
    });
  });

  group('座位记录与考试条目匹配', () {
    ExamSeatHit hit({String course = '高等工程数学Ⅰ', String date = '2026-12-13'}) {
      return ExamSeatHit(
        course: course,
        examDate: date,
        examStart: '08:25',
        location: '第 I 教学楼',
        roomNo: '第3考场',
        room: 'I-206',
        seat: '31',
        name: '示例',
      );
    }

    test('全角与半角罗马数字视为同一门课', () {
      expect(
        hit().matches(
          date: '2026-12-13',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等工程数学I'),
        ),
        isTrue,
      );
    });

    test('日期不一致时不匹配', () {
      expect(
        hit().matches(
          date: '2026-12-14',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等工程数学I'),
        ),
        isFalse,
      );
    });

    test('日期缺失时不匹配', () {
      expect(
        hit().matches(
          date: '',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等工程数学I'),
        ),
        isFalse,
      );
    });

    test('课程名不同时不匹配', () {
      expect(
        hit().matches(
          date: '2026-12-13',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等动力学'),
        ),
        isFalse,
      );
    });

    test('一侧包含另一侧时按较长的一侧匹配', () {
      expect(
        hit(course: '高等工程数学Ⅰ（学术型）').matches(
          date: '2026-12-13',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等工程数学I'),
        ),
        isTrue,
      );
    });

    test('过短的包含关系不匹配', () {
      expect(
        hit(course: '数学').matches(
          date: '2026-12-13',
          normalizedCourse: ExamSeatHit.normalizeCourseName('高等数学分析'),
        ),
        isFalse,
      );
    });
  });

  group('座位记录的时间文本', () {
    ExamSeatHit hit({String start = '16:00', String end = '18:00'}) =>
        ExamSeatHit(
          course: '综合英语',
          examDate: '2026-12-27',
          examStart: start,
          examEnd: end,
          location: '第 I 教学楼',
          roomNo: '第8考场',
          room: 'I-106',
          seat: '32',
          name: '张三',
        );

    test('起止时刻齐全时拼成 YYYY-MM-DD HH:MM~HH:MM', () {
      expect(hit().examTimeText, '2026-12-27 16:00~18:00');
    });

    test('缺结束时刻时只拼开始时刻', () {
      expect(hit(end: '').examTimeText, '2026-12-27 16:00');
    });

    test('缺开始时刻时只留日期', () {
      expect(hit(start: '').examTimeText, '2026-12-27');
    });
  });

  group('请求签名与解析', () {
    test('按约定生成 HMAC-SHA256 签名、解析命中并缓存结果', () async {
      const secret = 'test-exam-info-secret';
      var requests = 0;
      late http.Request captured;
      final client = MockClient((request) async {
        requests++;
        captured = request;
        String header(String name) => request.headers.entries
            .firstWhere(
              (entry) => entry.key.toLowerCase() == name.toLowerCase(),
              orElse: () => MapEntry(name, ''),
            )
            .value;
        final timestamp = header('X-Timestamp');
        final nonce = header('X-Nonce');
        final canonical = <String>[
          'GET',
          '/api/v1/seat',
          request.url.query,
          timestamp,
          nonce,
        ].join('\n');
        final expected = Hmac(
          sha256,
          utf8.encode(secret),
        ).convert(utf8.encode(canonical)).toString();
        expect(header('X-Key-Id'), 'app');
        expect(header('X-Signature'), expected);
        return http.Response(
          jsonEncode({
            'count': 1,
            'hits': [
              {
                'course': '高等工程数学Ⅰ',
                'exam_date': '2026-12-13',
                'exam_start': '08:25',
                'location': '第 I 教学楼',
                'room_no': '第3考场',
                'room': 'I-206',
                'seat': '31',
                'name': '张三',
                'notice_id': 'n1',
                'notice_url': 'https://gs.njust.edu.cn/n1',
                'source_url': 'https://gs.njust.edu.cn/n1/checkin.xlsx',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final service = ExamInfoService(client: client, secret: secret);
      final hits = await service.fetchSeats('sid-test-hmac-1');
      expect(hits, hasLength(1));
      expect(hits!.single.course, '高等工程数学Ⅰ');
      expect(hits.single.seat, '31');
      expect(hits.single.noticeUrl, 'https://gs.njust.edu.cn/n1');
      expect(captured.url.path, '/api/v1/seat');
      expect(captured.url.queryParameters['sid'], 'sid-test-hmac-1');
      expect(hits.single.examTimeText, '2026-12-13 08:25');

      // 5 分钟缓存生效：同一学号再次查询不再发请求。
      await service.fetchSeats('sid-test-hmac-1');
      expect(requests, 1);
    });

    test('服务端非 200 时返回 null，不向上抛异常', () async {
      final client = MockClient((_) async => http.Response('nope', 503));
      final service = ExamInfoService(client: client, secret: 'secret');
      expect(await service.fetchSeats('sid-test-hmac-503'), isNull);
    });

    test('未配置密钥时不发请求', () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      });
      final service = ExamInfoService(client: client, secret: '');
      expect(service.isConfigured, isFalse);
      expect(await service.fetchSeats('sid-test-nokey'), isNull);
      expect(requests, 0);
    });
  });
}
