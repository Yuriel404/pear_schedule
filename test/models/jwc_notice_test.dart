import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/jwc_notice.dart';

JwcNoticeDetail _detail(String contentHtml) {
  return JwcNoticeDetail(
    id: '1',
    title: '通知',
    date: '2026-12-17',
    url: 'https://jwc.njust.edu.cn/c0/08/c1217a1/page.htm',
    group: '教师通知',
    groupKey: 'teacher',
    categories: const ['teacher'],
    summary: '',
    contentText: '',
    contentHtml: contentHtml,
    meta: const {},
    attachments: const [],
    hasDetail: true,
    detailStatus: 'ok',
    detailError: '',
  );
}

void main() {
  group('JwcNoticeDetail.imageUrls', () {
    test('按正文顺序提取图片、去重、过滤小图标和非网页地址', () {
      final detail = _detail('''
        <p><img src="https://jwc.njust.edu.cn/upload/a.jpg"></p>
        <p><img src="https://jwc.njust.edu.cn/upload/b.png?x=1&amp;y=2"></p>
        <p><img src="https://jwc.njust.edu.cn/upload/a.jpg"></p>
        <p><img src="https://jwc.njust.edu.cn/_ueditor/themes/default/images/icon_doc.gif"></p>
        <p><img src="javascript:alert(1)"></p>
        <p><img src="/relative/c.jpg"></p>
      ''');
      expect(detail.imageUrls, [
        'https://jwc.njust.edu.cn/upload/a.jpg',
        'https://jwc.njust.edu.cn/upload/b.png?x=1&y=2',
      ]);
    });

    test('正文没有图片时返回空列表', () {
      expect(_detail('<p>纯文字</p>').imageUrls, isEmpty);
      expect(_detail('').imageUrls, isEmpty);
    });
  });
}
