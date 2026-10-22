import 'dart:convert';

import 'preferences_service.dart';

/// 保存下来的登录会话：Cookie 列表 + 归属学号 + 写入时间。
class PersistedSession {
  const PersistedSession({
    required this.cookies,
    required this.savedAt,
    required this.username,
  });

  final List<Map<String, dynamic>> cookies;
  final DateTime savedAt;

  /// 该会话归属的学号（登录成功时正在使用的账号）。
  ///
  /// 会话 Cookie 只能复用给同一个账号：换号登录时若误把上一个账号的
  /// Cookie 当作当前账号的会话，会直接登进别人的账号。空字符串表示
  /// 归属未知（旧版本数据），按不可复用处理。
  final String username;

  /// 是否还在可复用窗口内。
  bool isFresh(Duration maxAge) {
    final age = DateTime.now().difference(savedAt);
    return !age.isNegative && age <= maxAge;
  }

  /// 会话可以继续尝试复用的截止时间，**由落盘 Cookie 自身的有效期推算**。
  ///
  /// 为什么要动态算：「30 天免登录」是服务端策略，不是应用常量。CAS 勾选
  /// 免登录后下发长效票据（`cgstc` / `CASTGC` 一类，HttpOnly，应用侧只从
  /// `Set-Cookie` 的 `Max-Age` / `Expires` 看得到），有效期随时可能被学校
  /// 调整。写死 30 天会出现两种偏差：票据比 30 天短则到期后每次冷启动都白
  /// 探一次；比 30 天长则明明还能用却被提前放弃。直接读 Cookie 的过期时间
  /// 就没有这两个问题。
  ///
  /// - 有长效凭证：取所有「带过期时间」的 Cookie 里最晚的那个，票据换多久
  ///   这里就跟多久。
  /// - 没有任何长效凭证（旧版本登录时没勾免登录，或票据已被服务端清除）：
  ///   退化成 [fallbackAge] —— 只够试探一次 JSP 会话，避免每次冷启动都发
  ///   一次注定失败的请求。
  /// - [cap] 是防呆上限，防止服务端某天给出离谱的超长 Cookie 让应用永远
  ///   不再走登录；正常 30 天票据碰不到它。
  ///
  /// 注意「复用窗口」只决定要不要发这次探测请求，**不决定会话是否有效**：
  /// 真正的有效性判定是后面的真实请求（课表页探测 + 免登录票据重认），
  /// 失败即清除、成功即刷新保存时间（滑动窗口）。
  DateTime reusableUntil({
    Duration fallbackAge = const Duration(hours: 6),
    Duration cap = const Duration(days: 90),
    Set<String> ignoredCookieNames = const {
      // 界面语言 Cookie 同样带 30 天有效期，但它不是登录凭证，
      // 计入会让我们在票据已失效时仍无限试探。
      'org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE',
    },
  }) {
    var deadline = savedAt.add(fallbackAge);
    for (final cookie in cookies) {
      final name = cookie['name']?.toString() ?? '';
      if (ignoredCookieNames.contains(name)) continue;
      final expires = (cookie['expires'] as num?)?.toInt();
      // 会话型 Cookie（无 Max-Age / Expires）不携带有效期信息，跳过。
      if (expires == null) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(expires);
      if (at.isAfter(deadline)) deadline = at;
    }
    final limit = savedAt.add(cap);
    return deadline.isAfter(limit) ? limit : deadline;
  }

  /// 会话是否属于 [studentId]：归属明确且一致才允许复用。
  bool belongsTo(String studentId) =>
      username.isNotEmpty && username == studentId;
}

/// 会话 Cookie 的本地存取。
///
/// 只保存学校域下的 Cookie（不含账号密码）；Web 端 Cookie 由浏览器维护，
/// 那边导出为空，因此永远不会落盘。
abstract class SessionPersistence {
  Future<PersistedSession?> read();
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  });
  Future<void> clear();
}

/// 与账号密码存在同一处（[PreferencesService]），不引入新的存储位置。
class PreferencesSessionPersistence implements SessionPersistence {
  PreferencesSessionPersistence(this._storage);

  static const _key = 'njust_session_cookies';

  final PreferencesService _storage;

  @override
  Future<PersistedSession?> read() async {
    try {
      final prefs = await _storage.open();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final savedAt = (data['savedAt'] as num?)?.toInt() ?? 0;
      final cookies = (data['cookies'] as List?)
          ?.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      // 旧版本数据没有 username 字段，这里取空串：belongs_to 校验会把
      // 归属未知的会话当作不可复用并清除，宁可多走一次登录也不冒用。
      final username = (data['username'] as String?)?.trim() ?? '';
      if (savedAt <= 0 || cookies == null || cookies.isEmpty) return null;
      return PersistedSession(
        cookies: cookies,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
        username: username,
      );
    } catch (_) {
      // 内容损坏时按“没有保存过”处理。
      return null;
    }
  }

  @override
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  }) async {
    if (cookies.isEmpty) return;
    try {
      final prefs = await _storage.open();
      await prefs.setString(
        _key,
        jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'username': username,
          'cookies': cookies,
        }),
      );
    } catch (_) {
      // 保存失败只影响下次免登录，不影响本次会话。
    }
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await _storage.open();
      await prefs.remove(_key);
    } catch (_) {
      // 忽略清理失败。
    }
  }
}
