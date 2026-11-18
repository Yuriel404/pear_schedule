/// 设置页「主题色」的预设种子色。
///
/// 值是**不透明 ARGB**，与 `SettingsRepository.themeSeedColor` 的存档格式一致，
/// 最终喂给 `ColorScheme.fromSeed`。刻意避开太灰或太亮的颜色：fromSeed 会按
/// 这颗种子生成整套 tonal palette，两端的颜色会让 primary/onPrimary 对比度不够。
///
/// 只是数据，不依赖 Flutter，方便测试直接遍历校验唯一性与合法性。
const List<({String label, int value})> themePresetColors = [
  (label: '靛蓝', value: 0xFF4F6BC7),
  (label: '海蓝', value: 0xFF2E7DD1),
  (label: '青绿', value: 0xFF00838F),
  (label: '草绿', value: 0xFF3D9142),
  (label: '琥珀', value: 0xFFEF6C00),
  (label: '朱红', value: 0xFFD32F2F),
  (label: '玫红', value: 0xFFC2185B),
  (label: '紫罗兰', value: 0xFF7B3FB5),
  (label: '蓝灰', value: 0xFF546E7A),
];
