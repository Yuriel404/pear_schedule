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
}
