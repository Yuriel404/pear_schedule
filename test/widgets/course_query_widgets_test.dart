import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/viewmodels/course_query_view_model.dart';
import 'package:njust_schedule/widgets/course_query_widgets.dart';

void main() {
  group('周次筛选菜单取值', () {
    // 回归用例：这里曾经直接把 null 当作「全部周次」的菜单值，而
    // PopupMenuButton 会把「选中值为 null」当成「菜单被关掉」，只回调
    // onCanceled，于是「全部周次」点了没有任何反应。
    test('「全部周次」用哨兵值 0 表示，并映射回 null（不过滤）', () {
      expect(weekFilterSelection(weekFilterAllValue), isNull);
    });

    test('哨兵值落在真实周次区间之外，不会和某一周撞车', () {
      expect(weekFilterAllValue, lessThan(CourseQueryViewModel.minWeek));
    });

    test('具体周次原样透传', () {
      expect(weekFilterSelection(1), 1);
      expect(weekFilterSelection(6), 6);
      expect(
        weekFilterSelection(CourseQueryViewModel.maxWeek),
        CourseQueryViewModel.maxWeek,
      );
    });
  });
}
