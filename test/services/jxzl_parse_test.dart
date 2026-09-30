import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';

/// 教学周历页「第 1 周」起始日期的解析。
///
/// 页面格式没有承诺（教务改版是常态），这里覆盖已知几种排版：
/// 整行日期区间、星期网格（只有月日）、年月点分日期、非表格正文，
/// 以及各种"解析不出 → null 而不是抛异常"的兜底。
void main() {
  group('教学周历第 1 周日期解析', () {
    test('完整日期行（含年份）直接采用，不推算年份', () {
      final html =
          '<table><tr><th>周次</th><th>日期</th></tr>'
          '<tr><td>第1周</td><td>2026-08-24 ~ 2026-08-30</td></tr>'
          '<tr><td>第2周</td><td>2026-08-31 ~ 2026-09-06</td></tr></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('星期网格只有月日 → 年份由学期推断，春季学期落在学年第 2 年', () {
      final html =
          '<table>'
          '<tr><th>周次</th><th>星期一</th><th>星期二</th></tr>'
          '<tr><td>第1周</td><td>02-22</td><td>02-23</td></tr>'
          '<tr><td>第2周</td><td>03-01</td><td>03-02</td></tr></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-2'),
        DateTime(2027, 2, 22),
      );
    });

    test('秋季学期的月日推断为学年第 1 年（2026 年 8 月）', () {
      final html =
          '<table><tr><td>第1周</td><td>8月24日</td><td>8月25日</td></tr></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('周次写法带前导零 / 纯数字也能命中；点分日期可解析', () {
      final html = '<table><tr><td>01</td><td>2026.8.24</td></tr></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('非表格页面：正文「第1周」之后的第一处日期', () {
      final html =
          '<body>2026-2027-1学期 教学周历 第1周 2026-08-24 至 2026-08-30'
          ' 第2周 2026-08-31 至 2026-09-06</body>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('第 1 周起始不是周一 → 对齐回所在周的周一', () {
      // 2026-08-26 是周三 → 对齐到 2026-08-24。
      final html = '<table><tr><td>1</td><td>2026-08-26</td></tr></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('真实页面（NJUST 2026-2027-1）：完整日期在 title 属性，正文只有「日」', () {
      // 按 https://bkjw.njust.edu.cn/njlgdx/jxzl/jxzl_query 的真实结构缩减：
      // 周一到周五的格子正文只有「日」，周末是「08月29日」；完整日期在 title 里；
      // 最后一行是「周历编制」，首行表头是 <th><img></th>。
      const html =
          '<table id="kbtable"><tbody>'
          '<tr><th width="60"><img src="rq.png"></th>'
          '<th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th>'
          '<th>星期五</th><th>星期六</th><th>星期日</th><th>备注</th></tr>'
          '<tr height="28"><td>1</td>'
          '<td title="2026年08月24"><b><font>24</font></b></td>'
          '<td title="2026年08月25"><b><font>25</font></b></td>'
          '<td title="2026年08月26"><b><font>26</font></b></td>'
          '<td title="2026年08月27"><b><font>27</font></b></td>'
          '<td title="2026年08月28"><b><font>28</font></b></td>'
          '<td title="2026年08月29"><b><font color="blue">08月29日</font></b></td>'
          '<td title="2026年08月30"><b><font color="blue">08月30日</font></b></td>'
          '<td align="left" width="110"></td></tr>'
          '<tr height="28"><td>2</td>'
          '<td title="2026年08月31"><b><font>31</font></b></td>'
          '<td title="2026年09月01"><b><font>01</font></b></td>'
          '<td title="2026年09月05"><b><font color="blue">09月05日</font></b></td>'
          '<td title="2026年09月06"><b><font color="blue">09月06日</font></b></td>'
          '<td></td></tr>'
          '<tr height="28"><td>周历编制</td><td colspan="8"></td></tr>'
          '</tbody></table>';
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(html, '2026-2027-1'),
        DateTime(2026, 8, 24),
      );
    });

    test('解析不出 → null，不抛异常', () {
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate('<html></html>', '2026-2027-1'),
        isNull,
      );
      // 「第2-17周」是周次范围，不是日期，且 2 月超出秋季学期合理月份。
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(
          '<table><tr><td>第1周</td><td>第2-17周</td></tr></table>',
          '2026-2027-1',
        ),
        isNull,
      );
      // 学期标识识别不出时，月日无法补全年份。
      expect(
        NjustJwcService.parseJxzlFirstWeekStartDate(
          '<table><tr><td>第1周</td><td>08-24</td></tr></table>',
          '乱写的学期',
        ),
        isNull,
      );
    });
  });
}
