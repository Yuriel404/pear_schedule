import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/study_room.dart';
import 'diagnostic_sink.dart';
import 'njust_session.dart';
import 'session_persistence.dart';
import 'webvpn_service.dart';
import 'webvpn_session.dart';

/// 启动阶段，界面据此说明「现在在等什么」。
///
/// 三段都是独立的网络往返，校外首次进入往往要十几秒：换 WebVPN 门票、
/// 表单登录、逐间拉房态。界面只挑一句结论展示，不暴露内部步骤名。
enum StudyRoomStage {
  /// 用教务的 CASTGC 静默换 WebVPN 门票。
  webVpnTicket,

  /// `Login.aspx` 表单登录。
  signIn,

  /// 拉房间列表与各房房态。
  roomState,
}

/// 图书馆研修小间（研讨室）预约系统的客户端。
///
/// 系统是 ASP.NET WebForms，校外必须走 WebVPN 包装地址。接口细节、错误码与
/// 业务规则见 `docs/图书馆研讨室预约设计.md`，改这里之前先读那份文档。
///
/// 三条容易踩的规则（都实测过）：
/// 1. 日期参数是 **0~6 的日索引**，不是日期串；服务端按会话当天换算。
/// 2. Ajax 必须带 `Referer` 与 `X-Requested-With`，否则返回空串（=会话超时）。
/// 3. 房态里的 `id` 是**预约人的成员 id**，不是订单号；订单号只在
///    `OrderManage.aspx` 的 `griDate$ctlNN$hidItem` 里。
class StudyRoomService {
  StudyRoomService({
    NjustSession? session,
    DiagnosticSink? diagnostics,
    SessionPersistence? sessionPersistence,
    void Function(StudyRoomStage stage)? onStage,
  }) : _session = session ?? NjustSession(diagnostics: diagnostics),
       _diagnostics = diagnostics,
       _sessionPersistence = sessionPersistence,
       _onStage = onStage;

  final SessionPersistence? _sessionPersistence;

  /// 进度回调。只在真正要发起网络请求前上报，回调里不要做重活。
  final void Function(StudyRoomStage stage)? _onStage;

  void _report(StudyRoomStage stage) => _onStage?.call(stage);

  /// WebVPN 门票是否已经换好；同一实例内只换一次。
  bool _webVpnReady = false;

  static const String _base = 'http://202.119.83.29/xabseat';

  /// 房态时间轴：08:00–21:50，每 10 分钟一段。
  static const int slotMinutes = 10;

  /// 单次预约上限（馆方规则写 3 小时）。
  static const Duration maxDuration = Duration(hours: 3);

  final NjustSession _session;
  final DiagnosticSink? _diagnostics;

  bool _loggedIn = false;
  bool get isLoggedIn => _loggedIn;

  /// 把研讨室地址转成 WebVPN 包装地址。
  Uri _uri(String path) {
    final wrapped = WebVpnService.convert('$_base$path');
    if (wrapped == null) {
      throw const StudyRoomException('无法生成 WebVPN 地址，请检查网络设置');
    }
    return Uri.parse(wrapped);
  }

  Uri get _ajaxUri => _uri('/AllAspx/PC_SmallRoom/Ajax.ashx');
  Uri get _roomPageUri => _uri('/AllAspx/PC_SmallRoom/RoomOrder.aspx');
  Uri get _managePageUri => _uri('/AllAspx/PC_SmallRoom/OrderManage.aspx');
  Uri get _loginUri => _uri('/Login.aspx');

  // ---------------------------------------------------------------------------
  // 登录
  // ---------------------------------------------------------------------------

  /// 研讨室地址全部包在 WebVPN 后面，所以动手前必须先有 WebVPN 门票。
  ///
  /// 门票用教务登录留下的 `CASTGC` 静默换（见 [WebVpnSession]），不需要用户
  /// 再输一次密码。新建的 [NjustSession] 默认是空 CookieJar，所以要先把落盘
  /// 的会话 Cookie 导进来——否则即使 App 里已经登录过教务，这里也换不出票。
  Future<void> _ensureWebVpnTicket() async {
    if (_webVpnReady) return;
    _report(StudyRoomStage.webVpnTicket);
    final persistence = _sessionPersistence;
    if (persistence != null) {
      final saved = await persistence.read();
      if (saved != null) _session.importSessionCookies(saved.cookies);
    }
    final ok = await WebVpnSession.ensureTicket(
      (uri) =>
          _session.get(uri, followRedirects: false, label: 'WebVPN 换票'),
    );
    if (!ok) {
      throw const StudyRoomException(
        '无法建立 WebVPN 会话：本地没有可用的统一身份认证凭据，请先登录教务系统',
      );
    }
    _webVpnReady = true;
    _diagnostics?.add(step: 'WebVPN 换票', detail: '成功');
  }

