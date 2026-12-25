/// 宿舍电费（一卡通电控缴费）的数据模型。
///
/// 接口契约见 `docs/一卡通电费查询设计.md`。这里只做纯数据与纯函数，
/// 不发请求，方便单测。
library;

/// 电费树的四级。接口用 `campus` / `building` / `floor` / `room` 作为键。
enum DormLevel {
  campus('campus', 0),
  building('building', 1),
  floor('floor', 2),
  room('room', 3);

  const DormLevel(this.code, this.index0);

  /// 接口里的键名，也是 sceneinfo 里的键名。
  final String code;

  /// 接口的 level 参数。选中第 n 级后，下一次请求传 level = n + 1。
  final int index0;

  static DormLevel? fromCode(String code) {
    for (final value in DormLevel.values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// 某一级的候选节点。
///
/// [value] 是服务端给的完整值，形如 `270&27舍 孝陵卫校区`。
/// **请求时必须原样传完整值**，只传 `270` 会返回 500。
class DormNode {
  const DormNode({required this.name, required this.value});

  final String name;
  final String value;

  /// `270&27舍 孝陵卫校区` → `27舍 孝陵卫校区`。没有 `&` 时原样返回。
  String get label {
    final index = value.indexOf('&');
    return index < 0 ? value : value.substring(index + 1);
  }

  static DormNode? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name']?.toString() ?? '';
    final value = json['value']?.toString() ?? '';
    if (value.isEmpty) return null;
    return DormNode(name: name.isEmpty ? value : name, value: value);
  }
}

/// 一个具体宿舍房间：四级编码的完整组合。
class DormRoom {
  const DormRoom({
    required this.campus,
    required this.building,
    required this.floor,
    required this.room,
  });

  /// 四级都存服务端的完整值（含 `&` 与中文名），请求时直接回传。
  final String campus;
  final String building;
  final String floor;
  final String room;

  bool get isValid =>
      campus.isNotEmpty &&
      building.isNotEmpty &&
      floor.isNotEmpty &&
      room.isNotEmpty;

  /// 界面标题：只显示房间名，如「1307-C房间」。
  String get title => _label(room);

  /// 不含房间号的地址：校区、楼栋、楼层，如「孝陵卫校区 27舍 第13层」。
  ///
  /// 楼栋字段里常带校区后缀（`27舍 孝陵卫校区`），这里拆出校区统一放到最前面，
  /// 避免和楼层拼接后出现重复或顺序错乱。
  String get address {
    final buildingLabel = _label(building);
    var campusLabel = _label(campus);
    var buildingOnly = buildingLabel;
    final suffix = _campusFromBuilding(buildingLabel);
    if (suffix.isNotEmpty) {
      buildingOnly = buildingLabel.substring(
        0,
        buildingLabel.length - suffix.length,
      ).trim();
      if (campusLabel.isEmpty || campusLabel == '南京理工大学') {
        campusLabel = suffix;
      }
    }
    return [
      campusLabel,
      buildingOnly,
      _label(floor),
    ].where((part) => part.isNotEmpty).join(' ');
  }

  /// 完整地址：校区、楼栋、楼层、房间，如「孝陵卫校区 27舍 第13层 1307-C房间」。
  String get location => [
    address,
    _label(room),
  ].where((part) => part.isNotEmpty).join(' ');

  /// 从楼栋展示名里提取尾部的校区名（如 `29舍 孝陵卫校区` → `孝陵卫校区`）。
  static String _campusFromBuilding(String buildingLabel) {
    final index = buildingLabel.lastIndexOf('校区');
    if (index < 0) return '';
    final start = buildingLabel.lastIndexOf(' ', index);
    return buildingLabel.substring(start + 1).trim();
  }

  String get roomLabel => _label(room);

  /// 房间内的套间拆分，如 `1307-C房间` → `C房间`；不是套间时返回空串。
  ///
  /// 学校宿舍是套间式的，同一层有 `1307-A房间`、`1307-B房间`、`1307-C房间`
  /// 和 `1307客厅`，各有独立电表。单独把后缀提出来，界面上比整串更好认。
  String get suiteSuffix {
    final label = roomLabel;
    final dash = label.lastIndexOf('-');
    return dash < 0 ? '' : label.substring(dash + 1);
  }

  Map<String, String> toPayload() => {
    'campus': campus,
    'building': building,
    'floor': floor,
    'room': room,
  };

  static String _label(String value) {
    final index = value.indexOf('&');
    return index < 0 ? value : value.substring(index + 1);
  }

  /// 从 `singleFeeitem` 顶层 `sceneinfo` 解析。
  ///
  /// 格式：`campus:0&南京理工大学#南京理工大学;building:270&...#...;floor:...;room:...`。
  /// 缺任意一级都返回 null——半套房间绑不上，也不能拿去查询。
  static DormRoom? fromScene(String? scene) {
    if (scene == null || scene.trim().isEmpty) return null;
    final values = <String, String>{};
    for (final segment in scene.split(';')) {
      final colon = segment.indexOf(':');
      if (colon <= 0) continue;
      final key = segment.substring(0, colon).trim();
      final rest = segment.substring(colon + 1);
      final hash = rest.indexOf('#');
      final value = (hash < 0 ? rest : rest.substring(0, hash)).trim();
      if (value.isNotEmpty) values[key] = value;
    }
    final room = DormRoom(
      campus: values['campus'] ?? '',
      building: values['building'] ?? '',
      floor: values['floor'] ?? '',
      room: values['room'] ?? '',
    );
    return room.isValid ? room : null;
  }

  /// 生成写入 `sceneBind/add` 的 `sceneinfo`。
  ///
  /// `#` 后面是给前端显示的短名，服务端只用于展示。
  String toScene() {
    final parts = <String>[];
    for (final entry in toPayload().entries) {
      parts.add('${entry.key}:${entry.value}#${_label(entry.value)}');
    }
    return parts.join(';');
  }
}

/// 一次抄表读数。
class DormReading {
  const DormReading({
    required this.balanceKwh,
    required this.readAt,
    required this.rawText,
    required this.room,
  });

  /// 剩余电量，单位度。解析失败为 null。
  final double? balanceKwh;

  /// 抄表时间原文，如 `2026-11-24 14:10:44`。
  final String readAt;

  /// 服务端原始文案，解析失败时兜底展示。
  final String rawText;

  final DormRoom room;

  /// 从 `getThirdData` 的 IEC 响应解析。
  ///
  /// 结构：`map.showData.信息` = 「当前房间剩余电量为447.12度,抄表时间2026-11-24 14:10:44」。
  static DormReading fromIecResponse(
    Map<String, dynamic> payload,
    DormRoom room,
  ) {
    final map = payload['map'];
    final showData = map is Map ? map['showData'] : null;
    var text = '';
    if (showData is Map) {
      text = (showData['信息'] ?? showData['info'] ?? '').toString();
    }
    final balanceMatch = RegExp(r'剩余电量为\s*(-?[\d.]+)\s*度').firstMatch(text);
    final timeMatch = RegExp(r'抄表时间\s*([\d\-: ]+)').firstMatch(text);
    return DormReading(
      balanceKwh: balanceMatch == null
          ? null
          : double.tryParse(balanceMatch.group(1) ?? ''),
      readAt: timeMatch?.group(1)?.trim() ?? '',
      rawText: text,
      room: room,
    );
  }
}
