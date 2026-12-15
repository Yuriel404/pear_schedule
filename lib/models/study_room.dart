/// 图书馆研修小间（研讨室）的数据模型。
///
/// 字段含义与接口对应关系见 `docs/图书馆研讨室预约设计.md`。
library;

/// 一间研讨室。
class StudyRoom {
  const StudyRoom({
    required this.id,
    required this.name,
    this.tip = '',
    this.minCount = 3,
    this.maxCount = 10,
    this.state = 0,
  });

  /// 房间 id：`OrderRoom` / `GetRoonStateInfo` 都靠它。
  final int id;

  final String name;

  /// 房间说明，例如「需要在 5 楼中庭服务台登记使用」。
  final String tip;

  /// 人数下限 / 上限（**含申请人**）。
  final int minCount;
  final int maxCount;

  /// 0=可预约，1=特殊空间需现场登记，2=当前不可约。
  final int state;

  bool get bookable => state == 0;

  /// 组员最少/最多要选几个（不含申请人）。
  int get minMembers => (minCount - 1).clamp(0, 99);
  int get maxMembers => (maxCount - 1).clamp(0, 99);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'tip': tip,
    'minCount': minCount,
    'maxCount': maxCount,
    'state': state,
  };

  factory StudyRoom.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value, int fallback) {
      if (value is int) return value;
      return int.tryParse('${value ?? ''}') ?? fallback;
    }

    return StudyRoom(
      id: asInt(json['id'], 0),
      name: (json['name'] ?? '').toString(),
      tip: (json['tip'] ?? '').toString(),
      minCount: asInt(json['mincount'], 3),
      maxCount: asInt(json['maxcount'], 10),
      state: asInt(json['state'], 0),
    );
  }
}

/// 房态时间轴上的一段（固定 10 分钟）。
class RoomSlot {
  const RoomSlot({required this.code, required this.busy, this.holderId = ''});

  /// `HH:MM`。
  final String code;
  final bool busy;

  /// 占用者的成员 id（不是订单号）。
  final String holderId;

  String get endCode => RoomSlot.addTenMinutes(code);

  Map<String, dynamic> toJson() => {
    'code': code,
    'busy': busy,
    'holderId': holderId,
  };

