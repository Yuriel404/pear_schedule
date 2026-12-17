import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/dorm_energy.dart';
import '../models/ecard_card_balance.dart';
import 'diagnostic_sink.dart';
import 'njust_session.dart';
import 'session_persistence.dart';

/// 一卡通电费的业务异常。`message` 直接给用户看。
class DormEnergyException implements Exception {
  const DormEnergyException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 宿舍电费查询（南京校区）。
///
/// 数据来自一卡通平台的电控缴费项（`feeitemid=181`），全部是只读查询；
/// 唯一的写操作是「我的房间」绑定（`sceneBind/add`），只改房间偏好，不涉及金额。
/// 支付一律跳系统浏览器，本服务里不存在任何支付路径。
///
/// 认证复用教务登录留下的 `CASTGC`，不需要用户再输密码。链路与踩坑见
/// `docs/一卡通电费查询设计.md`，改这里之前先读那份文档。
class EcardEnergyService {
  EcardEnergyService({
    required SessionPersistence sessionPersistence,
    NjustSession? session,
    DiagnosticSink? diagnostics,
  }) : _persistence = sessionPersistence,
       _session = session ?? NjustSession(diagnostics: diagnostics),
       _diagnostics = diagnostics;

  final SessionPersistence _persistence;
  final NjustSession _session;
  final DiagnosticSink? _diagnostics;

  static const String ecardHost = 'ecard.njust.edu.cn';
  static const String ecardOrigin = 'http://ecard.njust.edu.cn';

  /// 电控缴费项。前端 URL 的 `?id=181` 就是它。
  static const int feeitemId = 181;

  /// 业务接口前缀。**不要**从远程配置读取：`payApi` 与它同源，读错不会报跨域。
  static const String _apiBase = '$ecardOrigin/charge';

  /// 换 ecard 票据专用 service。协议必须是 http，`targetUrl` 指向 plat-pc。
  static const String _berserkerService =
      '$ecardOrigin/berserker-auth/cas/login/wisedu'
      '?targetUrl=$ecardOrigin/plat-pc?name=loginTransit';

  /// 直接落到电控缴费页的地址，带 `synjones-auth`。
  ///
  /// 参数照抄学校自己的跳转地址：`name` 出现两次、`paymentUrl` 是双重编码，
  /// 都不要「顺手修正」，否则页面会缺上下文。
  ///
  /// ⚠️ 票据会出现在浏览器地址栏与历史记录里。这是「免登录直达缴费页」的代价，
  /// 不要把它写进日志、剪贴板或分享链接。
  static String paymentUrl(String token) {
    // 参数顺序与学校自己的跳转地址一致，不做「优化整理」。
    return '$ecardOrigin/charge-app/?name=pays&appsourse=ydfwpt'
        '&id=$feeitemId&name=pays'
        '&paymentUrl=http%253A%252F%252Fecard.njust.edu.cn%252Fplat'
        '&token=$token'
        '#/pays/list?id=$feeitemId';
  }

  String? _token;

  /// 已换出的 `synjones-auth`。只在实例内复用：服务端同一账号只保留一个
  /// 活跃会话，落盘复用会让用户浏览器里的会话被反复顶掉。
  bool get hasToken => _token != null;

  /// 丢弃本实例的票据，下次调用重新换。
  void resetToken() => _token = null;

  Uri _casEntry() => Uri.https('ids.njust.edu.cn', '/authserver', {
    'service': _berserkerService,
  });

  Uri _apiUri(String path, [Map<String, String>? query]) =>
      Uri.parse('$_apiBase$path').replace(queryParameters: query);

  Map<String, String> _headers(String token) => {
    'synjones-auth': 'bearer $token',
    // 前端 JS 里的明文常量（charge:charge_secret），不是越权凭据。
    'Authorization': 'Basic Y2hhcmdlOmNoYXJnZV9zZWNyZXQ=',
    'Accept': 'application/json, text/plain, */*',
    'Referer': '$ecardOrigin/charge-app/',
  };

  // ---------------------------------------------------------------------------
  // 换票
  // ---------------------------------------------------------------------------

  /// 用会话里的 `CASTGC` 换出 `synjones-auth`。
  ///
  /// 两个必须处理的细节：
  /// 1. CAS 回跳的 Location 写的是 https，但 ecard 的 443 从校外不可达，
  ///    必须手动改写回 http，否则整条链断在最后一步。
  /// 2. 最终票据在落地地址的查询串里，不在响应头或 Cookie 里。
  Future<String> ensureToken() async {
    final cached = _token;
    if (cached != null && cached.isNotEmpty) return cached;

    final saved = await _persistence.read();
    if (saved != null) {
      _session.importSessionCookies(saved.cookies);
    }

    var uri = _casEntry();
    String? token;
    for (var hop = 0; hop < 8; hop += 1) {
      final response = await _session.get(
        uri,
        followRedirects: false,
        label: '一卡通换票',
      );
      final location = response.headers['location'];
      final isRedirect =
          response.statusCode >= 300 && response.statusCode < 400;
      if (!isRedirect || location == null || location.isEmpty) {
        token = uri.queryParameters['synjones-auth'];
        break;
      }
      var next = uri.resolve(location);
      if (next.host == ecardHost && next.scheme == 'https') {
        next = next.replace(scheme: 'http');
      }
      uri = next;
    }

    if (token == null || token.isEmpty) {
      _diagnostics?.add(
        step: '一卡通换票',
        detail: '没有拿到 synjones-auth',
        isError: true,
      );
      throw const DormEnergyException('无法连接一卡通，请先登录统一身份认证后重试');
    }
    _token = token;
    _diagnostics?.add(step: '一卡通换票', detail: '成功');
    return token;
  }

