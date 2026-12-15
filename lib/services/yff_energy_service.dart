import 'dart:convert';

import 'package:http/http.dart' as http;

import 'diagnostic_http_client.dart';

import '../models/jiangyin_dorm_energy.dart';
import 'app_user_agent.dart';
import 'network_request_manager.dart';

/// 江阴电费接口的异常。
///
/// 三件事必须分开：房号不存在（要回到输入页改房号）、会话失效（可以静默重登）、
/// 其它失败（网络或服务端问题，保留页面重试）。混成一个异常，界面就只能说
/// 「失败」，用户不知道下一步该做什么。
class YffEnergyException implements Exception {
  const YffEnergyException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 宿舍号在服务端不存在。用户输错，或房间已注销。
class YffRoomNotFoundException extends YffEnergyException {
  const YffRoomNotFoundException() : super('没有找到这间宿舍，请核对楼栋号和宿舍号');
}

/// 令牌失效。调用方可以用存档的房号静默重登一次。
class YffUnauthorizedException extends YffEnergyException {
  const YffUnauthorizedException() : super('宿舍号失效，请重新绑定');
}

/// 江阴校区宿舍电费（`yff.njust.edu.cn`）的只读客户端。
///
/// 接口契约与实测结论见 `docs/宿舍电费yff接口探测.md`，这里只记三条会再踩的：
///
/// 1. 登录只要宿舍号，没有密码；返回的 JWT 有效期 7 天，但不落盘，每次进入重登；
/// 2. 日曲线的 `energyDate` 必须传 `yyyy-MM`，带日会**排除该日**；
/// 3. `GetSaleRecord` 的 `startTime` / `endTime` 必填，`orderType` 必须是整数。
///
/// 本类只发 GET 与查询类 POST，不下单、不上传、不改密。
class YffEnergyService {
  YffEnergyService({http.Client? client, RequestManager? requests})
    : _client = client ?? DiagnosticHttpClient(label: '江阴电费'),
      _requests = requests ?? RequestManager.instance;

  final http.Client _client;
  final RequestManager _requests;

  static const String baseUrl = 'https://yff.njust.edu.cn';

  /// 单次请求超时。江阴接口正常在 1 秒内返回，15 秒足够覆盖慢网。
  static const Duration timeout = Duration(seconds: 15);

  Map<String, String> get _headers => {
    'Content-Type': 'application/json;charset=UTF-8',
    'Accept': 'application/json, text/plain, */*',
    'Origin': baseUrl,
    'Referer': '$baseUrl/',
    'User-Agent': AppUserAgent.desktop,
  };

  Map<String, String> _authHeaders(String token) => {
    ..._headers,
    'Authorization': 'Bearer $token',
  };

  /// 宿舍号换令牌。
  Future<String> login(String roomNo) async {
    final response = await _post('/api/Main/Login', {
      'ip': baseUrl,
      'userName': roomNo,
    });
    if (response.statusCode == 401) throw const YffUnauthorizedException();
    if (response.statusCode == 400) {
      if (response.body.contains('未查询到宿舍')) {
        throw const YffRoomNotFoundException();
      }
      throw const YffEnergyException('宿舍号格式不对，请按提示重新填写');
    }
    if (response.statusCode != 200) {
      throw const YffEnergyException('查询失败，请稍后重试');
    }
    final json = _decode(response);
    final token = json['token']?.toString() ?? '';
    if (token.isEmpty) throw const YffEnergyException('查询失败，请稍后重试');
    return token;
  }

  /// 账户与房间列表。
  Future<JiangyinRoom> fetchRoom(String token, String roomNo) async {
    final response = await _get('/api/Main/GetHomeData', {
      'ip': baseUrl,
    }, _authHeaders(token));
    _ensureOk(response);
    final room = JiangyinRoom.fromHomeJson(_decode(response), roomNo);
    if (room == null) {
      throw const YffEnergyException('查询失败，请稍后重试');
    }
    return room;
  }

  /// 月用能：`type=2`，`date` 为 `yyyy`。
  Future<JiangyinEnergySeries> fetchMonthly(
    String token,
    String ownerDtsId,
    String year,
  ) => _fetchEnergy(token, ownerDtsId, 2, year);

  /// 日曲线：`type=1`，`date` 为 `yyyy-MM`。
  Future<JiangyinEnergySeries> fetchDaily(
    String token,
    String ownerDtsId,
    String month,
  ) => _fetchEnergy(token, ownerDtsId, 1, month);

