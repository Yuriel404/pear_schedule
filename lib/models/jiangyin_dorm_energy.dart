/// 江阴校区宿舍电费（`yff.njust.edu.cn`）的数据模型与纯函数。
///
/// 接口契约见 `docs/宿舍电费yff接口探测.md`。这里不发请求，方便单测。
library;

/// 江阴校区的房间信息，对应 `GET /api/Main/GetHomeData` 的 `roomList[0]`。
class JiangyinRoom {
  const JiangyinRoom({
    required this.roomNo,
    required this.account,
    required this.balance,
    required this.yesterdayKwh,
    required this.status,
    required this.statusName,
    required this.switchState,
    required this.meterOnline,
    required this.meterSn,
    required this.ownerDtsId,
    required this.updatedAt,
  });

  /// 展示用房号，服务端给 `10-103`。
  final String roomNo;

  /// 登录用的宿舍号，如 `10103`。
  final String account;

  /// 余额，单位元。
  final double balance;

  /// 昨日用电，单位度。
  final double yesterdayKwh;

  /// 原站状态码。实测 0 为「正常」，1 为「余额不足」。
  final int status;

  /// 电表状态文案，如「正常」「余额不足」。**由原站给出**，本应用不自行判断。
  final String statusName;

  /// 闸位文案，如「合闸」。
  final String switchState;

  final bool meterOnline;
  final String meterSn;

  /// 查用能时必填的房间主键。
  final String ownerDtsId;

  /// 本次读取时间。江阴接口不返回抄表时间，只能显示读取时刻。
  final DateTime updatedAt;

  /// 原站是否给出了非正常状态。
  ///
  /// 只用于把主数值标成警示色，不新增判断：原站自己会按它的口径给出「余额不足」，
  /// 例如 80.91 元也是余额不足（实测 01-101）。本地再设一个金额阈值会出现
  /// 「原站说不足、本地说充足」的矛盾，所以阈值一律交给原站。
  bool get hasWarning => status != 0;

  static JiangyinRoom? fromHomeJson(Map<String, Object?> json, String account) {
    final rooms = json['roomList'];
    if (rooms is! List || rooms.isEmpty) return null;
    final first = rooms.first;
    if (first is! Map) return null;
    final roomNo = first['roomNo']?.toString() ?? '';
    if (roomNo.isEmpty) return null;
    return JiangyinRoom(
      roomNo: roomNo,
      account: account,
      balance: _toDouble(first['balance']),
      yesterdayKwh: _toDouble(first['yestodayPowerUse']),
      status: int.tryParse(first['status']?.toString() ?? '') ?? 0,
      statusName: first['statusName']?.toString() ?? '',
      switchState: first['openOrClose']?.toString() ?? '',
      meterOnline: first['online'] == true,
      meterSn: first['meterSN']?.toString() ?? '',
      ownerDtsId: first['ownerDtsId']?.toString() ?? '',
      updatedAt: DateTime.now(),
    );
  }
}

/// 一个用能数据点。[label] 是两位日期（日曲线）或两位月份（月曲线）。
class JiangyinEnergyPoint {
  const JiangyinEnergyPoint(this.label, this.kwh);

  final String label;
  final double kwh;
}

/// 一条用能曲线。
class JiangyinEnergySeries {
  const JiangyinEnergySeries({
    required this.roomNo,
    required this.title,
    required this.total,
    required this.points,
  });

  final String roomNo;

  /// 服务端给的区间文案，如「2026年11月」。
  final String title;

  final double total;
  final List<JiangyinEnergyPoint> points;

  bool get isEmpty => points.isEmpty;

  /// 纵轴上限：最大值上浮 10%，全为 0 时给 1 避免除零。
  double get axisMax {
    if (points.isEmpty) return 1;
    var max = 0.0;
    for (final point in points) {
      if (point.kwh > max) max = point.kwh;
    }
    return max <= 0 ? 1 : max * 1.1;
  }

  static JiangyinEnergySeries fromJson(Map<String, Object?> json) {
    final raw = json['energyList'];
    final points = <JiangyinEnergyPoint>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final label = item['time']?.toString() ?? '';
        if (label.isEmpty) continue;
        points.add(JiangyinEnergyPoint(label, _toDouble(item['powerUse'])));
      }
    }
    return JiangyinEnergySeries(
      roomNo: json['roomNo']?.toString() ?? '',
      title: json['energyDate']?.toString() ?? '',
      total: _toDouble(json['totalPower']),
      points: points,
    );
  }
}

