import 'dart:convert';

import '../services/preferences_service.dart';
import 'background_sync_state.dart';

/// 后台同步**每次运行**留下的一条记录。
///
/// 后台任务跑在没有界面的 isolate 里，出了问题没人看见：用户只会觉得"怎么没
/// 提醒我"。这份日志就是回答"后台到底跑没跑、跑到哪一步、为什么停"的唯一依据，
/// 因此它**独立于诊断日志**（诊断日志默认关闭，且面向的是网络排查）。
///
/// 只记结论，不记内容：时间、成败、失败分类、有没有查出新增、耗时。
/// **绝不记**学号、密码、Cookie、科目名与完整列表。
class BackgroundSyncRunRecord {
  const BackgroundSyncRunRecord({
    required this.at,
    required this.failure,
    this.message = '',
    this.examChecked = false,
    this.scoreChecked = false,
    this.newExams = 0,
    this.newScores = 0,
    this.durationMs = 0,
  });

  final DateTime at;
  final BackgroundSyncFailure failure;
  final String message;
  final bool examChecked;
  final bool scoreChecked;
  final int newExams;
  final int newScores;
  final int durationMs;

  bool get succeeded => failure == BackgroundSyncFailure.none;

  Map<String, dynamic> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'failure': failure.name,
    'message': message,
    'examChecked': examChecked,
    'scoreChecked': scoreChecked,
    'newExams': newExams,
    'newScores': newScores,
    'durationMs': durationMs,
  };

  factory BackgroundSyncRunRecord.fromJson(Map<String, dynamic> json) {
    return BackgroundSyncRunRecord(
      at: DateTime.fromMillisecondsSinceEpoch(
        (json['at'] as num?)?.toInt() ?? 0,
      ),
      failure:
          BackgroundSyncFailure.values
              .where((it) => it.name == json['failure'])
              .firstOrNull ??
          BackgroundSyncFailure.unknown,
      message: json['message']?.toString() ?? '',
      examChecked: json['examChecked'] == true,
      scoreChecked: json['scoreChecked'] == true,
      newExams: (json['newExams'] as num?)?.toInt() ?? 0,
      newScores: (json['newScores'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 后台同步运行日志的本地存档（滚动保留最近 [maxRecords] 条）。
///
/// 与应用的其它本地状态同处 [PreferencesService]：条数很少（每条不到 200 字节），
/// 不必为它引入第二套存储。
class BackgroundSyncRunLog {
  BackgroundSyncRunLog(this._storage);

  /// 最多保留多少条。
  ///
  /// 一天最多跑几次，30 条足够回看一周；再多既占空间也没人翻。
  static const int maxRecords = 30;

  static const String storageKey = 'background_sync_run_log';

  final PreferencesService _storage;

  /// 最近的运行记录，**新的在前**。
  Future<List<BackgroundSyncRunRecord>> read() async {
    final prefs = await _storage.open();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      final records = <BackgroundSyncRunRecord>[
        for (final item in list)
          if (item is Map)
            BackgroundSyncRunRecord.fromJson(Map<String, dynamic>.from(item)),
      ];
      records.sort((left, right) => right.at.compareTo(left.at));
      return records;
    } catch (_) {
      // 存档坏了就当没有：日志丢了大不了少看几行，不能影响同步本身。
      return const [];
    }
  }

  /// 追加一条，并裁掉超出的最老记录。
  Future<void> append(BackgroundSyncRunRecord record) async {
    final prefs = await _storage.open();
    final records = (await read()).reversed.toList();
    records.add(record);
    if (records.length > maxRecords) {
      records.removeRange(0, records.length - maxRecords);
    }
    await prefs.setString(
      storageKey,
      jsonEncode([for (final item in records) item.toJson()]),
    );
  }

  /// 清空日志（退出登录 / 换号时用；这些记录属于上一个账号）。
  Future<void> clear() async {
    final prefs = await _storage.open();
    await prefs.remove(storageKey);
  }
}
