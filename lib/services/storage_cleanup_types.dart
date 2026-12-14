/// 「存储与清理」的共享类型：清理项、单项占用与平台入口。
library;

/// 可清理的项目类型。
///
/// 只列**清掉之后能自动恢复**的东西（重新下载、重新同步、重新生成）。
/// 用户自己的内容（自定义课程、备注、调课、背景图、开学日期、显示偏好、
/// 账号与会话凭据）不在这个列表里——它们只能由用户显式删除。
enum StorageCleanupTarget {
  /// 校历与校园地图图片的本地缓存。
  imageCache,

  /// 诊断日志（默认关闭，开启后才可能有内容）。
  diagnosticLogs,

  /// 已下载但尚未安装（或装完没删）的更新安装包。
  downloadedUpdates,

  /// 从教务同步来的课表 / 学期 / 成绩 / 考试缓存。
  remoteDataCache,

  /// 蹭课查询用的全校教师名单与院系对照。
  teacherDirectoryCache,

  /// 成绩页显示教师用的「课程号 → 教师」对照表。
  courseTeacherCache,

  /// 应用运行过程中产生的临时文件。
  tempFiles,

  /// 演示模式产生的日程与待办。演示数据由内置示例重建，清掉不影响真实数据。
  demoAgendaData,
}

/// 由各仓库自己提供的缓存项：统计与清理都由调用方给。
///
/// 有了它，以后新增一种本地缓存只要在自己的仓库上实现「算大小 / 清空」两个方法，
/// 再在装配处登记一条，不必每次都去改清理服务的构造签名。
class StorageCleanupExtraItem {
  const StorageCleanupExtraItem({
    required this.target,
    required this.title,
    required this.description,
    required this.measure,
    required this.clear,
    this.note,
  });

  final StorageCleanupTarget target;
  final String title;
  final String description;

  /// 当前占用字节数。
  final Future<int> Function() measure;

  /// 清空这一项。
  final Future<void> Function() clear;

  /// 清理后的后果说明。
  final String? note;
}

/// 「存储与清理」里的一行。
class StorageCleanupItem {
  const StorageCleanupItem({
    required this.target,
    required this.title,
    required this.description,
    required this.bytes,
    this.clearable = true,
    this.note,
  });

  final StorageCleanupTarget target;

  final String title;

  final String description;

  /// 当前占用字节数；0 表示没有可清理内容。
  final int bytes;

  /// 平台是否支持清理：Web 端没有文件系统，图片/安装包/临时目录都无法清理。
  final bool clearable;

  /// 清理后的后果说明；为 null 表示没有副作用。
  final String? note;
}

/// 平台无关的清理入口：先 [scan] 出清单，再 [clear] 指定项。
abstract class StorageCleanupService {
  /// 扫描各项占用。
  Future<List<StorageCleanupItem>> scan();

  /// 清理 [targets] 里的项目，返回本次释放的字节数。
  Future<int> clear(Set<StorageCleanupTarget> targets);
}

/// 字节数的人类可读表示。
String formatStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${_trim(kb)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${_trim(mb)} MB';
  return '${_trim(mb / 1024)} GB';
}

/// 小于 10 时保留一位小数，否则取整：列表里读起来更整齐。
String _trim(double value) =>
    value < 10 ? value.toStringAsFixed(1) : value.toStringAsFixed(0);