/// 一条缴费流水，对应 `POST /api/Main/GetSaleRecord` 的 `rows[]`。
class JiangyinSaleRecord {
  const JiangyinSaleRecord({
    required this.time,
    required this.money,
    required this.channel,
    required this.remark,
    required this.orderType,
  });

  final String time;

  /// 金额，单位元。退补与冲正为负。
  final double money;

  /// 渠道，如「微信」「现金」。
  final String channel;

  final String remark;

  /// 1 电，2 水。
  final int orderType;

  static JiangyinSaleRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final time = json['orderTime']?.toString() ?? '';
    if (time.isEmpty) return null;
    return JiangyinSaleRecord(
      time: time,
      money: _toDouble(json['money']),
      channel: json['buyType']?.toString() ?? '',
      remark: json['remark']?.toString() ?? '',
      orderType: int.tryParse(json['orderType']?.toString() ?? '') ?? 1,
    );
  }
}

/// 学生宿舍的房间类型。
enum JiangyinRoomKind {
  student('学生宿舍', '输入楼栋号和宿舍号，如 10 栋 103 室'),
  teacher('教师公寓', '如：教师公寓01103'),
  youth('青年公寓', '如：诚意楼A102');

  const JiangyinRoomKind(this.label, this.hint);

  final String label;
  final String hint;
}

/// 学生宿舍：楼栋号补到 2 位、宿舍号补到 3 位，再拼接。
///
/// 原站要求固定宽度（2 位楼栋 + 3 位宿舍），用户习惯输入 `6` 栋而不写 `06`，
/// 所以这里统一补齐，输入框里保留用户的原样输入。
String joinStudentRoomNo(String building, String dorm) =>
    '${_padLeft(building, 2)}${_padLeft(dorm, 3)}';

/// 学生宿舍的两段是否够用（允许不补零，如 `6` 栋 `3` 室）。
bool isStudentRoomComplete(String building, String dorm) {
  final b = building.trim();
  final d = dorm.trim();
  return b.isNotEmpty && b.length <= 2 && d.isNotEmpty && d.length <= 3;
}

/// 教师公寓：楼栋名称 + 2 位楼栋号 + 3 至 4 位宿舍号。
///
/// 例：`教师公寓` + `01` + `103` = `教师公寓01103`。
String joinTeacherRoomNo(String name, String building, String dorm) =>
    '${name.trim()}${_padLeft(building, 2)}${_padLeft(dorm, 3)}';

bool isTeacherRoomComplete(String name, String building, String dorm) {
  final n = name.trim();
  final b = building.trim();
  final d = dorm.trim();
  return n.isNotEmpty &&
      b.isNotEmpty &&
      b.length <= 2 &&
      d.length >= 3 &&
      d.length <= 4;
}

/// 青年公寓：楼栋名称 + 4 位宿舍号（可含字母）。
///
/// 例：`诚意楼` + `A102` = `诚意楼A102`。宿舍号原样拼接，不补零。
String joinYouthRoomNo(String name, String dorm) =>
    '${name.trim()}${dorm.trim().toUpperCase()}';

bool isYouthRoomComplete(String name, String dorm) =>
    name.trim().isNotEmpty && dorm.trim().length == 4;

/// 补零到指定宽度；超长时原样返回，交给完整性校验去拦。
String _padLeft(String value, int width) {
  final text = value.trim();
  return text.length >= width ? text : text.padLeft(width, '0');
}

/// 把粘贴进来的房号拆成两段。
///
/// 接受 `10103`、`10-103`、`10 103`、`10栋103`；拆不出来时返回 null。
/// 只在学生宿舍分支使用。
({String building, String dorm})? splitStudentRoomNo(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length != 5) return null;
  return (building: digits.substring(0, 2), dorm: digits.substring(2));
}

/// 金额格式化：两位小数，负数带 `−`。
String formatYuan(double value) {
  final text = value.abs().toStringAsFixed(2);
  return value < 0 ? '−$text' : text;
}

/// 用能格式化：小于 10 保留两位，否则一位，去掉多余的 0。
String formatKwh(double value) {
  if (value == 0) return '0';
  final text = value < 10 ? value.toStringAsFixed(2) : value.toStringAsFixed(1);
  return text
      .replaceAll(RegExp(r'0+$'), '')
      .replaceAll(RegExp(r'\.$'), '');
}

double _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
