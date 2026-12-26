import 'dart:convert';

import 'dorm_energy.dart';

/// 宿舍电费「添加到个人页面」后写入存档的一条摘要。
///
/// 个人页与校区卡只拿它拼文字，不发请求；余额仍以进入页面后的接口结果
/// 为准。南京与江阴由两套系统管理，所以校区、房间标签与查询标识一起存。
///
/// [key] 是这条摘要在列表里的唯一标识：
/// - 南京：四级地址串（`campus|building|floor|room` 的服务端原值），
///   换楼层、换房间号就是另一条；客厅与 C 房间的 room 值不同，能并存。
/// - 江阴：查询用的宿舍号（如 `10103`、`教师公寓01103`）。
class DormEnergyMemo {
  const DormEnergyMemo({
    required this.campus,
    required this.roomLabel,
    required this.balance,
    this.key = '',
  });

  final DormEnergyCampus campus;

  /// 卡片上展示的房间，如「27舍1307-C」「10舍103」。
  final String roomLabel;

  /// 南京是剩余电量（度），江阴是余额（元）；接口没给数值时为 null。
  final double? balance;

  /// 列表内唯一标识；旧存档没有该字段时为空串。
  final String key;

  String get unit => campus == DormEnergyCampus.nanjing ? '度' : '元';

  String get balanceText => balance == null ? '--' : _trimNumber(balance!);

  /// 单条摘要，如「27舍1307-C 余额 447.12 度」。
  String get summary => '$roomLabel 余额 $balanceText $unit';

  /// 个人页一行的主文字，如「27舍1307-C 447.12 度」。
  String get inlineSummary => '$roomLabel $balanceText $unit';

  /// 同一条摘要的身份：优先 [key]，老数据退回校区 + 房间名。
  ///
  /// 江阴的 key 就是登录宿舍号；南京的 key 是四级服务端原值。
  String get identity => key.isNotEmpty ? key : '${campus.storageValue}:$roomLabel';

  /// 摘要存储/去重用的全局标识。
  String get storageIdentity => '${campus.storageValue}:${key.isNotEmpty ? key : roomLabel}';

  /// 同一间宿舍的身份：校区 + 房间名（如 `nanjing:29舍802客厅`）。
  ///
  /// 旧版存档没有 [key]，刷新后才会补上；靠房间名也能和新写出的条目对上。
  String get roomIdentity => '${campus.storageValue}:$roomLabel';

  DormEnergyMemo copyWith({double? balance}) => DormEnergyMemo(
    campus: campus,
    roomLabel: roomLabel,
    balance: balance,
    key: key,
  );

  /// 复制并指定 [key]；用于把内存态身份写回刷新结果。
  DormEnergyMemo withKey(String key) => DormEnergyMemo(
    campus: campus,
    roomLabel: roomLabel,
    balance: balance,
    key: key,
  );

  Map<String, Object?> toJson() => {
    'campus': campus.storageValue,
    'room': roomLabel,
    'balance': balance,
    if (key.isNotEmpty) 'key': key,
  };

  static DormEnergyMemo? _fromMap(Object? json) {
    if (json is! Map) return null;
    final campus = DormEnergyCampus.fromStorageValue(
      json['campus']?.toString(),
    );
    final room = json['room']?.toString().trim() ?? '';
    if (campus == null || room.isEmpty) return null;
    return DormEnergyMemo(
      campus: campus,
      roomLabel: room,
      balance: _toDouble(json['balance']),
      key: json['key']?.toString().trim() ?? '',
    );
  }