  Map<String, dynamic> _decode(http.Response response, String label) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw DormEnergyException('$label 返回异常，请稍后重试');
    }
    if (decoded is! Map<String, dynamic>) {
      throw DormEnergyException('$label 返回异常，请稍后重试');
    }
    final code = decoded['code'];
    if (code == 401) {
      resetToken();
      throw const DormEnergyException('一卡通会话被其他设备顶掉，请稍后重试');
    }
    if (code != 200) {
      final message = decoded['message'] ?? decoded['msg'] ?? '未知错误';
      throw DormEnergyException('$label 失败：$message');
    }
    return decoded;
  }

  // ---------------------------------------------------------------------------
  // 只读查询
  // ---------------------------------------------------------------------------

  /// 读「我的房间」。未绑定返回 null。
  ///
  /// 注意 `sceneinfo` 在响应**顶层**，不在 `feeitem` 里。
  Future<DormRoom?> loadBoundRoom() async {
    final token = await ensureToken();
    final response = await _session.get(
      _apiUri('/feeitem/singleFeeitem', {'feeitemid': '$feeitemId'}),
      headers: _headers(token),
      label: '电费项',
    );
    final payload = _decode(response, '读取电费项');
    return DormRoom.fromScene(payload['sceneinfo']?.toString());
  }

  /// 取某一级的候选：[selected] 是已经确定的上级，键为 `campus`/`building`/`floor`。
  Future<List<DormNode>> loadNodes(
    DormLevel level, {
    Map<String, String> selected = const {},
  }) async {
    final token = await ensureToken();
    final fields = <String, String>{
      'feeitemid': '$feeitemId',
      'type': 'select',
      'level': '${level.index0}',
      for (final entry in selected.entries)
        if (entry.key != level.code && entry.value.isNotEmpty)
          entry.key: entry.value,
    };
    final response = await _session.postForm(
      _apiUri('/feeitem/getThirdData'),
      fields: fields,
      headers: _headers(token),
      label: '电费树',
    );
    final payload = _decode(response, '读取房间列表');
    final map = payload['map'];
    final data = map is Map ? map['data'] : null;
    if (data is! List) return const [];
    return data
        .map(DormNode.fromJson)
        .whereType<DormNode>()
        .toList(growable: false);
  }

  /// 查一个房间当前的剩余电量。
  Future<DormReading> loadReading(DormRoom room) async {
    final token = await ensureToken();
    final response = await _session.postForm(
      _apiUri('/feeitem/getThirdData'),
      fields: {
        'feeitemid': '$feeitemId',
        'type': 'IEC',
        'level': '4',
        ...room.toPayload(),
      },
      headers: _headers(token),
      label: '电费余额',
    );
    final payload = _decode(response, '读取电费余额');
    return DormReading.fromIecResponse(payload, room);
  }

  /// 读校园卡余额。
  ///
  /// 页面上的「卡账户余额」= `db_balance + unsettle_amount`，
  /// 「电子账户余额」= `elec_accamt`；这里返回两者合计。
  Future<EcardCardBalance> loadCampusCardBalance() async {
    final token = await ensureToken();
    final response = await _session.get(
      Uri.parse('$ecardOrigin/berserker-app/ykt/tsm/queryCurrentCard'),
      headers: {
        'synjones-auth': 'bearer $token',
        // 与 campus-card-pc 页面一致；该接口不需要 Authorization: Basic。
        'synAccessSource': 'pc',
        'Accept': 'application/json, text/plain, */*',
        'Referer': '$ecardOrigin/campus-card-pc/campusCard',
      },
      label: '校园卡余额',
      // 响应含身份证号、手机号，正文不写进诊断日志。
      redactResponse: true,
    );
    final payload = _decode(response, '读取校园卡余额');
    final data = payload['data'];
    if (data is Map) {
      final retcode = data['retcode'];
      if (retcode != null && retcode.toString() != '0') {
        final message = data['errmsg'] ?? payload['msg'] ?? '未知错误';
        throw DormEnergyException('读取校园卡余额失败：$message');
      }
    }
    final balance = EcardCardBalance.fromResponse(payload);
    if (balance == null) {
      throw const DormEnergyException('没有可用的校园卡');
    }
    return balance;
  }

  // ---------------------------------------------------------------------------
  // 绑定（唯一的写操作）
  // ---------------------------------------------------------------------------

  /// 把房间写成「我的房间」。
  ///
  /// 必须用 JSON 提交：用 form 编码会返回 `500 未知异常`。
  Future<void> bindRoom(DormRoom room) async {
    await _submitScene(room.toScene());
  }

  /// 解绑「我的房间」——同一接口，不传 `sceneinfo`。
  Future<void> unbindRoom() async {
    await _submitScene(null);
  }

  Future<void> _submitScene(String? scene) async {
    final token = await ensureToken();
    final body = <String, Object>{'feeitemid': feeitemId};
    if (scene != null) body['sceneinfo'] = scene;
    final response = await _session.sendBytes(
      'POST',
      _apiUri('/sceneBind/add'),
      headers: {
        ..._headers(token),
        'Content-Type': 'application/json;charset=UTF-8',
      },
      bodyBytes: utf8.encode(jsonEncode(body)),
      followRedirects: true,
      label: scene == null ? '解绑宿舍' : '绑定宿舍',
      redactRequestBody: true,
    );
    final payload = _decode(response, scene == null ? '解绑宿舍' : '绑定宿舍');
    if (payload['code'] != 200) {
      throw const DormEnergyException('绑定失败，请稍后重试');
    }
    _diagnostics?.add(step: scene == null ? '解绑宿舍' : '绑定宿舍', detail: '成功');
  }
}
