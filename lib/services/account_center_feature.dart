/// 云端账号（梨课程账号中心）功能开关。
///
/// 本版本暂停 `auth2.njust.store` / `verify.njust.store` 相关入口与自动流程，
/// 实现代码保持原样。后续恢复时把默认值改回 `true`，或构建/测试时传入
/// `--dart-define=ENABLE_ACCOUNT_CENTER=true`。
const bool kAccountCenterEnabled = bool.fromEnvironment(
  'ENABLE_ACCOUNT_CENTER',
  defaultValue: false,
);