  /// 单条摘要的 JSON；旧版 `dorm_energy_memo` 存档的读取入口。
  static DormEnergyMemo? fromJsonString(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    try {
      return _fromMap(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  /// 多条摘要：既接受新版的数组，也接受旧版的单条对象。
  ///
  /// 新版存档是 JSON 数组；旧版是单个对象。解析失败或空列表返回 null，
  /// 表示「没有记住任何宿舍」。
  static List<DormEnergyMemo>? listFromJsonString(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return null;
    }
    final list = <DormEnergyMemo>[];
    if (decoded is List) {
      for (final item in decoded) {
        final memo = _fromMap(item);
        if (memo != null) _addDeduped(list, memo);
      }
    } else if (decoded is Map) {
      final memo = _fromMap(decoded);
      if (memo != null) list.add(memo);
    }
    return list.isEmpty ? null : list;
  }

  /// 同一间房同时有带 key 与不带 key 的条目时合并为一条。
  static void _addDeduped(List<DormEnergyMemo> list, DormEnergyMemo memo) {
    final index = list.indexWhere(
      (item) => item.roomIdentity == memo.roomIdentity,
    );
    if (index < 0) {
      list.add(memo);
      return;
    }
    final existing = list[index];
    // 优先保留带 key 的那条；都没有 key 时保留后写入的（余额更新）。
    if (existing.key.isEmpty || memo.key.isNotEmpty) list[index] = memo;
  }

  static String encodeList(List<DormEnergyMemo> list) =>
      jsonEncode([for (final memo in list) memo.toJson()]);

  /// 按房间名去重，保持首次出现的顺序；用于清掉旧存档与新条目并存的情况。
  static List<DormEnergyMemo> dedupe(List<DormEnergyMemo> list) {
    final result = <DormEnergyMemo>[];
    for (final memo in list) {
      _addDeduped(result, memo);
    }
    return result;
  }

  /// 把 [memo] 合并进 [current]：同房间的替换余额，否则追加。
  static List<DormEnergyMemo> upsert(
    List<DormEnergyMemo> current,
    DormEnergyMemo memo,
  ) {    final next = List<DormEnergyMemo>.of(current);
    final index = next.indexWhere(
      (item) => item.roomIdentity == memo.roomIdentity,
    );
    if (index >= 0) {
      next[index] = memo;
    } else {
      next.add(memo);
    }
    return next;
  }

  /// 从已添加列表中按 [picks] 选中顺序挑出「个人页显示」的宿舍，最多 [maxPicks] 间。
  ///
  /// [pickIds] 是 [storageIdentity] 或 [roomIdentity]（兼容旧数据）。
  /// 选中的条目已被移出已添加列表时跳过。列表为空（老版本没这个设置）时返回空，
  /// 个人页按 [empty] 显示「未设置」；升级后用户需要去电费页选一次。
  static List<DormEnergyMemo> selectedForPersonal(
    List<DormEnergyMemo> added,
    List<String> pickIds, {
    int maxPicks = 2,
  }) {
    if (added.isEmpty || pickIds.isEmpty) return const [];
    final result = <DormEnergyMemo>[];
    final seen = <String>{};
    for (final id in pickIds) {
      DormEnergyMemo? match;
      for (final memo in added) {
        if (memo.storageIdentity == id || memo.roomIdentity == id) {
          match = memo;
          break;
        }
      }
      if (match == null) continue;
      if (!seen.add(match.roomIdentity)) continue;
      result.add(match);
      if (result.length >= maxPicks) break;
    }
    return result;
  }

  /// 个人页实际显示的宿舍：用户选过就按选择；从没选过（老版本升级上来）
  /// 就默认显示已添加列表的前两间，避免升级后个人页突然空白。
  static List<DormEnergyMemo> effectiveForPersonal(
    List<DormEnergyMemo> added,
    List<String> pickIds, {
    int maxPicks = 2,
  }) {
    if (added.isEmpty) return const [];
    if (pickIds.isNotEmpty) {
      final picked = selectedForPersonal(added, pickIds, maxPicks: maxPicks);
      if (picked.isNotEmpty) return picked;
    }
    return added.take(maxPicks).toList(growable: false);
  }

  /// 南京房间的摘要标识：四级服务端完整值按 `|` 拼接。
  static String nanjingKey(DormRoom room) =>
      '${room.campus}|${room.building}|${room.floor}|${room.room}';

  /// 南京摘要的 key 是四级服务端原值，按 `|` 拼接；这里还原成 [DormRoom]。
  static DormRoom? nanjingRoomFromKey(String key) {
    final parts = key.split('|');
    if (parts.length != 4 || parts.any((part) => part.isEmpty)) return null;
    final room = DormRoom(
      campus: parts[0],
      building: parts[1],
      floor: parts[2],
      room: parts[3],
    );
    return room.isValid ? room : null;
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
