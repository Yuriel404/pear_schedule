import 'account_vault.dart';
import 'preferences_service.dart';

/// 多账号存档的落盘位置。
///
/// 与旧版的单账号凭据（`saved_username` / `saved_password`）共用同一个
/// [PreferencesService]，但**不复用它们的键**：那两个键仍然只表示「当前账号
/// 可用于自动登录的凭据」，退出登录时会被清掉；而这里的列表要跨退出登录
/// 存活，否则「切换账号」就没有意义。两份数据的生命周期不同，不能合并。
class AccountVaultStore {
  AccountVaultStore(this._storage);

  /// 存档键。版本号进键名，将来改结构时不必写就地迁移。
  static const String storageKey = 'saved_accounts_v1';

  final PreferencesService _storage;

  Future<AccountVaultState> read() async {
    try {
      final prefs = await _storage.open();
      return AccountVaultState.decode(prefs.getString(storageKey));
    } catch (_) {
      // 存储不可用时当作没有存档：只影响列表，不影响登录。
      return AccountVaultState.empty;
    }
  }

  Future<void> write(AccountVaultState state) async {
    try {
      final prefs = await _storage.open();
      if (state.isEmpty) {
        // 空列表不落盘，避免留下一个 `{"accounts":[]}` 的空壳。
        await prefs.remove(storageKey);
        return;
      }
      await prefs.setString(storageKey, state.encode());
    } catch (_) {
      // 写失败只影响下次切换，不影响本次登录。
    }
  }
}
