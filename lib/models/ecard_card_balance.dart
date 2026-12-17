/// 校园卡余额（一卡通平台 `queryCurrentCard` / `queryCard` 接口）。
///
/// 网页「卡账户余额」= `db_balance + unsettle_amount`，
/// 「电子账户余额」= `elec_accamt`，接口金额单位都是分。
/// 这里统一按分保存并在展示时换算成元，避免浮点误差。
class EcardCardBalance {
  const EcardCardBalance({
    required this.cardAccountCents,
    required this.electronicAccountCents,
  });

  /// 卡账户余额（分）：主账户余额 + 未结算金额。
  final int cardAccountCents;

  /// 电子账户余额（分）：电控账户余额。
  final int electronicAccountCents;

  /// 页面展示的余额合计（分）。
  int get totalCents => cardAccountCents + electronicAccountCents;

  /// 合计金额（元），保留两位小数的文本，如 `8.90`。
  String get totalText => (totalCents / 100).toStringAsFixed(2);

  /// 界面主文案，沿用原有格式：`余额8.90元`。
  String get displayText => '余额$totalText元';

  /// 解析 `data.card` 列表里的第一张可用卡（`acc_status == 0`）。
  ///
  /// 字段缺失按 0 处理；响应里可能带有身份证号、手机号等字段，
  /// 这里只取余额字段，其余内容不保留、不输出。
  static EcardCardBalance? fromResponse(Map<String, dynamic> payload) {
    final data = payload['data'];
    if (data is! Map) return null;
    final cards = data['card'];
    if (cards is! List) return null;
    for (final raw in cards) {
      if (raw is! Map) continue;
      if (_intOf(raw['acc_status']) != 0) continue;
      return EcardCardBalance(
        cardAccountCents:
            _intOf(raw['db_balance']) + _intOf(raw['unsettle_amount']),
        electronicAccountCents: _intOf(raw['elec_accamt']),
      );
    }
    return null;
  }

  static int _intOf(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    return 0;
  }
}
