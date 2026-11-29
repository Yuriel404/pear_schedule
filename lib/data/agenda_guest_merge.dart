import '../repositories/agenda_repository.dart';
import '../services/preferences_service.dart';

/// 「游客日程是否并入本账号」的判定与执行。
///
/// 抽出来是为了能单独测试：这段逻辑决定要不要打扰用户，判错的代价是每次
/// 冷启动都弹一次窗，或者干脆永远不弹、游客数据被搁置。
class AgendaGuestMergePolicy {
  AgendaGuestMergePolicy({
    required PreferencesService storage,
    required AgendaRepository repository,
  }) : _storage = storage,
       _repository = repository;

  final PreferencesService _storage;
  final AgendaRepository _repository;

  /// 某个学号的「已询问」标记键。
  ///
  /// 按账号存：A 同学选过「暂不并入」，不影响 B 同学看到提示。
  static String promptedKeyOf(String accountId) =>
      'agenda_guest_merge_prompted_$accountId';

  /// 是否需要提示。
  ///
  /// 三个条件同时成立才会提示：目标是正式学号、这个学号没问过、游客分区还有
  /// 未删除的条目。演示分区与游客分区自身永远不问。
  Future<bool> shouldPrompt(String accountId) async {
    if (!_isStudentAccount(accountId)) return false;
    final preferences = await _storage.open();
    if (preferences.getBool(promptedKeyOf(accountId)) ?? false) return false;
    final pending = await _repository.liveEntryCount(AgendaAccounts.guest);
    return pending > 0;
  }

  /// 记录「已询问」。用户选「暂不并入」也记，避免每次冷启动重复打扰；
  /// 游客数据保持原样，不做任何清理。
  Future<void> markPrompted(String accountId) async {
    if (!_isStudentAccount(accountId)) return;
    final preferences = await _storage.open();
    await preferences.setBool(promptedKeyOf(accountId), true);
  }

  /// 执行合并：把游客分区的条目并入 [accountId]，并记录已询问。
  Future<int> merge(String accountId) async {
    final merged = await _repository.mergeGuestIntoAccount(accountId);
    await markPrompted(accountId);
    return merged;
  }

  bool _isStudentAccount(String accountId) =>
      accountId != AgendaAccounts.guest && accountId != AgendaAccounts.demo;
}
