/// 诊断日志的存储策略：分割、保留数量与保留时长。
///
/// 这些数值决定日志占用空间的上限，也决定清理节奏。
class DiagnosticPolicy {
  const DiagnosticPolicy({
    this.segmentMaxBytes = 2 * 1024 * 1024,
    this.maxSegments = 10,
    this.maxAge = const Duration(days: 3),
  });

  /// 单个日志段（一个日志文件）的字节上限，超过就自动分割出新段。
  final int segmentMaxBytes;

  /// 最多保留的日志段数量，超出时删除最旧的段。
  final int maxSegments;

  /// 日志最长保留时间，超期的段直接删除。
  final Duration maxAge;

  /// 理论上的磁盘占用上限。
  int get maxTotalBytes => segmentMaxBytes * maxSegments;
}

/// 日志段（相当于一个日志文件）的元信息。
class DiagnosticSegment {
  const DiagnosticSegment({
    required this.id,
    required this.createdAt,
    required this.size,
  });

  /// 由段 id 推导元信息，创建时间直接从 id 解析，无需额外维护索引。
  factory DiagnosticSegment.fromId(String id, int size) =>
      DiagnosticSegment(id: id, createdAt: segmentCreatedAt(id), size: size);

  final String id;
  final DateTime createdAt;
  final int size;
}

/// 段 id 形如 `log_1727000000000.txt`，既能排序也能还原创建时间。
String newDiagnosticSegmentId(DateTime time) =>
    'log_${time.millisecondsSinceEpoch}.txt';

DateTime segmentCreatedAt(String id) {
  final match = RegExp(r'log_(\d+)\.txt$').firstMatch(id);
  final millis = match == null ? null : int.tryParse(match.group(1)!);
  return millis == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(millis);
}

/// 日志段的存储后端。
///
/// 平台实现只需要提供「读写/删除/列举」这几个原语，
/// 分割与清理策略统一在基类里实现，保证各平台行为一致。
abstract class DiagnosticStore {
  /// 列出全部段，按创建时间从旧到新。
  Future<List<DiagnosticSegment>> listSegments();

  /// 读取某段内容，不存在时返回空串。
  Future<String> readSegment(String id);

  /// 追加内容到某段（不存在则创建）。
  Future<void> appendSegment(String id, String chunk);

  /// 删除某段。
  Future<void> deleteSegment(String id);

  /// 追加一行日志。当前段超过 [DiagnosticPolicy.segmentMaxBytes] 时自动开新段。
  Future<String> append(String line, DiagnosticPolicy policy) async {
    final segments = await listSegments();
    final newest = segments.isEmpty ? null : segments.last;
    if (newest == null || newest.size >= policy.segmentMaxBytes) {
      final id = newDiagnosticSegmentId(DateTime.now());
      await appendSegment(id, line);
      await prune(policy);
      return id;
    }
    await appendSegment(newest.id, line);
    await prune(policy);
    return newest.id;
  }

  /// 按策略清理：删除超期的段，并只保留最新的 [DiagnosticPolicy.maxSegments] 个。
  Future<void> prune(DiagnosticPolicy policy) async {
    final segments = await listSegments();
    if (segments.isEmpty) return;
    final deadline = DateTime.now().subtract(policy.maxAge);
    final keepFrom = segments.length > policy.maxSegments
        ? segments.length - policy.maxSegments
        : 0;
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      final tooOld = segment.createdAt.isBefore(deadline);
      final tooMany = index < keepFrom;
      if (!tooOld && !tooMany) continue;
      await deleteSegment(segment.id);
    }
  }

  /// 清空全部日志段。
  Future<void> clear() async {
    for (final segment in await listSegments()) {
      await deleteSegment(segment.id);
    }
  }
}
