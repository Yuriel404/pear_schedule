import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/school_error_page.dart';

/// 学校错误页的最小可辨识样本：真实页面由 error.njust.edu.cn 返回，
/// 标题「出错啦」，正文「系统开小差了，正在努力修复中，请稍后再试~」。
const String _errorPage = '''
<!DOCTYPE html>
<html><head><title>出错啦</title></head>
<body>
<div class="container">
<img src="/errorpage/images/502.png" alt="">
<p>系统开小差了，正在努力修复中，请稍后再试~</p>
</div>
</body></html>
''';

/// 正常的课表页片段：有课表网格，不应被判成错误页。
const String _schedulePage = '''
<html><body>
<div class="Nsb_top_menu_nc">张三</div>
<table id="kbtable"><tr><td>高等数学</td></tr></table>
<table id="dataList"><tr><td>高等数学</td></tr></table>
</body></html>
''';

void main() {
  group('SchoolErrorPage.matches', () {
    test('命中真实错误页正文', () {
      expect(SchoolErrorPage.matches(_errorPage), isTrue);
    });

    test('命中仅带 errorTips502 跳转标记的页面', () {
      expect(
        SchoolErrorPage.matches(
          '<script>location.href="/errorpage/errorTips502.html"</script>',
        ),
        isTrue,
      );
    });

    test('正常课表页不命中', () {
      expect(SchoolErrorPage.matches(_schedulePage), isFalse);
    });

    test('只出现其中一个特征词时不命中，避免误伤业务提示', () {
      // 只有「出错啦」没有「系统开小差」，可能是别的系统提示页。
      expect(SchoolErrorPage.matches('<html><body>出错啦</body></html>'), isFalse);
      // 只有「系统开小差」没有「出错啦」。
      expect(
        SchoolErrorPage.matches('<html><body>某系统开小差了</body></html>'),
        isFalse,
      );
    });

    test('空正文与 null 不命中', () {
      expect(SchoolErrorPage.matches(''), isFalse);
      expect(SchoolErrorPage.matches('   '), isFalse);
      expect(SchoolErrorPage.matches(null), isFalse);
    });
  });

  group('NjustJwcService.extractPageNotice', () {
    test('优先返回错误提示元素的文本', () {
      final document = html_parser.parse('''
<html><body>
<div id="formErrorTip">当前学期未开放选课</div>
<p>这是一段很长的正文，不该被取用。</p>
</body></html>
''');
      expect(NjustJwcService.extractPageNotice(document), '当前学期未开放选课');
    });

    test('提示元素里的换行与连续空白压成单行', () {
      final document = html_parser.parse('''
<html><body>
<div class="Nsb_prompt">  系统  维护中
请稍后 </div>
</body></html>
''');
      expect(NjustJwcService.extractPageNotice(document), '系统 维护中 请稍后');
    });

    test('无提示元素时退回正文，并去掉脚本与样式', () {
      final document = html_parser.parse('''
<html><head><style>.a{color:red}</style></head><body>
<script>var hidden = 1;</script>
<p>服务暂不可用</p>
</body></html>
''');
      expect(NjustJwcService.extractPageNotice(document), '服务暂不可用');
    });

    test('正文超过 200 字视为宣传页，返回 null', () {
      final longText = '课' * 201;
      final document = html_parser.parse(
        '<html><body><p>$longText</p></body></html>',
      );
      expect(NjustJwcService.extractPageNotice(document), isNull);
    });

    test('正文超长但未过阈值时截断到 60 个字符', () {
      final longText = '课' * 150;
      final document = html_parser.parse(
        '<html><body><p>$longText</p></body></html>',
      );
      final notice = NjustJwcService.extractPageNotice(document);
      expect(notice, isNotNull);
      expect(notice!.runes.length, 60);
    });

    test('正文为空时返回 null', () {
      final document = html_parser.parse('<html><body>  \n </body></html>');
      expect(NjustJwcService.extractPageNotice(document), isNull);
    });
  });
}
