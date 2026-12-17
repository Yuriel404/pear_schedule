import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/credential_models.dart';
import 'package:njust_schedule/services/credential_lifecycle.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, String> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key];

  @override
  bool? getBool(String key) => null;

  @override
  double? getDouble(String key) => null;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async => true;

  @override
  Future<bool> setDouble(String key, double value) async => true;

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

Map<String, dynamic> _cookie({
  required String name,
  required String value,
  String domain = 'ids.njust.edu.cn',
  String path = '/',
  DateTime? expires,
}) => {
  'name': name,
  'value': value,
  'domain': domain,
  'path': path,
  'hostOnly': true,
  'secure': true,
  'httpOnly': true,
  'expires': expires?.millisecondsSinceEpoch,
};

void main() {
  late _MemoryStorage storage;
  late DateTime now;
  late CredentialJournal journal;

  setUp(() {
    storage = _MemoryStorage();
    now = DateTime(2026, 3, 1, 9);
    journal = CredentialJournal(storage, now: () => now);
  });

  test('首次同步记录获取事件，且存档不含 Cookie 原文', () async {
    await journal.syncCookies(
      [
        _cookie(
          name: 'CASTGC',
          value: 'tgt-secret-value',
          expires: now.add(const Duration(days: 30)),
        ),
        _cookie(name: 'JSESSIONID', value: 'jsession-secret-value'),
      ],
      username: '923106840000',
      reason: '账号密码登录',
    );

    final castgc = journal.records.firstWhere(
      (record) => record.kind == CredentialKind.castgc,
    );
    expect(castgc.status, CredentialStatus.active);
    expect(castgc.name, 'CASTGC');
    expect(castgc.scope, 'ids.njust.edu.cn');
    expect(castgc.fingerprint, isNotEmpty);
    expect(castgc.rawValue, 'tgt-secret-value');
    expect(journal.records, hasLength(2));
    expect(journal.records.first.kind, CredentialKind.castgc);
    expect(
      journal.events.where(
        (event) => event.action == CredentialEventAction.acquired,
      ),
      hasLength(2),
    );

    final persisted = storage.values[CredentialJournal.storageKey]!;
    expect(persisted, isNot(contains('tgt-secret-value')));
    expect(persisted, isNot(contains('jsession-secret-value')));
    expect(persisted, contains('fingerprint'));
  });

  test('同作用域 Cookie 换成新值记“更换”，保留首次获取时间', () async {
    final expires = now.add(const Duration(days: 30));
    await journal.syncCookies(
      [_cookie(name: 'CASTGC', value: 'tgt-1', expires: expires)],
      username: '923106840000',
      reason: '账号密码登录',
    );
    final first = journal.records.single;

    now = now.add(const Duration(minutes: 5));
    await journal.syncCookies(
      [
        _cookie(
          name: 'CASTGC',
          value: 'tgt-2',
          expires: now.add(const Duration(days: 30)),
        ),
      ],
      username: '923106840000',
      reason: '复用本地会话',
    );

    final replaced = journal.records.single;
    expect(replaced.status, CredentialStatus.active);
    expect(replaced.fingerprint, isNot(first.fingerprint));
    expect(replaced.acquiredAt, first.acquiredAt);
    expect(replaced.updatedAt, now);
    expect(
      journal.events.where(
        (event) => event.action == CredentialEventAction.replaced,
      ),
      hasLength(1),
    );
    expect(journal.events.first.message, contains('已更换为新值'));
  });

  test('超过本地有效期记“过期”，而不是“移除”', () async {
    final expires = now.add(const Duration(hours: 1));
    await journal.syncCookies(
      [
        _cookie(name: 'CASTGC', value: 'tgt-1', expires: expires),
        _cookie(name: 'JSESSIONID', value: 'session-1', expires: expires),
      ],
      username: '923106840000',
      reason: '账号密码登录',
    );

    now = now.add(const Duration(hours: 2));
    await journal.syncCookies(
      const [],
      username: '923106840000',
      reason: '会话检查',
    );

    expect(
      journal.records.every(
        (record) => record.status == CredentialStatus.expired,
      ),
      isTrue,
    );
    expect(
      journal.events.where(
        (event) => event.action == CredentialEventAction.expired,
      ),
      isNotEmpty,
    );
    expect(
      journal.events.where(
        (event) => event.action == CredentialEventAction.removed,
      ),
      isEmpty,
    );
  });

  test('ST 原文只保存在内存，失败会标成不可用', () async {
    await journal.recordServiceTicket(
      service: 'https://ehall2.njust.edu.cn/login',
      success: true,
      fingerprint: credentialFingerprint('ST-secret-value'),
      secret: 'ST-secret-value',
      message: '校验通过',
    );
    final issued = journal.records.single;
    expect(issued.kind, CredentialKind.serviceTicket);
    expect(issued.status, CredentialStatus.active);
    expect(issued.rawValue, 'ST-secret-value');
    expect(issued.useCount, 1);
    expect(issued.scope, 'https://ehall2.njust.edu.cn/login');
    expect(issued.expiresAt, now.add(const Duration(minutes: 5)));
    expect(journal.events.first.action, CredentialEventAction.used);

    final persisted = storage.values[CredentialJournal.storageKey]!;
    expect(persisted, isNot(contains('ST-secret-value')));
    expect(persisted, contains('fingerprint'));

    now = now.add(const Duration(seconds: 30));
    await journal.recordServiceTicket(
      service: 'https://ehall2.njust.edu.cn/login',
      success: false,
      message: 'ST 校验失败',
    );
    final failed = journal.records.single;
    expect(failed.status, CredentialStatus.invalid);
    expect(failed.rawValue, isNull);
    expect(failed.useCount, 1);
    expect(failed.error, 'ST 校验失败');
    expect(journal.events.first.action, CredentialEventAction.failed);
    expect(journal.events.first.success, isFalse);
  });

  test('ST 超过本地新鲜度后记过期', () async {
    await journal.recordServiceTicket(
      service: 'https://ehall2.njust.edu.cn/login',
      success: true,
      fingerprint: 'abcdef1234567890',
      secret: 'ST-secret-value',
    );
    expect(journal.records.single.status, CredentialStatus.active);
    expect(journal.records.single.rawValue, 'ST-secret-value');

    now = now.add(const Duration(minutes: 6));
    await journal.recordRefresh(success: true, message: '刷新');
    expect(journal.records.single.status, CredentialStatus.expired);
    expect(journal.records.single.rawValue, isNull);
    expect(
      journal.events.any(
        (event) =>
            event.credentialId.startsWith('st:') &&
            event.action == CredentialEventAction.expired,
      ),
      isTrue,
    );
  });

  test('清除会话把有效 Cookie 标为未获取并写全局事件', () async {
    await journal.syncCookies(
      [_cookie(name: 'CASTGC', value: 'tgt-1')],
      username: '923106840000',
      reason: '账号密码登录',
    );
    await journal.clearCredentials(reason: '退出登录');

    expect(journal.records.single.status, CredentialStatus.missing);
    expect(journal.records.single.rawValue, isNull);
    expect(journal.events.first.action, CredentialEventAction.cleared);
    expect(journal.events.first.message, '退出登录');
  });

  test('同域同名不同路径的 Cookie 分开记录，不互相覆盖', () async {
    await journal.syncCookies(
      [
        _cookie(name: 'JSESSIONID', value: 'root-session', path: '/'),
        _cookie(name: 'JSESSIONID', value: 'auth-session', path: '/authserver'),
      ],
      username: '923106840000',
      reason: '账号密码登录',
    );

    final sessions = journal.records
        .where((record) => record.name == 'JSESSIONID')
        .toList();
    expect(sessions, hasLength(2));
    expect(sessions.map((record) => record.fingerprint).toSet(), hasLength(2));
    expect(
      sessions.map((record) => record.detail).join(' '),
      contains('/authserver'),
    );
  });

  test('CAS 明确拒绝签发 ST 时把 CASTGC 标为不可用并记失败', () async {
    await journal.syncCookies(
      [_cookie(name: 'CASTGC', value: 'tgt-1')],
      username: '923106840000',
      reason: '账号密码登录',
    );

    await journal.markCastgcInvalid(reason: 'CAS 返回登录页，未签发 ST');
    final invalid = journal.records.single;
    expect(invalid.status, CredentialStatus.invalid);
    expect(invalid.rawValue, isNull);
    expect(invalid.error, 'CAS 返回登录页，未签发 ST');
    expect(journal.events.first.action, CredentialEventAction.failed);
    expect(journal.events.first.success, isFalse);

    final eventCount = journal.events.length;
    await journal.markCastgcInvalid(reason: '重复判定');
    expect(journal.events.length, eventCount);
  });

  test('重启后恢复记录与日志，不重复记录已存在事件', () async {
    await journal.syncCookies(
      [_cookie(name: 'CASTGC', value: 'tgt-1')],
      username: '923106840000',
      reason: '账号密码登录',
    );
    final eventCount = journal.events.length;

    final restored = CredentialJournal(storage, now: () => now);
    await restored.restore();
    expect(restored.records, hasLength(1));
    expect(restored.records.single.name, 'CASTGC');
    expect(restored.records.single.rawValue, isNull);
    expect(restored.events, hasLength(eventCount));
  });
}
