import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_notice.dart';

void main() {
  group('更新信息解析', () {
    test('正常字段', () {
      final update = RemoteUpdate.tryParse({
        'version': '1.1.6-10107',
        'notes': '修复课表解析',
        'url': 'https://m.njust.store',
      });
      expect(update, isNotNull);
      expect(update!.version, '1.1.6-10107');
      expect(update.notes, '修复课表解析');
      expect(update.url, 'https://m.njust.store');
      expect(update.force, isFalse);
    });

    test('兼容 changelog / content 作为更新内容', () {
      expect(
        RemoteUpdate.tryParse({'version': '1.2', 'changelog': 'a'})!.notes,
        'a',
      );
      expect(
        RemoteUpdate.tryParse({'version': '1.2', 'content': 'b'})!.notes,
        'b',
      );
      expect(RemoteUpdate.tryParse({'version': '1.2'})!.notes, isEmpty);
    });

    test('force / mandatory 都算强制更新', () {
      expect(
        RemoteUpdate.tryParse({'version': '1.2', 'force': true})!.force,
        isTrue,
      );
      expect(
        RemoteUpdate.tryParse({'version': '1.2', 'mandatory': true})!.force,
        isTrue,
      );
    });

    test('缺 version 或 version 不是版本号 → null', () {
      expect(RemoteUpdate.tryParse({'notes': 'x'}), isNull);
      expect(RemoteUpdate.tryParse({'version': ''}), isNull);
      expect(RemoteUpdate.tryParse({'version': '   '}), isNull);
      expect(RemoteUpdate.tryParse({'version': '最新版'}), isNull);
      expect(RemoteUpdate.tryParse({'version': '<html>'}), isNull);
    });

    test('非对象 → null', () {
      expect(RemoteUpdate.tryParse(null), isNull);
      expect(RemoteUpdate.tryParse('1.2.3'), isNull);
      expect(RemoteUpdate.tryParse(<Object?>[]), isNull);
    });

    test('version 是数字也能解析', () {
      final update = RemoteUpdate.tryParse({'version': 1});
      expect(update, isNotNull);
      expect(update!.version, '1');
    });
  });

  group('公告解析', () {
    test('正常字段', () {
      final notice = RemoteNotice.tryParse({
        'id': 'n-1',
        'title': '选课提醒',
        'body': '明天开始选课',
        'url': 'https://m.njust.store/n/n-1',
        'level': 'warning',
      });
      expect(notice, isNotNull);
      expect(notice!.id, 'n-1');
      expect(notice.title, '选课提醒');
      expect(notice.body, '明天开始选课');
      expect(notice.url, 'https://m.njust.store/n/n-1');
      expect(notice.warning, isTrue);
    });

    test('缺 id 时用标题兜底，保证去重仍有效', () {
      expect(RemoteNotice.tryParse({'title': '停服维护'})!.id, '停服维护');
    });

    test('缺标题 → null（无法展示也没有意义）', () {
      expect(RemoteNotice.tryParse({'id': 'n-1', 'body': 'x'}), isNull);
      expect(RemoteNotice.tryParse({'title': '   '}), isNull);
      expect(RemoteNotice.tryParse('不是对象'), isNull);
    });

    test('列表：兼容 items / notices / data 与裸数组', () {
      final item = {'title': 'A'};
      expect(
        RemoteNotice.tryParseList({
          'items': [item],
        }),
        hasLength(1),
      );
      expect(
        RemoteNotice.tryParseList({
          'notices': [item],
        }),
        hasLength(1),
      );
      expect(
        RemoteNotice.tryParseList({
          'data': [item],
        }),
        hasLength(1),
      );
      expect(RemoteNotice.tryParseList([item]), hasLength(1));
    });

    test('列表：坏条目只跳过它自己', () {
      final notices = RemoteNotice.tryParseList({
        'items': [
          {'title': '好的'},
          {'nope': 1},
          '这也不是对象',
          {'title': '也是好的'},
        ],
      });
      expect(notices.map((notice) => notice.title), ['好的', '也是好的']);
    });

    test('列表：结构完全不对时返回空列表，而不是抛异常', () {
      expect(RemoteNotice.tryParseList(null), isEmpty);
      expect(RemoteNotice.tryParseList('<html></html>'), isEmpty);
      expect(RemoteNotice.tryParseList({'items': 'not-a-list'}), isEmpty);
      expect(RemoteNotice.tryParseList(const <Object?>[]), isEmpty);
    });

    test('真实 JSON 文本能走通', () {
      final raw = jsonDecode('{"items":[{"title":"a","body":"b"}]}');
      expect(RemoteNotice.tryParseList(raw).single.body, 'b');
    });
  });

  group('公告的版本范围', () {
    RemoteNotice notice({String? min, String? max}) => RemoteNotice(
      id: 'n',
      title: 't',
      body: 'b',
      minVersion: min,
      maxVersion: max,
    );

    test('未写版本边界时对所有版本生效', () {
      expect(notice().appliesToVersion('1.1.7-10109'), isTrue);
      expect(notice().appliesToVersion('9.9.9'), isTrue);
      expect(notice().appliesToVersion(null), isTrue);
    });

    test('minVersion：低于它不展示，等于或高于则展示', () {
      final ranged = notice(min: '1.1.8');
      expect(ranged.appliesToVersion('1.1.7-10109'), isFalse);
      expect(ranged.appliesToVersion('1.1.8-10110'), isTrue);
      expect(ranged.appliesToVersion('1.2.0'), isTrue);
    });

    test('maxVersion：高于它不展示', () {
      final ranged = notice(max: '1.1.6');
      expect(ranged.appliesToVersion('1.1.7-10109'), isFalse);
      expect(ranged.appliesToVersion('1.1.6-10107'), isTrue);
      expect(ranged.appliesToVersion('1.1.5'), isTrue);
    });

    test('同时写 min 与 max 时构成区间', () {
      final ranged = notice(min: '1.1.7', max: '1.1.8');
      expect(ranged.appliesToVersion('1.1.6-10107'), isFalse);
      expect(ranged.appliesToVersion('1.1.7-10109'), isTrue);
      expect(ranged.appliesToVersion('1.1.8'), isTrue);
      expect(ranged.appliesToVersion('1.1.9'), isFalse);
    });

    test('本机构建号不参与比较（1.1.7-10109 按 1.1.7 比）', () {
      expect(notice(max: '1.1.7').appliesToVersion('1.1.7-10109'), isTrue);
      expect(notice(min: '1.1.7').appliesToVersion('1.1.7-10108'), isTrue);
    });

    test('本机版本带 v 前缀 / 加号构建号也能比', () {
      expect(notice(min: '1.1.8').appliesToVersion('v1.1.7'), isFalse);
      expect(notice(min: '1.1.7').appliesToVersion('v1.1.7+10109'), isTrue);
    });

    test('拿不到本机版本时一律展示', () {
      expect(notice(min: '9.9.9').appliesToVersion(null), isTrue);
      expect(notice(max: '1.0.0').appliesToVersion(''), isTrue);
    });
  });

  group('公告版本边界字段的解析', () {
    test('读取并去掉前导 v', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'minVersion': 'v1.1.8',
            'maxVersion': '1.2.0',
          })!;
      expect(notice.minVersion, '1.1.8');
      expect(notice.maxVersion, '1.2.0');
    });

    test('不像版本号的值当作没写（宁可不过滤）', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'minVersion': '最新版',
            'maxVersion': '',
          })!;
      expect(notice.minVersion, isNull);
      expect(notice.maxVersion, isNull);
      expect(notice.appliesToVersion('1.1.7'), isTrue);
    });
  });

  group('公告的投放时间窗', () {
    final start = DateTime(2026, 10, 20, 8);
    final end = DateTime(2026, 10, 27, 23, 59, 59);

    RemoteNotice notice({DateTime? startAt, DateTime? endAt}) => RemoteNotice(
      id: 'n',
      title: 't',
      body: 'b',
      startAt: startAt,
      endAt: endAt,
    );

    test('两头都没写时不影响展示（与旧行为一致）', () {
      expect(notice().isActiveAt(DateTime(2026, 1, 1)), isTrue);
      expect(notice().isActiveAt(DateTime(2099, 1, 1)), isTrue);
    });

    test('未到 startAt 不生效，到点当刻即生效', () {
      final timed = notice(startAt: start);
      expect(
        timed.isActiveAt(start.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(timed.isActiveAt(start), isTrue);
      expect(timed.isActiveAt(start.add(const Duration(days: 1))), isTrue);
    });

    test('过了 endAt 自动下线，endAt 当刻仍生效', () {
      final timed = notice(endAt: end);
      expect(timed.isActiveAt(end), isTrue);
      expect(
        timed.isActiveAt(end.add(const Duration(seconds: 1))),
        isFalse,
      );
    });

    test('同时写两头时构成区间', () {
      final timed = notice(startAt: start, endAt: end);
      expect(
        timed.isActiveAt(start.subtract(const Duration(days: 1))),
        isFalse,
      );
      expect(timed.isActiveAt(start), isTrue);
      expect(timed.isActiveAt(end), isTrue);
      expect(timed.isActiveAt(end.add(const Duration(days: 1))), isFalse);
    });

    test('只写一头时另一头不限', () {
      expect(notice(startAt: start).isActiveAt(DateTime(2099, 1, 1)), isTrue);
      expect(notice(endAt: end).isActiveAt(DateTime(2026, 1, 1)), isTrue);
    });
  });

  group('公告时间边界字段的解析', () {
    test('读取带时区偏移与 UTC 的 ISO-8601', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'startAt': '2026-10-20T08:00:00+08:00',
            'endAt': '2026-10-27T00:00:00Z',
          })!;
      // 带偏移的边界按绝对时刻比较：北京时间 10-20 08:00 等于 UTC 10-20 00:00。
      expect(notice.startAt, DateTime.utc(2026, 10, 20));
      expect(notice.endAt, DateTime.utc(2026, 10, 27));
      expect(notice.isActiveAt(DateTime.utc(2026, 10, 19, 23, 59)), isFalse);
      expect(notice.isActiveAt(DateTime.utc(2026, 10, 20)), isTrue);
    });

    test('不带时区时按设备本地时间解释', () {
      final notice =
          RemoteNotice.tryParse({'title': 'T', 'startAt': '2026-10-20 08:00'})!;
      expect(notice.startAt, DateTime(2026, 10, 20, 8));
    });

    test('解析不出的值当作没写（宁可不过滤）', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'startAt': '待定',
            'endAt': '',
          })!;
      expect(notice.startAt, isNull);
      expect(notice.endAt, isNull);
      expect(notice.isActiveAt(DateTime(2026, 1, 1)), isTrue);
    });

    test('数字时间戳与其它类型当作没写', () {
      final notice =
          RemoteNotice.tryParse({'title': 'T', 'startAt': 1760000000})!;
      expect(notice.startAt, isNull);
    });

    test('兼容下划线写法 start_at / end_at', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'start_at': '2026-10-20T00:00:00Z',
            'end_at': '2026-10-21T00:00:00Z',
          })!;
      expect(notice.startAt, DateTime.utc(2026, 10, 20));
      expect(notice.endAt, DateTime.utc(2026, 10, 21));
    });

    test('两头写反时整体作废，避免这条公告永远不出现', () {
      final notice =
          RemoteNotice.tryParse({
            'title': 'T',
            'startAt': '2026-10-27T00:00:00Z',
            'endAt': '2026-10-20T00:00:00Z',
          })!;
      expect(notice.startAt, isNull);
      expect(notice.endAt, isNull);
      expect(notice.isActiveAt(DateTime(2026, 1, 1)), isTrue);
    });
  });
}
