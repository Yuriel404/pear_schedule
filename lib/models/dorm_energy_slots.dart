import 'dart:convert';

import 'dorm_energy_memo.dart';

/// 一个校区在宿舍电费页上「宿舍一 / 宿舍二」两个槽位的选择。
///
/// 槽位存的是 [DormEnergyMemo.storageIdentity]（南京四级 key 或江阴登录号），
/// null 表示该槽位没有选择。南京的宿舍一若为 null，表示沿用一卡通「我的房间」
/// （系统绑定）；用户主动编辑后才会写本地选择，不会改系统绑定。
class DormEnergyCampusSlots {
  const DormEnergyCampusSlots({this.slot1, this.slot2});

  final String? slot1;
  final String? slot2;

  bool get isEmpty => slot1 == null && slot2 == null;

  DormEnergyCampusSlots copyWith({
    String? Function()? slot1,
    String? Function()? slot2,
  }) => DormEnergyCampusSlots(
    slot1: slot1 == null ? this.slot1 : slot1(),
    slot2: slot2 == null ? this.slot2 : slot2(),
  );

  Map<String, Object?> toJson() => {
    if (slot1 != null) 'slot1': slot1,
    if (slot2 != null) 'slot2': slot2,
  };

  static DormEnergyCampusSlots fromJson(Object? raw) {
    if (raw is! Map) return const DormEnergyCampusSlots();
    String? pick(Object? value) {
      final text = value?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    }

    return DormEnergyCampusSlots(slot1: pick(raw['slot1']), slot2: pick(raw['slot2']));
  }
}

/// 南京与江阴两个校区各自的「宿舍一 / 宿舍二」槽位。
class DormEnergySlots {
  const DormEnergySlots({
    this.nanjing = const DormEnergyCampusSlots(),
    this.jiangyin = const DormEnergyCampusSlots(),
  });

  final DormEnergyCampusSlots nanjing;
  final DormEnergyCampusSlots jiangyin;

  bool get isEmpty => nanjing.isEmpty && jiangyin.isEmpty;

  DormEnergyCampusSlots forCampus(DormEnergyCampus campus) =>
      campus == DormEnergyCampus.nanjing ? nanjing : jiangyin;

  /// 某个 [identity] 是否被某个槽位占用（用于切换选择前的去重）。
  bool contains(DormEnergyMemo memo) =>
      [nanjing.slot1, nanjing.slot2, jiangyin.slot1, jiangyin.slot2]
          .any((id) => id == memo.storageIdentity);

  DormEnergySlots withCampus(
    DormEnergyCampus campus,
    DormEnergyCampusSlots slots,
  ) => campus == DormEnergyCampus.nanjing
      ? DormEnergySlots(nanjing: slots, jiangyin: jiangyin)
      : DormEnergySlots(nanjing: nanjing, jiangyin: slots);

  Map<String, Object?> toJson() => {
    if (!nanjing.isEmpty) 'nanjing': nanjing.toJson(),
    if (!jiangyin.isEmpty) 'jiangyin': jiangyin.toJson(),
  };

  static DormEnergySlots fromJsonString(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return const DormEnergySlots();
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return const DormEnergySlots();
      return DormEnergySlots(
        nanjing: DormEnergyCampusSlots.fromJson(decoded['nanjing']),
        jiangyin: DormEnergyCampusSlots.fromJson(decoded['jiangyin']),
      );
    } on FormatException {
      return const DormEnergySlots();
    }
  }

  String encode() => jsonEncode(toJson());
}