  /// 表单登录。密码可以为空（馆方初始密码就是空），**不要在校验层拦空**。
  Future<bool> login({
    required String username,
    required String password,
  }) async {
    await _ensureWebVpnTicket();
    _report(StudyRoomStage.signIn);
    final page = await _session.get(_loginUri, label: '研讨室登录页');
    final html = _decode(page);
    if (html.contains('Main.aspx')) {
      _loggedIn = true;
      return true;
    }

    final fields = _hiddenFields(html);
    if (fields.isEmpty) {
      throw const StudyRoomException('登录页结构异常，可能是 WebVPN 会话已失效');
    }
    fields['txtUserName'] = username;
    fields['txtPassword'] = password;
    fields['BtnLogin'] = '登录';

    final result = await _session.postForm(
      _loginUri,
      fields: fields,
      headers: {'Referer': _loginUri.toString()},
      label: '研讨室登录',
      // 密码不写进诊断日志。
      redactRequestBody: true,
    );
    final body = _decode(result);
    _loggedIn = body.contains('Main.aspx') || body.contains('信安之星');
    if (!_loggedIn) {
      final tip = _firstMatch(body, RegExp(r'alert\("([^"]+)"\)')) ?? '';
      // 诊断日志留服务端原文，界面用翻译后的文案（原文歧义见 [describeLoginFailure]）。
      _diagnostics?.add(
        step: '研讨室登录',
        detail: '失败：${tip.isEmpty ? '(页面无 alert 文案)' : tip}',
      );
      throw StudyRoomException(describeLoginFailure(tip));
    }
    _diagnostics?.add(step: '研讨室登录', detail: '成功');
    return true;
  }

  /// 会话失效时重新登录（调用方负责提供凭据）。
  Future<void> _ensurePageContext() async {
    // 日索引是按「会话里的当天」算的，每次操作前拉一次预约页，
    // 跨零点后索引才不会错位。
    final response = await _session.get(_roomPageUri, label: '研讨室预约页');
    final html = _decode(response);
    if (!html.contains('griDate')) {
      _loggedIn = false;
      throw const StudyRoomException('会话已过期，请重新登录');
    }
  }

  // ---------------------------------------------------------------------------
  // 房间与房态
  // ---------------------------------------------------------------------------

  /// 房间列表（预约页表格里的 16 间房）。
  Future<List<StudyRoom>> loadRooms() async {
    final response = await _session.get(_roomPageUri, label: '研讨室房间列表');
    final html = _decode(response);
    final ids = _allMatches(
      html,
      RegExp(r'name="griDate\$ctl\d+\$hidItem"[^>]*value="(\d+)"'),
    );
    if (ids.isEmpty) {
      _loggedIn = false;
      throw const StudyRoomException('会话已过期，请重新登录');
    }
    final rooms = [
      for (final id in ids) StudyRoom(id: int.tryParse(id) ?? 0, name: '研讨室'),
    ];
    _logParsed('研讨室房间列表', '${rooms.length} 间', rooms);
    return rooms;
  }

  /// 某房间某天的完整房态。
  Future<RoomDayState> roomState(int roomId, int day) async {
    final json = await _ajaxJson('GetRoonStateInfo', {
      'id': '$roomId',
      'time': '$day',
    });
    final room = StudyRoom.fromJson(json);
    final list = (json['list'] as List?) ?? const [];
    final slots = <RoomSlot>[
      for (final item in list)
        if (item is Map)
          RoomSlot(
            code: '${item['code'] ?? ''}',
            busy: '${item['state'] ?? '0'}' != '0',
            holderId: '${item['id'] ?? ''}',
          ),
    ];
    String clock(String raw) {
      final match = RegExp(r'\d{2}:\d{2}').firstMatch(raw);
      return match?.group(0) ?? '';
    }

    final state = RoomDayState(
      room: room,
      day: day,
      slots: slots,
      openAt: clock('${json['btime'] ?? ''}'),
      closeAt: clock('${json['etime'] ?? ''}'),
    );
    _logParsed(
      '研讨室房态',
      '房间 ${room.id} 第 $day 天：${slots.length} 段',
      state,
    );
    return state;
  }

