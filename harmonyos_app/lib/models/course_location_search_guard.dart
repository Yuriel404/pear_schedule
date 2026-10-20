import 'course_location_filter.dart';

/// 课程名查询（按课程名查上课地点）的**准入规则**——全应用只此一处定义。
///
/// 界面（「查询」按钮能不能点）与服务层（发请求前的兜底）都调 [blockerFor]，
/// 不再各写一份。此前正是两处口径分叉：界面允许「一个字的关键词 + 已选筛选」，
/// 服务层却无条件要求关键词 ≥ 2 字，把合法查询挡在了半路。
///
/// 规则本身：
/// - **关键词与筛选不能同时为空**——那就是不加任何过滤的全量查询，教务服务端
///   会一次性返回全校全部课程，这是唯一必须挡下来的用法；
/// - 反过来，只要选了任一筛选条件，范围由筛选决定、量级可控，关键词**可以留空、
///   也可以只写一个字**；
/// - 「关键词至少两个字」只在**一个筛选都没选**时才要求。
abstract class CourseLocationSearchGuard {
  const CourseLocationSearchGuard._();

  /// 没用筛选条件时，关键词至少这么长。
  static const int minKeywordLength = 2;

  /// 条件说明：界面常驻提示与"两个都空"时的报错共用这一句，避免两处说法不一。
  static const String conditionHint =
      '可以查询满足关键词或筛选条件的课程（二者至少选一个）';

  /// 这次查询能不能发：返回 null 表示可以，否则返回给用户看的原因。
  static String? blockerFor(String keyword, CourseLocationFilters filters) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty && filters.isEmpty) {
      return conditionHint;
    }
    if (filters.isEmpty && trimmed.length < minKeywordLength) {
      return '课程名关键词至少 $minKeywordLength 个字，'
          '或者到「高级搜索」里选一个筛选条件';
    }
    return null;
  }
}
