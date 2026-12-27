import '../models/dorm_energy_memo.dart';
import '../repositories/settings_repository.dart';
import '../services/diagnostic_sink.dart';
import '../services/ecard_energy_service.dart';
import '../services/preferences_service.dart';
import '../services/session_persistence.dart';
import '../services/yff_energy_service.dart';

/// 一次后台电费刷新的结果。
enum DormEnergyBackgroundStatus {
  /// 没有记住宿舍，什么都不用查。
  disabled,

  /// 不在刷新时段，或本时段已经查过。
  skipped,

  /// 已查到新余额并写回摘要。
  updated,

  /// 查询失败；摘要保持原值。
  failed,
}

class DormEnergyBackgroundOutcome {
  const DormEnergyBackgroundOutcome({
    required this.status,
    this.message = '',
    this.memos = const [],
  });

  final DormEnergyBackgroundStatus status;
  final String message;

  /// 本次刷新后的全部摘要（至少为添加过的那些）。
  final List<DormEnergyMemo> memos;

  bool get updated => status == DormEnergyBackgroundStatus.updated;
  bool get failed => status == DormEnergyBackgroundStatus.failed;
}

/// 后台刷新「已添加」的全部宿舍电费摘要。
///
/// 频率由 [slotFor] 决定：每天两个时段，各最多一次——上午 06:00–11:59、
/// 晚上 18:00–23:59。WorkManager 每 15 分钟醒来一次，但只有落在时段里的
/// 第一次会真的发请求；同一时段之后的唤醒直接跳过，因此一天最多两次。
/// 一次时段内逐条刷新所有已添加宿舍：南京房间共用一次换票，
/// 江阴每个宿舍号单独登录。
///
/// 不轮询、不精确到分钟：后台任务本来就要服从系统的省电调度。
class DormEnergyBackgroundRefresher {
  DormEnergyBackgroundRefresher({
    required PreferencesService storage,
    required SessionPersistence sessionPersistence,
    DiagnosticSink? diagnostics,
    DateTime Function()? now,
    Future<DormEnergyMemo?> Function(DormEnergyMemo memo)? refreshNanjing,
    Future<DormEnergyMemo?> Function(String roomNo)? refreshJiangyin,
  }) : _storage = storage,
       _sessionPersistence = sessionPersistence,
       _diagnostics = diagnostics,
       _now = now ?? DateTime.now,
       _refreshNanjing = refreshNanjing,
       _refreshJiangyin = refreshJiangyin;

  final PreferencesService _storage;
  final SessionPersistence _sessionPersistence;
  final DiagnosticSink? _diagnostics;
  final DateTime Function() _now;
  final Future<DormEnergyMemo?> Function(DormEnergyMemo memo)? _refreshNanjing;
  final Future<DormEnergyMemo?> Function(String roomNo)? _refreshJiangyin;

  static const String lastSlotStorageKey = 'dorm_energy_background_last_slot';

  /// 当前时间属于哪个刷新时段；不在两个时段内返回 null。
  static String? slotFor(DateTime now) {
    if (now.hour >= 6 && now.hour < 12) return 'am';
    if (now.hour >= 18 && now.hour < 24) return 'pm';
    return null;
  }

  /// 后台 isolate 里不经过 SettingsRepository，直接读摘要判断有没有目标。
  ///
  /// 读写的键与前台 `SettingsRepository` 保持一致：按已归属的学号分档，
  /// 尚未归属（旧数据 / 未登录）时退回全局旧键。
  Future<List<DormEnergyMemo>> readMemos() async {
    final prefs = await _storage.open();
    return _readMemos(prefs, _accountId(prefs));
  }

  /// 当前电费分档所属的学号，取自 `SettingsRepository` 落盘的归属标记。
  String _accountId(PreferencesService prefs) {
    return prefs
            .getString(SettingsRepository.dormEnergyAccountIdStorageKey)
            ?.trim() ??
        '';
  }

  List<DormEnergyMemo> _readMemos(PreferencesService prefs, String accountId) {
    String key(String base) =>
        SettingsRepository.dormEnergyAccountKey(base, accountId);
    return DormEnergyMemo.listFromJsonString(
          prefs.getString(key(SettingsRepository.dormEnergyMemosStorageKey)),
        ) ??
        DormEnergyMemo.listFromJsonString(
          prefs.getString(key(SettingsRepository.dormEnergyMemoStorageKey)),
        ) ??
        const [];
  }

  Future<DormEnergyBackgroundOutcome> refreshIfDue() async {
    final prefs = await _storage.open();
    // 本次刷新全程固定同一个学号分档：中途换号也不会把结果写到另一个学号名下。
    final accountId = _accountId(prefs);
    String key(String base) =>
        SettingsRepository.dormEnergyAccountKey(base, accountId);
    final memos = DormEnergyMemo.dedupe(_readMemos(prefs, accountId));
    if (memos.isEmpty) {
      return const DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.disabled,
      );
    }

