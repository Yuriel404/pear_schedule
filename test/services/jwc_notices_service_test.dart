import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/jwc_notices_service.dart';

http.Response _json(Object? payload, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(payload)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  group('JwcNoticesService', () {
    test('解析数据源目录与列表参数、跨栏目摘要', () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        if (request.url.path == '/api/sources/jwc-notices') {
          return _json({
            'id': 'jwc-notices',
            'name': '教务通知公告',
            'generated_at': '2026-12-17T16:54:55+08:00',
            'item_count': 352,
            'groups': [
              {
                'key': 'teacher',
                'id': '1216',
                'name': '教师通知',
                'total': 192,
                'fetched': 192,
              },
              {
                'key': 'student',
                'id': '1217',
                'name': '学生通知',
                'total': 137,
                'fetched': 137,
              },
            ],
          });
        }
        if (request.url.path == '/api/sources/jwc-notices/items') {
          return _json({
            'source': 'jwc-notices',
            'total': 192,
            'offset': 20,
            'limit': 20,
            'has_more': true,
            'items': [
              {
                'id': '372711',
                'title': '关于启动2027届本科毕业设计（论文）工作的通知',
                'date': '2026-10-13',
                'url': 'https://jwc.njust.edu.cn/af/e7/c1216a372711/page.htm',
                'group': '教师通知',
                'group_key': 'teacher',
                'categories': ['teacher', 'student'],
                'summary': '各学院、全体指导教师及相关学生……',
                'has_detail': true,
                'attachments_count': 2,
              },
            ],
          });
        }
        return _json({'error': '未知数据源'}, status: 404);
      });

      final service = JwcNoticesService(
        client: client,
        baseUrl: 'http://127.0.0.1:8787/',
      );

      final source = await service.fetchSource(cacheBuster: '1730000000000');
      expect(source.id, 'jwc-notices');
      expect(source.itemCount, 352);
      expect(source.groups.first.key, 'teacher');
      expect(source.groups.first.fetched, 192);
      expect(source.groups.last.total, 137);
      expect(requests.first.queryParameters['_t'], '1730000000000');

      final page = await service.fetchItems(
        group: 'teacher',
        query: '考试',
        limit: 20,
        offset: 20,
        version: '2026-12-17T16:54:55+08:00',
      );
      expect(page.total, 192);
      expect(page.offset, 20);
      expect(page.hasMore, isTrue);
      expect(page.items.single.id, '372711');
      expect(page.items.single.categories, ['teacher', 'student']);
      expect(page.items.single.categoryLabel, '教师通知 / 学生通知');
      expect(page.items.single.attachmentsCount, 2);

      final listUri = requests.last;
      expect(listUri.host, '127.0.0.1');
      expect(listUri.port, 8787);
      expect(listUri.path, '/api/sources/jwc-notices/items');
      expect(listUri.queryParameters['group'], 'teacher');
      expect(listUri.queryParameters['q'], '考试');
      expect(listUri.queryParameters['limit'], '20');
      expect(listUri.queryParameters['offset'], '20');
      expect(listUri.queryParameters['sort'], 'date_desc');
      expect(listUri.queryParameters['v'], '2026-12-17T16:54:55+08:00');
    });

    test('详情解析与附件优先使用本地副本，否则回退原站地址', () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        if (request.url.path == '/api/sources/jwc-notices/items/376422') {
          return _json({
            'source': 'jwc-notices',
            'item': {
              'id': '376422',
              'title': '关于开展2026年度工作总结及考核的通知',
              'date': '2026-12-09',
              'url': 'https://jwc.njust.edu.cn/be/66/c1216a376422/page.htm',
              'group': '教师通知',
              'group_key': 'teacher',
              'categories': ['teacher'],
              'summary': '各学院及相关单位……',
              'content_text': '各学院及相关单位：\n请按要求提交总结表。',
              'content_html':
                  '<p>各学院及相关单位：</p><table><tr><td>1</td></tr></table>',
              'meta': {'发布者': '孔雯', '发布时间': '2026-12-09'},
              'attachments': [
                {
                  'name': '总结表.docx',
                  'url':
                      'https://jwc.njust.edu.cn/_upload/article/files/a.docx',
                  'file': 'hash.docx',
                  'bytes': 1234,
                  'download_status': 'ok',
                },
                {
                  'name': '附件2.pdf',
                  'url': 'https://jwc.njust.edu.cn/_upload/article/files/b.pdf',
                },
              ],
              'has_detail': true,
              'detail_status': 'ok',
              'detail_error': '',
            },
          });
        }
        return _json({'error': '没有这条数据'}, status: 404);
      });

      final service = JwcNoticesService(
        client: client,
        baseUrl: 'http://127.0.0.1:8787',
      );
      final detail = await service.fetchDetail(
        '376422',
        version: '2026-12-17T16:54:55+08:00',
      );
      expect(requests.single.queryParameters['v'], '2026-12-17T16:54:55+08:00');
      expect(detail.id, '376422');
      expect(detail.hasDetail, isTrue);
      expect(detail.detailStatus, 'ok');
      expect(detail.contentText, contains('请按要求提交总结表'));
      expect(detail.meta['发布者'], '孔雯');
      expect(detail.attachments.length, 2);
      expect(
        service.attachmentUrl(detail.attachments.first),
        'http://127.0.0.1:8787/api/sources/jwc-notices/files/hash.docx',
      );
      expect(
        service.attachmentUrl(detail.attachments.last),
        'https://jwc.njust.edu.cn/_upload/article/files/b.pdf',
      );
    });

    test('非 200 响应优先展示服务端 error 字段', () async {
      final client = MockClient((request) async {
        return _json({'error': '数据读取失败：数据文件损坏'}, status: 500);
      });
      final service = JwcNoticesService(client: client);
      await expectLater(
        service.fetchSource(),
        throwsA(
          isA<JwcNoticesApiException>().having(
            (error) => error.message,
            'message',
            '数据读取失败：数据文件损坏',
          ),
        ),
      );
    });
  });
}