  Future<JiangyinEnergySeries> _fetchEnergy(
    String token,
    String ownerDtsId,
    int type,
    String date,
  ) async {
    final response = await _post('/api/Main/GetEnergyData', {
      'ip': baseUrl,
      'type': type,
      'energyDate': date,
      'ownerDtsId': ownerDtsId,
    }, headers: _authHeaders(token));
    _ensureOk(response);
    return JiangyinEnergySeries.fromJson(_decode(response));
  }

  /// 缴费流水。`from` / `to` 为 `yyyy-MM-dd`。
  Future<List<JiangyinSaleRecord>> fetchRecords(
    String token, {
    required String from,
    required String to,
    int pageSize = 50,
  }) async {
    final response = await _post('/api/Main/GetSaleRecord', {
      'ip': baseUrl,
      'pageIndex': 1,
      'pageSize': pageSize,
      'keyWords': '',
      'startTime': from,
      'endTime': to,
      'orderType': 0,
      'filter': 0,
    }, headers: _authHeaders(token));
    _ensureOk(response);
    final json = _decode(response);
    final rows = json['rows'];
    if (rows is! List) return const [];
    return [for (final row in rows) ?JiangyinSaleRecord.fromJson(row)];
  }

  void close() => _client.close();

  /// 创建一笔充值订单，返回付款链接。
  ///
  /// 返回的是中国农业银行缴费中心的 H5 地址（形如
  /// `https://enjoy.abchina.com/jf-web/epayItem?code=...&userInput=...&showBill=1`），
  /// 在普通浏览器中打不开，只接受在支付客户端内打开：支付宝可以用
  /// `alipays://platformapi/startapp` 的 `qrcode` 参数直接唤起，微信只能扫码。
  /// 唤起与扫码的实现在 `payment_link_service.dart` 与充值面板里。
  ///
  /// 本方法只创建订单，不发起支付、不打开链接、不接收支付结果；金额由用户输入，
  /// 未支付的订单由对方系统按自己的规则关闭。
  Future<String> submitOrder(
    String token, {
    required String ownerDtsId,
    required String roomNo,
    required double amount,
  }) async {
    final response = await _post('/api/Main/SubmitOrder', {
      'ip': baseUrl,
      'ownerDtsId': ownerDtsId,
      'roomNo': roomNo,
      'orderAmount': amount,
    }, headers: _authHeaders(token));
    _ensureOk(response);
    return _extractPayUrl(response.body);
  }

  /// 从响应体里取出付款链接。
  ///
  /// 接口的返回形态不固定：可能直接是链接文本，也可能是带引号的 JSON 字符串，
  /// 或者包在对象里。三种都兼容，取不到就按失败处理。
  String _extractPayUrl(String body) {
    final text = body.trim();
    if (text.startsWith('http')) return text;
    try {
      final value = jsonDecode(text);
      if (value is String && value.startsWith('http')) return value;
      if (value is Map) {
        for (final key in ['data', 'url', 'payUrl', 'result', 'returnUrl']) {
          final item = value[key];
          if (item is String && item.startsWith('http')) return item;
        }
      }
    } on FormatException {
      // 落到下面统一抛出。
    }
    throw const YffEnergyException('生成付款链接失败，请稍后重试');
  }

  Future<http.Response> _get(
    String path,
    Map<String, String> query,
    Map<String, String> headers,
  ) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    try {
      return await _requests.run(
        lane: 'yff',
        label: '江阴电费 GET $path',
        task: () => _client.get(uri, headers: headers).timeout(timeout),
      );
    } on Exception catch (error) {
      throw _networkError(error);
    }
  }

  Future<http.Response> _post(
    String path,
    Map<String, Object?> body, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    try {
      return await _requests.run(
        lane: 'yff',
        label: '江阴电费 POST $path',
        task: () => _client
            .post(uri, headers: headers ?? _headers, body: jsonEncode(body))
            .timeout(timeout),
      );
    } on Exception catch (error) {
      throw _networkError(error);
    }
  }

  YffEnergyException _networkError(Object error) {
    if (error is YffEnergyException) return error;
    return const YffEnergyException('网络不稳定，请稍后重试');
  }

  void _ensureOk(http.Response response) {
    if (response.statusCode == 200) return;
    if (response.statusCode == 401) throw const YffUnauthorizedException();
    throw const YffEnergyException('查询失败，请稍后重试');
  }

  Map<String, Object?> _decode(http.Response response) {
    try {
      final value = jsonDecode(response.body);
      if (value is Map<String, Object?>) return value;
    } on FormatException {
      // 落到下面统一抛出。
    }
    throw const YffEnergyException('查询失败，请稍后重试');
  }
}