    final now = _now();
    final slot = slotFor(now);
    if (slot == null) {
      return DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.skipped,
        message: '不在电费刷新时段',
        memos: memos,
      );
    }
    final slotKey = _slotKey(now, slot);
    final slotStorageKey = key(lastSlotStorageKey);
    if (prefs.getString(slotStorageKey) == slotKey) {
      return DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.skipped,
        message: '本时段已刷新',
        memos: memos,
      );
    }

    final updated = <DormEnergyMemo>[];
    var succeeded = 0;
    final failures = <String>[];
    try {
      for (final memo in memos) {
        try {
          final next = await _refreshOne(memo, prefs, accountId);
          // 刷新结果保留原 key，避免旧摘要的 key 被改写后去重错位。
          final merged = next == null
              ? memo
              : (next.key.isEmpty ? next.withKey(memo.key) : next);
          updated.add(merged);
          if (next != null) {
            succeeded++;
            _diagnostics?.add(
              step: '后台电费刷新',
              detail: '${merged.roomLabel} 已更新',
            );
          }
        } catch (error) {
          updated.add(memo);
          failures.add(_cleanError(error));
          _diagnostics?.add(
            step: '后台电费刷新失败',
            detail: '${memo.roomLabel}：${_cleanError(error)}',
            isError: true,
          );
        }
      }
      if (succeeded > 0) {
        await prefs.setString(
          key(SettingsRepository.dormEnergyMemosStorageKey),
          DormEnergyMemo.encodeList(DormEnergyMemo.dedupe(updated)),
        );
      }
      if (failures.isNotEmpty && succeeded == 0) {
        return DormEnergyBackgroundOutcome(
          status: DormEnergyBackgroundStatus.failed,
          message: failures.join('；'),
          memos: updated,
        );
      }
      if (failures.isNotEmpty) {
        return DormEnergyBackgroundOutcome(
          status: DormEnergyBackgroundStatus.updated,
          message: failures.join('；'),
          memos: updated,
        );
      }
      return DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.updated,
        memos: updated,
      );
    } finally {
      // 失败也记本时段：一个时段只尝试一次，避免每 15 分钟重试到触发风控。
      // 时段标记也按学号分档，一个账号刷新过不阻塞另一个账号。
      await prefs.setString(slotStorageKey, slotKey);
    }
  }

  Future<DormEnergyMemo?> _refreshOne(
    DormEnergyMemo memo,
    PreferencesService prefs,
    String accountId,
  ) async {
    switch (memo.campus) {
      case DormEnergyCampus.nanjing:
        final custom = _refreshNanjing;
        if (custom != null) return custom(memo);
        return _fetchNanjing(memo);
      case DormEnergyCampus.jiangyin:
        // 摘要 key 就是江阴登录房号；旧版摘要没有 key 时退回旧的单宿舍键。
        final fallbackKey = SettingsRepository.dormEnergyAccountKey(
          SettingsRepository.jiangyinDormRoomStorageKey,
          accountId,
        );
        final roomNo = memo.key.isNotEmpty
            ? memo.key
            : (prefs.getString(fallbackKey) ?? '');
        return _fetchJiangyinWithDefault(roomNo, memo);
    }
  }

  String _cleanError(Object error) {
    return error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceFirst('DormEnergyException: ', '');
  }

  Future<DormEnergyMemo?> _fetchNanjing(DormEnergyMemo memo) async {
    final service = EcardEnergyService(
      sessionPersistence: _sessionPersistence,
      diagnostics: _diagnostics,
    );
    final room = DormEnergyMemo.nanjingRoomFromKey(memo.key) ??
        await service.loadBoundRoom();
    if (room == null) return null;
    final reading = await service.loadReading(room);
    return DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: DormEnergyCampus.nanjingRoomLabel(
        buildingLabel: _label(room.building),
        roomLabel: room.roomLabel,
      ),
      balance: reading.balanceKwh,
      key: DormEnergyMemo.nanjingKey(room),
    );
  }

  Future<DormEnergyMemo?> _fetchJiangyinWithDefault(
    String roomNo,
    DormEnergyMemo memo,
  ) async {
    final normalized = roomNo.trim();
    if (normalized.isEmpty) return null;
    final custom = _refreshJiangyin;
    if (custom != null) return custom(normalized);

    final service = YffEnergyService();
    try {
      final token = await service.login(normalized);
      final room = await service.fetchRoom(token, normalized);
      return DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: DormEnergyCampus.jiangyinRoomLabel(room.roomNo),
        balance: room.balance,
        key: normalized,
      );
    } finally {
      service.close();
    }
  }

  String _slotKey(DateTime now, String slot) {
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day:$slot';
  }

  String _label(String raw) {
    final index = raw.indexOf('&');
    return index < 0 ? raw : raw.substring(index + 1);
  }
}