  /// `HH:MM` 往后推 10 分钟（跨零点回绕）。
  ///
  /// 房态是按 10 分钟一段的，`end` 存的是**最后一段的开始时刻**，真实结束时间
  /// 要再加一段；界面上的「占用 09:00–10:40」用的就是这个换算。
  static String addTenMinutes(String code) {
    final parts = code.split(':');
    if (parts.length != 2) return code;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return code;
    final total = hour * 60 + minute + 10;
    final h = (total ~/ 60) % 24;
    final m = total % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

/// 由连续占用段合并出的区间，渲染时按它画色块。
class RoomBusySpan {
  const RoomBusySpan({
    required this.holderId,
    required this.start,
    required this.end,
  });

  final String holderId;

  /// `HH:MM`（含）。
  final String start;

  /// `HH:MM`（含，即最后一段的开始时刻）。
  final String end;

  /// 段数 × 10 分钟。
  int get minutes {
    int toMin(String code) {
      final parts = code.split(':');
      if (parts.length != 2) return 0;
      return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
    }

    return toMin(end) - toMin(start) + 10;
  }

  /// `09:00–10:40`：给界面直接用的精确区间文案。
  ///
  /// `end` 是最后一段的开始时刻，所以结束时间要加 10 分钟，否则会显示成
  /// 「09:00–10:30」，比实际少一段。
  String get label => '$start–${RoomSlot.addTenMinutes(end)}';
}

/// 某房间某一天的房态。
class RoomDayState {
  const RoomDayState({
    required this.room,
    required this.day,
    required this.slots,
    this.openAt = '',
    this.closeAt = '',
  });

  final StudyRoom room;

  /// 0~6，今天起算。
  final int day;

  final List<RoomSlot> slots;

  /// 开放时分的模板（`08:00` / `21:50`）；日期部分服务端恒返回当天，不可信。
  final String openAt;
  final String closeAt;

  /// 把连续占用段按 holder id 合并成区间。
  List<RoomBusySpan> get busySpans {
    final spans = <RoomBusySpan>[];
    String? currentId;
    String? startCode;
    String? lastCode;
    for (final slot in slots) {
      if (!slot.busy) {
        if (currentId != null && startCode != null && lastCode != null) {
          spans.add(
            RoomBusySpan(holderId: currentId, start: startCode, end: lastCode),
          );
        }
        currentId = null;
        startCode = null;
        lastCode = null;
        continue;
      }
      if (currentId == slot.holderId) {
        lastCode = slot.code;
      } else {
        if (currentId != null && startCode != null && lastCode != null) {
          spans.add(
            RoomBusySpan(holderId: currentId, start: startCode, end: lastCode),
          );
        }
        currentId = slot.holderId;
        startCode = slot.code;
        lastCode = slot.code;
      }
    }
    if (currentId != null && startCode != null && lastCode != null) {
      spans.add(
        RoomBusySpan(holderId: currentId, start: startCode, end: lastCode),
      );
    }
    return spans;
  }

  /// 连续**空闲**段合并出的区间（`holderId` 恒为空）。
  ///
  /// 卡片上「空闲 10:40–14:00」这类文案用它：用户真正关心的是哪几段能约，
  /// 只列占用区间还得自己在脑子里做减法。
  List<RoomBusySpan> get freeSpans {
    final spans = <RoomBusySpan>[];
    String? startCode;
    String? lastCode;
    void flush() {
      if (startCode != null && lastCode != null) {
        spans.add(
          RoomBusySpan(holderId: '', start: startCode!, end: lastCode!),
        );
      }
      startCode = null;
      lastCode = null;
    }

    for (final slot in slots) {
      if (slot.busy) {
        flush();
        continue;
      }
      startCode ??= slot.code;
      lastCode = slot.code;
    }
    flush();
    return spans;
  }

  bool get isFreeAllDay => busySpans.isEmpty;

  Map<String, dynamic> toJson() => {
    'room': room.toJson(),
    'day': day,
    'openAt': openAt,
    'closeAt': closeAt,
    'slots': slots.map((slot) => slot.toJson()).toList(),
  };

  /// 某个 10 分钟起点是否空闲。
  bool isFreeAt(String code) {
    for (final slot in slots) {
      if (slot.code == code) return !slot.busy;
    }
    return false;
  }
}

/// 可加入预约的组员。
class StudyRoomMember {
  const StudyRoomMember({
    required this.id,
    required this.name,
    required this.code,
  });

  /// 成员内部 id，`uarr` 要的就是它。
  final String id;
  final String name;

  /// 学号。
  final String code;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'code': code};

  factory StudyRoomMember.fromJson(Map<String, dynamic> json) =>
      StudyRoomMember(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        code: '${json['code'] ?? ''}',
      );
}

/// 我的预约里的一条。
class StudyRoomOrder {
  const StudyRoomOrder({
    required this.id,
    required this.roomName,
    required this.status,
    this.createdAt = '',
    this.startAt = '',
    this.endAt = '',
    this.note = '',
  });

  /// 订单号（`griDate$ctlNN$hidItem`），撤销时用它。
  final String id;
  final String roomName;

  /// 「已预约」「使用中」「已签退」等。
  final String status;
  final String createdAt;
  final String startAt;
  final String endAt;
  final String note;

  Map<String, dynamic> toJson() => {
    'id': id,
    'roomName': roomName,
    'status': status,
    'createdAt': createdAt,
    'startAt': startAt,
    'endAt': endAt,
    'note': note,
  };

  /// 「已预约」且还没开始 → 可以撤销。
  bool get canCancel => status.contains('已预约') || status.contains('未开始');

  /// 进行中 → 可以签退。
  bool get canCheckout => status.contains('使用中') || status.contains('已签到');
}

/// 写操作的统一返回。`OrderRoom` / `checkout` 走 JSON，`DelUserOrder` 走字符串。
class StudyRoomResult {
  const StudyRoomResult({required this.ok, this.code = 0, this.message = ''});

  final bool ok;

  Map<String, dynamic> toJson() => {
    'ok': ok,
    'code': code,
    'message': message,
  };

  /// 服务端 `errcode`；`DelUserOrder` 时为 0/1。
  final int code;

  final String message;
}
