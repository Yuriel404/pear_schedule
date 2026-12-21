import 'dart:convert';

/// 宿舍电费「记住该宿舍」后写入存档的一张摘要。
///
/// 应用中心与校区卡只拿它拼副标题，不发请求；余额仍以进入页面后的接口结果
/// 为准。南京与江阴由两套系统管理，所以校区和房间标签一起存。
class DormEnergyMemo {
  const DormEnergyMemo({
    required this.campus,
    required this.roomLabel,
    required this.balance,
  });

  final DormEnergyCampus campus;

  /// 卡片上展示的房间，如「27舍1307-C」「10舍103」。
  final String roomLabel;

  /// 南京是剩余电量（度），江阴是余额（元）；接口没给数值时为 null。
  final double? balance;

  String get unit => campus == DormEnergyCampus.nanjing ? '度' : '元';

  String get balanceText => balance == null ? '--' : _trimNumber(balance!);

  /// 应用中心与校区卡的副标题，如「27舍1307-C 余额 447.12 度」。
  String get summary => '$roomLabel 余额 $balanceText $unit';

  Map<String, Object?> toJson() => {
    'campus': campus.storageValue,
    'room': roomLabel,
    'balance': balance,
  };

  static DormEnergyMemo? fromJsonString(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map) return null;
      final campus = DormEnergyCampus.fromStorageValue(
        json['campus']?.toString(),
      );
      final room = json['room']?.toString().trim() ?? '';
      final balance = _toDouble(json['balance']);
      if (campus == null || room.isEmpty) return null;
      return DormEnergyMemo(campus: campus, roomLabel: room, balance: balance);
    } on FormatException {
      return null;
    }
  }

  static double? _toDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  static String _trimNumber(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }
}

enum DormEnergyCampus {
  nanjing('nanjing'),
  jiangyin('jiangyin');

  const DormEnergyCampus(this.storageValue);

  final String storageValue;

  static DormEnergyCampus? fromStorageValue(String? value) {
    for (final campus in values) {
      if (campus.storageValue == value) return campus;
    }
    return null;
  }

  /// 从一卡通房间的标题中取一个短标签，如「27舍1307-C」。
  ///
  /// 原始标题形如「1307-C房间 27舍 孝陵卫校区」，卡片放不下整串。
  static String nanjingRoomLabel({
    required String buildingLabel,
    required String roomLabel,
  }) {
    final building = buildingLabel.split(' ').first.trim();
    final room = roomLabel.replaceAll('房间', '').trim();
    final label = '$building$room';
    return label.isEmpty ? roomLabel : label;
  }

  /// 江阴接口的宿舍号是 `10-103`；卡片上显示成「10舍103」。
  static String jiangyinRoomLabel(String roomNo) {
    final match = RegExp(r'^(\d+)-(\d+)$').firstMatch(roomNo.trim());
    if (match == null) return roomNo.trim();
    return '${match.group(1)}舍${match.group(2)}';
  }
}

/// 点击「宿舍电费」时默认打开的校区。
///
/// 只绑定一个校区时直接进入该校区；两个都绑定或都没绑定返回 null，
/// 交给校区选择页让用户自己选，不做额外判断或提示。
DormEnergyCampus? resolveDefaultDormEnergyCampus({
  required bool nanjingKnown,
  required bool jiangyinBound,
}) {
  if (nanjingKnown == jiangyinBound) return null;
  return nanjingKnown ? DormEnergyCampus.nanjing : DormEnergyCampus.jiangyin;
}
