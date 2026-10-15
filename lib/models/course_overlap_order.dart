import 'course_block_data.dart';

/// 重叠课程详情面板的「上下顺序」逻辑。
///
/// 课表格子里时间重叠的课程会在详情面板里上下排列（渲染见
/// `widgets/schedule_grid.dart`），用户长按拖动调整顺序后由这里把顺序换算成
/// 可持久化的身份键、并在下次打开时重新套回课程列表。
///
/// 全部是纯函数：不依赖界面与存储，便于单测，也让「顺序存档」的格式只有
/// 一个出口。

/// 课程在顺序存档里的身份串。
///
/// 优先用课程 id：教务课程的 id 是重新同步也稳定的「课程指纹」（见
/// `schedule_repository.dart` 的 `_courseIdentityKey`），自定义课程是本地生成的
/// id，都能跨会话对上同一门课。没有 id 时（考试课程、极老的数据）退回字段
/// 指纹，最坏结果只是换组合后顺序不生效，不影响正确性。
///
/// 两种编码各有前缀（`id:` / `k:`），避免指纹字符串恰好长得像 id 时撞车。
String courseOrderIdentity(CourseBlockData course) {
  if (course.id.isNotEmpty) return 'id:${course.id}';
  return 'k:${course.source.name}|${course.title}|${course.location}'
      '|${course.teacher}|${course.dayIndex}|${course.startSection}'
      '|${course.sectionCount}|${course.activeWeeks.join(',')}';
}

/// 一组重叠课程（详情面板里同屏出现的那几门）的组合指纹。
///
/// 与组内顺序无关：身份键排序后再连接，因此用户拖过顺序之后再次打开，
/// 组合键不变、存档仍然命中。组合里换了一门课（不同周次、不同学期）就是
/// 另一个键，互不干扰——「此处拖动、此处生效」。
String courseOverlapGroupKey(Iterable<CourseBlockData> courses) {
  final identities = courses.map(courseOrderIdentity).toList()..sort();
  return identities.join('~');
}

/// 按 [savedOrder]（[courseOrderIdentity] 组成的列表）重排 [courses]。
///
/// 存档里的课程按存档顺序排在前，其余课程保持传入时的相对顺序跟在后面：
/// 组合里新增一门课时（如调课、补修）不会把用户排过的课挤乱，新增的只是
/// 排在下面。存档为空、或本来只有一门课时原样返回。
List<CourseBlockData> applyCourseOverlapOrder(
  List<CourseBlockData> courses,
  List<String>? savedOrder,
) {
  if (courses.length < 2 || savedOrder == null || savedOrder.isEmpty) {
    return courses;
  }
  final rank = <String, int>{};
  for (var index = 0; index < savedOrder.length; index++) {
    rank.putIfAbsent(savedOrder[index], () => index);
  }
  final ordered = <CourseBlockData>[];
  final rest = <CourseBlockData>[];
  for (final course in courses) {
    if (rank.containsKey(courseOrderIdentity(course))) {
      ordered.add(course);
    } else {
      rest.add(course);
    }
  }
  // 存档里同一身份只会有一个名次（putIfAbsent），所以这不是稳定排序也不会乱。
  ordered.sort(
    (left, right) => rank[courseOrderIdentity(left)]!.compareTo(
      rank[courseOrderIdentity(right)]!,
    ),
  );
  return [...ordered, ...rest];
}

/// 生成要写进存档的顺序列表（按课程当前的展示顺序）。
List<String> courseOverlapOrderOf(Iterable<CourseBlockData> courses) => [
  for (final course in courses) courseOrderIdentity(course),
];
