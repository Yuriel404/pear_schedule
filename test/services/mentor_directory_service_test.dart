import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/models/mentor_directory.dart';
import 'package:njust_schedule/services/mentor_directory_service.dart';

/// 真实列表页的骨架：一张四列表格（序号 / 学院 / 序号 / 学院），
/// 学院名套在 `span` 里，链接指向 `DsDir_View.aspx`。页头页尾还有大量
/// 与本功能无关的导航链接，解析必须把它们全部忽略。
const _listPageHtml = '''
<!DOCTYPE html>
<html lang="zh-CN">
<head><title>导师介绍</title></head>
<body>
  <ul class="pageNav-ul">
    <li><a href="/main.htm">首页</a></li>
    <li><a href="/wdsjjw/list.htm">-导师简介-</a></li>
    <li><a href="/wdscxw/list.htm">-导师查询-</a></li>
  </ul>
  <div id="news_list">
    <table width="100%">
      <thead><tr><th>序号</th><th>学院</th><th>序号</th><th>学院</th></tr></thead>
      <tbody>
        <tr>
          <th>1</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101"
                 target="_blank" sudyfile-attr="{'title':'机械工程学院'}">
            <span style="font-size:14px;color:#7030a0;">机械工程学院</span></a></td>
          <th>2</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=102"
                 target="_blank"><span>环境与生物工程学院</span></a></td>
        </tr>
        <tr>
          <th>3</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=103"
                 target="_blank"><span>化学与化工学院</span></a></td>
          <th>4</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106"
                 target="_blank"><span>计算机科学与工程学院</span></a></td>
        </tr>
        <tr>
          <th>5</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=106"
                 target="_blank"><span>计算机科学与工程学院</span></a></td>
          <th>6</th>
          <td><a href="https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=133"
                 target="_blank"><span>安全科学与工程学院（应急管理学院）</span></a></td>
        </tr>
        <tr>
          <th>7</th>
          <td><a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=130">
            <span>&nbsp;</span></a></td>
          <th>8</th>
          <td><a href="/main.htm"><span>不是学院链接</span></a></td>
        </tr>
      </tbody>
    </table>
  </div>
  <div class="footer">
    <a href="http://gsmis.njust.edu.cn/open/TutorInfo.aspx?dsbh=abc">教师信息</a>
  </div>
</body>
</html>
''';

void main() {
  group('parseMentorColleges', () {
    test('只保留学院链接，忽略导航与其它系统链接', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        _listPageHtml,
      );

      expect(colleges.map((c) => c.name).toList(), [
        '机械工程学院',
        '环境与生物工程学院',
        '化学与化工学院',
        '计算机科学与工程学院',
        '安全科学与工程学院（应急管理学院）',
      ]);
    });

    test('http 链接统一升级为 https', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        _listPageHtml,
      );

      expect(
        colleges.first.url,
        'https://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101',
      );
      for (final college in colleges) {
        expect(college.url, startsWith('https://'));
      }
    });

    test('同一地址重复出现时只保留第一条', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        _listPageHtml,
      );

      final urls = colleges.map((c) => c.url).toList();
      expect(urls.toSet().length, urls.length);
      expect(urls.where((u) => u.contains('yxsh=106')).length, 1);
    });

    test('链接文字为空或只有空白时不产出条目', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        _listPageHtml,
      );

      expect(colleges.any((c) => c.name.isEmpty), isFalse);
      expect(colleges.any((c) => c.url.contains('yxsh=130')), isFalse);
    });

    test('页面里没有学院链接时返回空列表', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        '<html><body><a href="/main.htm">首页</a></body></html>',
      );

      expect(colleges, isEmpty);
    });

    test('链接文字里的换行和多余空白被压成一个空格', () {
      final colleges = MentorDirectoryService.parseMentorColleges(
        '<html><body>'
        '<a href="http://gsmis.njust.edu.cn/open/DsDir_View.aspx?yxsh=101">'
        '  机械工程\n  学院  </a>'
        '</body></html>',
      );

      expect(colleges.single.name, '机械工程 学院');
    });
  });

  group('MentorDirectoryService.fetch', () {
    test('正常页面解析出学院并返回', () async {
      final service = MentorDirectoryService(
        client: MockClient((request) async {
          expect(request.url.toString(), MentorDirectoryService.listUrl);
          return http.Response.bytes(
            utf8.encode(_listPageHtml),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      );

      final colleges = await service.fetch();

      expect(colleges, hasLength(5));
      expect(colleges.first.name, '机械工程学院');
    });

    test('非 200 抛 MentorDirectoryException 并带上状态码', () async {
      final service = MentorDirectoryService(
        client: MockClient((request) async => http.Response('blocked', 412)),
      );

      await expectLater(
        service.fetch(),
        throwsA(
          isA<MentorDirectoryException>().having(
            (error) => error.message,
            'message',
            contains('412'),
          ),
        ),
      );
    });

    test('页面结构变化导致解析为空时视为失败', () async {
      final service = MentorDirectoryService(
        client: MockClient(
          (request) async => http.Response('<html></html>', 200),
        ),
      );

      await expectLater(
        service.fetch(),
        throwsA(isA<MentorDirectoryException>()),
      );
    });
  });

  group('MentorDirectory 存档', () {
    test('序列化往返后内容一致', () {
      final source = MentorDirectory(
        colleges: const [MentorCollege(name: '机械工程学院', url: 'https://gsmis/x')],
        fetchedAt: DateTime.parse('2026-12-01T10:00:00'),
      );

      final restored = MentorDirectory.fromJson(
        jsonDecode(jsonEncode(source.toJson())),
      );

      expect(restored, isNotNull);
      expect(restored!.colleges, source.colleges);
      expect(restored.fetchedAt, source.fetchedAt);
    });

    test('学院列表为空时不认为是一份有效存档', () {
      expect(
        MentorDirectory.fromJson({
          'fetchedAt': '2026-12-01T10:00:00',
          'colleges': <Object>[],
        }),
        isNull,
      );
    });

    test('时间字段缺失或不合法时返回 null', () {
      expect(MentorDirectory.fromJson({'colleges': <Object>[]}), isNull);
      expect(
        MentorDirectory.fromJson({
          'fetchedAt': '不是时间',
          'colleges': [
            {'name': '机械工程学院', 'url': 'https://gsmis/x'},
          ],
        }),
        isNull,
      );
    });

    test('单条脏数据被跳过，其余条目保留', () {
      final directory = MentorDirectory.fromJson({
        'fetchedAt': '2026-12-01T10:00:00',
        'colleges': [
          {'name': '机械工程学院', 'url': 'https://gsmis/1'},
          {'name': '缺地址'},
          'not a map',
          {'name': '', 'url': 'https://gsmis/2'},
          {'name': '理学院', 'url': 'https://gsmis/3'},
        ],
      });

      expect(directory, isNotNull);
      expect(directory!.colleges.map((c) => c.name), ['机械工程学院', '理学院']);
    });
  });
}
