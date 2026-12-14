import 'dart:convert';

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
    this.memo,
  });

  final DormEnergyBackgroundStatus status;
  final String message;
  final DormEnergyMemo? memo;

  bool get updated => status == DormEnergyBackgroundStatus.updated;
  bool get failed => status == DormEnergyBackgroundStatus.failed;
}

/// 后台刷新「已记住」的宿舍电费。
///
/// 频率由 [slotFor] 决定：每天两个时段，各最多一次——上午 06:00–11:59、
/// 晚上 18:00–23:59。WorkManager 每 15 分钟醒来一次，但只有落在时段里的
/// 第一次会真的发请求；同一时段之后的唤醒直接跳过，因此一天最多两次。
///
/// 不轮询、不精确到分钟：后台任务本来就要服从系统的省电调度。
class DormEnergyBackgroundRefresher {
  DormEnergyBackgroundRefresher({
    required PreferencesService storage,
    required SessionPersistence sessionPersistence,
    DiagnosticSink? diagnostics,
    DateTime Function()? now,
    Future<DormEnergyMemo?> Function()? refreshNanjing,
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
  final Future<DormEnergyMemo?> Function()? _refreshNanjing;
  final Future<DormEnergyMemo?> Function(String roomNo)? _refreshJiangyin;

  static const String lastSlotStorageKey = 'dorm_energy_background_last_slot';

  /// 当前时间属于哪个刷新时段；不在两个时段内返回 null。
  static String? slotFor(DateTime now) {
    if (now.hour >= 6 && now.hour < 12) return 'am';
    if (now.hour >= 18 && now.hour < 24) return 'pm';
    return null;
  }

  /// 后台 isolate 里不经过 SettingsRepository，直接读摘要判断有没有目标。
  Future<DormEnergyMemo?> readMemo() async {
    final prefs = await _storage.open();
    return DormEnergyMemo.fromJsonString(
      prefs.getString(SettingsRepository.dormEnergyMemoStorageKey),
    );
  }

  Future<DormEnergyBackgroundOutcome> refreshIfDue() async {
    final prefs = await _storage.open();
    final memo = DormEnergyMemo.fromJsonString(
      prefs.getString(SettingsRepository.dormEnergyMemoStorageKey),
    );
    if (memo == null) {
      return const DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.disabled,
      );
    }

    final now = _now();
    final slot = slotFor(now);
    if (slot == null) {
      return const DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.skipped,
        message: '不在电费刷新时段',
      );
    }
    final slotKey = _slotKey(now, slot);
    if (prefs.getString(lastSlotStorageKey) == slotKey) {
      return const DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.skipped,
        message: '本时段已刷新',
      );
    }

    DormEnergyMemo? updated;
    try {
      updated = switch (memo.campus) {
        DormEnergyCampus.nanjing => await (_refreshNanjing ?? _fetchNanjing)(),
        DormEnergyCampus.jiangyin => await _fetchJiangyinWithDefault(
          prefs.getString(SettingsRepository.jiangyinDormRoomStorageKey) ?? '',
        ),
      };
      if (updated == null) {
        return const DormEnergyBackgroundOutcome(
          status: DormEnergyBackgroundStatus.skipped,
          message: '没有可查询的宿舍',
        );
      }
      await prefs.setString(
        SettingsRepository.dormEnergyMemoStorageKey,
        jsonEncode(updated.toJson()),
      );
      _diagnostics?.add(step: '后台电费刷新', detail: '${updated.roomLabel} 已更新');
      return DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.updated,
        memo: updated,
      );
    } catch (error) {
      final message = error
          .toString()
          .replaceFirst('Exception: ', '')
          .replaceFirst('DormEnergyException: ', '');
      _diagnostics?.add(step: '后台电费刷新失败', detail: message, isError: true);
      return DormEnergyBackgroundOutcome(
        status: DormEnergyBackgroundStatus.failed,
        message: message,
      );
    } finally {
      // 失败也记本时段：一个时段只尝试一次，避免每 15 分钟重试到触发风控。
      await prefs.setString(lastSlotStorageKey, slotKey);
    }
  }

  Future<DormEnergyMemo?> _fetchNanjing() async {
    final service = EcardEnergyService(
      sessionPersistence: _sessionPersistence,
      diagnostics: _diagnostics,
    );
    final room = await service.loadBoundRoom();
    if (room == null) return null;
    final reading = await service.loadReading(room);
    return DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: DormEnergyCampus.nanjingRoomLabel(
        buildingLabel: _label(room.building),
        roomLabel: room.roomLabel,
      ),
      balance: reading.balanceKwh,
    );
  }

  Future<DormEnergyMemo?> _fetchJiangyinWithDefault(String roomNo) async {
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
