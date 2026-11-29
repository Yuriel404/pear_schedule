import '../models/agenda_entry.dart';
import '../repositories/agenda_repository.dart';
import '../services/preferences_service.dart';

/// 旧存档迁移结果。
class AgendaLegacyMigrationReport {
  const AgendaLegacyMigrationReport({
    required this.imported,
    this.invalid = 0,
    this.corrupt = false,
    this.skippedReason = '',
    this.backupPurged = false,
  });

  /// 实际并入目标分区的条数。
  final int imported;

  /// 旧存档里解析失败、被跳过的条数。
  final int invalid;

  /// 旧存档整份损坏（不是合法 JSON 数组）。
  final bool corrupt;

  /// 未执行迁移的原因：`demo` / `already-migrated` / `no-legacy-key`。
  final String skippedReason;

  /// 本次运行是否顺带清掉了超过保留期的旧键备份。
  final bool backupPurged;

  bool get migrated => imported > 0;

  @override
  String toString() =>
      'AgendaLegacyMigrationReport(imported: $imported, invalid: $invalid, '
      'corrupt: $corrupt, skipped: $skippedReason, purged: $backupPurged)';
}

/// 把旧版无分区的 `agenda_entries_v1` 迁到按账号分区的存档里。
///
/// 规则（对应执行书 P0-1 第 3 条与红线 4）：
/// - 幂等：迁移过一次就记标记，再跑是空操作。
/// - 不销毁旧数据：旧键原样保留 [backupRetention]，到期后由后续运行清掉。
/// - 坏存档不当作空数据：整份损坏或部分条目非法时如实记录，旧键照旧保留。
/// - 演示分区不读也不迁旧键。
class AgendaLegacyMigrator {
  AgendaLegacyMigrator({
    required PreferencesService storage,
    required AgendaRepository repository,
    DateTime Function()? now,
  }) : _storage = storage,
       _repository = repository,
       _now = now ?? DateTime.now;

  final PreferencesService _storage;
  final AgendaRepository _repository;
  final DateTime Function() _now;

  /// 旧版存档键（全局，不带账号分区）。
  static const String legacyKey = 'agenda_entries_v1';

  /// 全局迁移标记。值为迁移完成的时间戳（毫秒）。
  static const String migratedKey = 'agenda_legacy_v1_migrated';

  /// 旧键备份的保留时长。
  static const Duration backupRetention = Duration(days: 7);

  /// 执行迁移。[accountId] 是旧数据要归属的分区。
  Future<AgendaLegacyMigrationReport> run({required String accountId}) async {
    final prefs = await _storage.open();

    if (accountId == AgendaAccounts.demo) {
      // 演示会话不读也不迁旧键：它退出时要整档清空，不能把真实数据带进去。
      return const AgendaLegacyMigrationReport(
        imported: 0,
        skippedReason: 'demo',
      );
    }

    final alreadyMigrated = prefs.getBool(migratedKey) ?? false;
    if (alreadyMigrated) {
      final purged = await _purgeBackupIfExpired(prefs);
      return AgendaLegacyMigrationReport(
        imported: 0,
        skippedReason: 'already-migrated',
        backupPurged: purged,
      );
    }

    final raw = prefs.getString(legacyKey);
    if (raw == null || raw.trim().isEmpty) {
      await prefs.setBool(migratedKey, true);
      return const AgendaLegacyMigrationReport(
        imported: 0,
        skippedReason: 'no-legacy-key',
      );
    }

    final report = AgendaEntry.decodeWithReport(raw);
    if (report.entries.isEmpty) {
      // 坏存档或全部条目非法：不能当成「没有数据」删掉旧键。
      // 只把目标分区标记为已迁移，避免每次启动重复解析；旧键留着供人工排查。
      await prefs.setBool(migratedKey, true);
      return AgendaLegacyMigrationReport(
        imported: 0,
        invalid: report.invalid,
        corrupt: report.corrupt,
      );
    }

    await _repository.switchAccount(accountId);
    final imported = await _repository.importEntries(report.entries);
    await prefs.setBool(migratedKey, true);
    return AgendaLegacyMigrationReport(
      imported: imported,
      invalid: report.invalid,
      corrupt: report.corrupt,
    );
  }

  /// 旧键备份到期后删除。只为回收空间，失败不影响使用。
  Future<bool> _purgeBackupIfExpired(PreferencesService prefs) async {
    final raw = prefs.getString(legacyKey);
    if (raw == null || raw.isEmpty) return false;
    const stampKey = 'agenda_legacy_v1_backup_at';
    // 偏好服务只有字符串/布尔/浮点三类，时间戳按毫秒文本存。
    final stored = int.tryParse(prefs.getString(stampKey) ?? '');
    final now = _now();
    if (stored == null) {
      // 第一次见到备份：从这里开始计时，不立刻删。
      await prefs.setString(stampKey, '${now.millisecondsSinceEpoch}');
      return false;
    }
    final backupAt = DateTime.fromMillisecondsSinceEpoch(stored);
    if (now.difference(backupAt) < backupRetention) return false;
    await prefs.remove(legacyKey);
    await prefs.remove(stampKey);
    return true;
  }
}