  /// 一次拉完所有房间的房态（4 路并发，单间失败降级为空）。
  Future<List<RoomDayState>> loadDay(int day) async {
    _report(StudyRoomStage.roomState);
    final rooms = await loadRooms();
    final result = <RoomDayState>[];
    for (var index = 0; index < rooms.length; index += 4) {
      final batch = rooms.skip(index).take(4);
      final states = await Future.wait(
        batch.map((room) async {
          try {
            return await roomState(room.id, day);
          } catch (_) {
            return RoomDayState(room: room, day: day, slots: const []);
          }
        }),
      );
      result.addAll(states);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 预约
  // ---------------------------------------------------------------------------

  /// 按学号搜组员，返回 `uarr` 需要的成员 id。
  Future<StudyRoomMember?> findMember(String code) async {
    final json = await _ajaxJson('SGetMenber', {'type': '1', 'val': code});
    final list = (json['ulist'] as List?) ?? const [];
    for (final item in list) {
      if (item is Map && '${item['code'] ?? ''}' == code.trim()) {
        final member = StudyRoomMember.fromJson(item.cast<String, dynamic>());
        _logParsed('研讨室成员', '学号 $code 找到成员', member);
        return member;
      }
    }
    _logParsed('研讨室成员', '学号 $code 未找到成员', {'code': code, 'list': list});
    return null;
  }

  /// 提交预约。
  ///
  /// [members] 传**成员 id**（[findMember] 的返回值），不是学号。
  Future<StudyRoomResult> submitOrder({
    required int roomId,
    required int day,
    required String begin,
    required String end,
    required String purpose,
    required List<String> memberIds,
  }) async {
    // 提交前重拉一次预约页：日索引按「会话里的当天」换算，跨零点后必须先刷新，
    // 否则会把明天的时间段写到昨天。
    await _ensurePageContext();
    final json = await _ajaxJson('OrderRoom', {
      'id': '$roomId',
      'data': '$day',
      'btime': begin,
      'etime': end,
      'comment': purpose,
      'uarr': memberIds.join(','),
    });
    final code = int.tryParse('${json['errcode'] ?? 0}') ?? 0;
    final result = StudyRoomResult(
      ok: code == 0,
      code: code,
      message: '${json['errmsg'] ?? ''}',
    );
    _logParsed('研讨室提交预约', '房间 $roomId 第 $day 天 $begin~$end', {
      ...result.toJson(),
      'roomId': roomId,
      'day': day,
      'begin': begin,
      'end': end,
      'purpose': purpose,
      'memberIds': memberIds,
    });
    return result;
  }

  // ---------------------------------------------------------------------------
  // 我的预约
  // ---------------------------------------------------------------------------

  Future<List<StudyRoomOrder>> myOrders() async {
    final response = await _session.get(_managePageUri, label: '研讨室我的预约');
    final html = _decode(response);
    if (!html.contains('griDate')) {
      _loggedIn = false;
      throw const StudyRoomException('会话已过期，请重新登录');
    }
    final orders = _parseOrders(html);
    _logParsed('研讨室我的预约', '${orders.length} 条', orders);
    return orders;
  }

  /// 撤销预约。成功后**当天不能再约**（额度不退还），界面必须提示。
  Future<StudyRoomResult> cancel(List<String> orderIds) async {
    final raw = await _ajaxRaw('DelUserOrder', {'idlist': orderIds.join(',')});
    final result = StudyRoomResult(
      ok: raw.trim() == '1',
      code: raw.trim() == '1' ? 1 : 0,
      message: raw.trim() == '1' ? '已撤销' : '撤销失败',
    );
    _logParsed('研讨室撤销预约', '订单 ${orderIds.join(',')}：${result.message}', {
      ...result.toJson(),
      'orderIds': orderIds,
      'raw': raw,
    });
    return result;
  }

  /// 签退。服务端按当前会话找进行中的预约，不需要传订单号。
  Future<StudyRoomResult> checkout() async {
    final json = await _ajaxJson('checkout', const {});
    final code = int.tryParse('${json['errcode'] ?? 0}') ?? 0;
    final result = StudyRoomResult(
      ok: code == 0,
      code: code,
      message: '${json['errmsg'] ?? ''}',
    );
    _logParsed('研讨室签退', result.message, {
      ...result.toJson(),
      'response': json,
    });
    return result;
  }

  /// 记录解析出的完整数据（摘要 + JSON），与教务侧日志口径一致。
  void _logParsed(String step, String detail, Object? data) {
    final buffer = StringBuffer(detail);
    if (data != null) {
      buffer
        ..writeln()
        ..writeln('完整数据（JSON）：')
        ..write(const JsonEncoder.withIndent('  ').convert(data));
    }
    _diagnostics?.add(step: step, detail: buffer.toString());
  }

  // ---------------------------------------------------------------------------
  // Ajax 与解析
  // ---------------------------------------------------------------------------

  Future<String> _ajaxRaw(String key, Map<String, String> params) async {
    final response = await _session.postForm(
      _ajaxUri,
      fields: {
        'r': '${DateTime.now().microsecondsSinceEpoch}',
        'key': key,
        ...params,
      },
      headers: {
        'Referer': _roomPageUri.toString(),
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': WebVpnService.homeOrigin,
      },
      label: '研讨室 $key',
    );
    final text = _decode(response).trim();
    if (text.isEmpty) {
      _loggedIn = false;
      throw const StudyRoomException('会话已过期，请重新登录');
    }
    return text;
  }

  Future<Map<String, dynamic>> _ajaxJson(
    String key,
    Map<String, String> params,
  ) async {
    final raw = await _ajaxRaw(key, params);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException('不是对象');
    } on FormatException {
      throw StudyRoomException('接口返回异常：${raw.length > 80 ? '${raw.substring(0, 80)}…' : raw}');
    }
  }

  List<StudyRoomOrder> _parseOrders(String html) {
    final orders = <StudyRoomOrder>[];
    // 按行切分，找含 hidItem 的行。
    final rowPattern = RegExp(
      r'<tr[^>]*>(.*?)</tr>',
      caseSensitive: false,
      dotAll: true,
    );
    final idPattern = RegExp(r'name="griDate\$ctl\d+\$hidItem"[^>]*value="(\d+)"');
    for (final row in rowPattern.allMatches(html)) {
      final segment = row.group(1) ?? '';
      final idMatch = idPattern.firstMatch(segment);
      if (idMatch == null) continue;
      final cells = <String>[
        for (final cell in RegExp(
          r'<td[^>]*>(.*?)</td>',
          caseSensitive: false,
          dotAll: true,
        ).allMatches(segment))
          _plainText(cell.group(1) ?? ''),
      ];
      if (cells.isEmpty) continue;
      // 表格列：房间名 | 当前状态 | 创建时间 | 开始 | 结束 | 签入 | 签出 | 临时签出 | 备注
      String at(int index) => index < cells.length ? cells[index] : '';
      orders.add(
        StudyRoomOrder(
          id: idMatch.group(1) ?? '',
          roomName: at(0),
          status: at(1),
          createdAt: at(2),
          startAt: at(3),
          endAt: at(4),
          note: at(cells.length - 1),
        ),
      );
    }
    return orders;
  }

  Map<String, String> _hiddenFields(String html) {
    final fields = <String, String>{};
    for (final name in const ['__VIEWSTATE', '__EVENTVALIDATION']) {
      final match = RegExp(
        'name="$name"[^>]*value="([^"]*)"',
      ).firstMatch(html);
      if (match != null) fields[name] = match.group(1) ?? '';
    }
    return fields;
  }

  String _plainText(String html) => html
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  List<String> _allMatches(String text, RegExp pattern) => [
    for (final match in pattern.allMatches(text)) match.group(1) ?? '',
  ];

  String? _firstMatch(String text, RegExp pattern) {
    final match = pattern.firstMatch(text);
    return match?.group(1);
  }

  /// 页面可能是 UTF-8，也可能带 BOM；解不出来再退回 GBK 会由上层处理。
  String _decode(http.Response response) {
    try {
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (_) {
      return response.body;
    }
  }
}

/// 研讨室相关的可读异常，界面直接展示 `message`。
class StudyRoomException implements Exception {
  const StudyRoomException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 把登录页 `alert(...)` 的原文翻成用户能看懂的话。
///
/// 该系统**对任何凭据失败都只回一句「请输入用户名！」**（2026-11-19 实测：
/// 空账号、不存在的账号 `999999999999`、真实账号配错误密码，三者返回同一句），
/// 原文照抄给用户会被读成「我没填账号」，而真正的原因是账号或密码不对。
/// 文案只写结论，怎么重输密码交给界面上的按钮，不要在文字里教用户点哪里。
String describeLoginFailure(String serverTip) {
  final tip = serverTip.trim();
  if (tip.isEmpty) return '登录失败，请稍后重试';
  if (tip.contains('请输入用户名') || tip.contains('用户不存在')) {
    return '校园卡号或密码不正确';
  }
  return tip;
}
