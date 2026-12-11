import 'dart:convert';

import '../models/saved_account.dart';

/// 本机最多保留多少个账号。
///
/// 上限的意义不是磁盘空间，而是防止列表无限增长把界面撑坏：一次登录成功就
/// 追加一条的话，换过的每个学号都会留在列表里。8 个足够覆盖「本人 + 家长 +
/// 同学借设备」这类真实场景（参考 CloudTune 的 32、Chrome 的 30，但那类产品
/// 是浏览器 / 音乐库，账号数远多于课程表）。
const int maxSavedAccounts = 8;

/// 多账号存档的完整状态。
///
/// 这个类只做纯计算：解码、编码、增删、排序。落盘在
/// [AccountVaultStore] 里，界面只读这里给的结果。把「怎么算」与「存哪儿」
/// 分开，是为了能用普通单元测试把边界钉死——凭据相关的逻辑不适合只靠
/// 手工点击验证。
class AccountVaultState {
  const AccountVaultState({
    this.accounts = const <SavedAccount>[],
    this.activeStudentId,
  });

  static const AccountVaultState empty = AccountVaultState();

  final List<SavedAccount> accounts;

  /// 当前登录中的学号。退出登录后置空，但记录仍留在 [accounts] 里——这是
  /// 「退出登录」与「从本机移除」的分界线。
  final String? activeStudentId;

  bool get isEmpty => accounts.isEmpty;

  SavedAccount? find(String studentId) {
    for (final account in accounts) {
      if (account.studentId == studentId) return account;
    }
    return null;
  }

  /// 界面用的顺序：当前账号置顶，其余按最近使用时间倒序。
  ///
  /// 当前账号永远第一条，用户不必在列表里找「我现在是谁」；其余按最近用过
  /// 的排在前面，与 Chrome、网易云音乐这类产品的账号列表一致。
  List<SavedAccount> get sorted {
    final list = [...accounts];
    list.sort((a, b) {
      final aActive = a.studentId == activeStudentId;
      final bActive = b.studentId == activeStudentId;
      if (aActive != bActive) return aActive ? -1 : 1;
      final aUsed = a.lastUsedAt ?? a.savedAt;
      final bUsed = b.lastUsedAt ?? b.savedAt;
      final byUsed = bUsed.compareTo(aUsed);
      if (byUsed != 0) return byUsed;
      return a.studentId.compareTo(b.studentId);
    });
    return List<SavedAccount>.unmodifiable(list);
  }

  /// 记录一条账号；同一学号已在列表里时更新它，不产生重复。
  ///
  /// 同号再次登录时：密码以新值为准（用户可能改过密码），姓名以新值为准
  /// （旧版本可能没存到），[SavedAccount.savedAt] 保留最早那次，便于回答
  /// 「这个账号在本机存了多久」。
  AccountVaultState upsert(SavedAccount account, {bool makeActive = true}) {
    final existing = find(account.studentId);
    final merged = existing == null
        ? account
        : existing.copyWith(
            passwordToken: account.passwordToken.isEmpty
                ? existing.passwordToken
                : account.passwordToken,
            isGraduateAccount: account.isGraduateAccount,
            savedAt: existing.savedAt,
            lastUsedAt: account.lastUsedAt ?? existing.lastUsedAt,
            name: account.name.trim().isEmpty ? existing.name : account.name,
          );
    final next = <SavedAccount>[
      for (final item in accounts)
        if (item.studentId != account.studentId) item,
      merged,
    ];
    return AccountVaultState(
      accounts: _trim(
        next,
        activeStudentId: makeActive ? merged.studentId : activeStudentId,
      ),
      activeStudentId: makeActive ? merged.studentId : activeStudentId,
    );
  }

  /// 从本机移除一条记录。不会顺手切换当前账号：移除当前账号后由调用方
  /// 决定是退出登录还是保持原状。
  AccountVaultState without(String studentId) {
    return AccountVaultState(
      accounts: [
        for (final item in accounts)
          if (item.studentId != studentId) item,
      ],
      activeStudentId: activeStudentId == studentId ? null : activeStudentId,
    );
  }

  AccountVaultState withActive(String? studentId) {
    if (studentId != null && find(studentId) == null) return this;
    return AccountVaultState(accounts: accounts, activeStudentId: studentId);
  }

  /// 更新姓名（登录同步后回填），找不到记录时原样返回。
  AccountVaultState withName(String studentId, String name) {
    final target = find(studentId);
    if (target == null || name.trim().isEmpty) return this;
    return upsert(target.copyWith(name: name), makeActive: false);
  }

  /// 超出上限时丢掉最久没用的账号，保留本次置为当前的那一条。
  ///
  /// 「当前」指的是**这次 upsert 之后**的当前账号（`makeActive` 为真时就是新
  /// 账号）：用户正在用的账号被静默踢出列表是最糟的体验。因此换到新账号时，
  /// 原来的当前账号已经不再是当前，它一旦最久没用，就会按规则被淘汰。
  static List<SavedAccount> _trim(
    List<SavedAccount> list, {
    required String? activeStudentId,
  }) {
    if (list.length <= maxSavedAccounts) return list;
    final sortedByUse = [...list]
      ..sort((a, b) {
        final aUsed = a.lastUsedAt ?? a.savedAt;
        final bUsed = b.lastUsedAt ?? b.savedAt;
        return aUsed.compareTo(bUsed);
      });
    final removed = <String>{};
    for (final candidate in sortedByUse) {
      if (list.length - removed.length <= maxSavedAccounts) break;
      if (candidate.studentId == activeStudentId) continue;
      removed.add(candidate.studentId);
    }
    return [
      for (final item in list)
        if (!removed.contains(item.studentId)) item,
    ];
  }

  String encode() {
    return jsonEncode({
      'v': 1,
      if (activeStudentId != null) 'active': activeStudentId,
      'accounts': [for (final account in accounts) account.toJson()],
    });
  }

  /// 解析存档。整份损坏当作没有存档；单条损坏只丢那一条。
  static AccountVaultState decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return empty;
    Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (_) {
      return empty;
    }
    if (parsed is! Map) return empty;
    final rawAccounts = parsed['accounts'];
    if (rawAccounts is! List) return empty;
    final accounts = <SavedAccount>[];
    final seen = <String>{};
    for (final item in rawAccounts) {
      final account = SavedAccount.fromJson(item);
      if (account == null) continue;
      if (!seen.add(account.studentId)) continue;
      accounts.add(account);
    }
    final active = parsed['active']?.toString().trim();
    final activeStudentId = active == null || active.isEmpty ? null : active;
    return AccountVaultState(
      accounts: accounts,
      // 当前账号必须真的在列表里，否则界面会出现「置顶的是个不存在的学号」。
      activeStudentId: accounts.any((a) => a.studentId == activeStudentId)
          ? activeStudentId
          : null,
    );
  }
}
