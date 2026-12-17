import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/credential_models.dart';
import 'package:njust_schedule/services/credential_lifecycle.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/viewmodels/credential_manager_view_model.dart';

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

Map<String, dynamic> _cookie(String name, String value) => {
  'name': name,
  'value': value,
  'domain': 'ids.njust.edu.cn',
  'path': '/',
  'hostOnly': true,
  'secure': true,
  'httpOnly': true,
  'expires': null,
};

const _ticketService = 'https://ehall2.njust.edu.cn/login';

void main() {
  late _MemoryStorage storage;
  late CredentialJournal journal;
  late DateTime now;
  late List<Map<String, dynamic>> cookies;
  late bool localCookiesVisible;
  late bool demo;
  late ServiceTicketProbeResult ticket;
  late int readCount;

  setUp(() async {
    storage = _MemoryStorage();
    now = DateTime(2026, 3, 1, 9);
    journal = CredentialJournal(storage, now: () => now);
    await journal.restore();
    cookies = [_cookie('CASTGC', 'tgt-1')];
    localCookiesVisible = true;
    demo = false;
    ticket = const ServiceTicketProbeResult(
      issued: true,
      valid: true,
      message: 'ST 已签发并通过 CAS 校验',
      userLabel: '92***00',
    );
    readCount = 0;
  });

  CredentialManagerViewModel manager({
    CredentialSessionRefresher? refreshSession,
  }) => CredentialManagerViewModel(
    journal: journal,
    readSnapshot: () async {
      readCount++;
      return CredentialCookieSnapshot(
        cookies: cookies,
        username: '923106840000',
        localCookiesVisible: localCookiesVisible,
        demo: demo,
      );
    },
    probeServiceTicket: () async {
      await journal.recordServiceTicket(
        service: _ticketService,
        success: ticket.valid,
        fingerprint: credentialFingerprint('ST-secret'),
        secret: 'ST-secret',
        message: ticket.message,
      );
      return ticket;
    },
    refreshSession: refreshSession,
  );

  test('本地 Cookie 正常且 ST 校验通过时三项都通过', () async {
    final vm = manager();
    final checks = await vm.diagnose();

    expect(checks.map((check) => check.id).toList(), [
      'cookie',
      'castgc',
      'st',
    ]);
    expect(
      checks.every(
        (check) => check.status == CredentialDiagnosticStatus.passed,
      ),
      isTrue,
    );
    expect(checks[1].details.join(' '), contains('ids.njust.edu.cn'));
    expect(
      vm.records.any(
        (record) =>
            record.kind == CredentialKind.serviceTicket &&
            record.status == CredentialStatus.active &&
            record.rawValue == 'ST-secret',
      ),
      isTrue,
    );
    expect(vm.records.any((record) => record.name == 'CASTGC'), isTrue);
    expect(readCount, 1);
  });

  test('本地没有 Cookie 时 Cookie / CASTGC 失败，ST 失败原因原样透出', () async {
    cookies = const [];
    ticket = const ServiceTicketProbeResult(
      issued: false,
      valid: false,
      message: '当前没有可用的登录会话，请先登录学校账号',
    );
    final checks = await manager().diagnose();

    expect(checks[0].status, CredentialDiagnosticStatus.failed);
    expect(checks[1].status, CredentialDiagnosticStatus.failed);
    expect(checks[2].status, CredentialDiagnosticStatus.failed);
    expect(checks[2].summary, contains('请先登录'));
  });

  test('已过期的 CASTGC 不会被当成可用', () async {
    await journal.syncCookies(
      [
        {
          ..._cookie('CASTGC', 'tgt-old'),
          'expires': now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
        },
      ],
      username: '923106840000',
      reason: '账号密码登录',
    );
    now = now.add(const Duration(hours: 2));
    cookies = const [];
    final checks = await manager().diagnose();

    expect(checks[1].status, CredentialDiagnosticStatus.failed);
    expect(checks[1].summary, contains('过期'));
  });

  test('Web 端上游 Cookie 不可见时 Cookie / CASTGC 标记未测试，ST 仍测试', () async {
    localCookiesVisible = false;
    final checks = await manager().diagnose();

    expect(checks[0].status, CredentialDiagnosticStatus.skipped);
    expect(checks[1].status, CredentialDiagnosticStatus.skipped);
    expect(checks[2].status, CredentialDiagnosticStatus.passed);
    expect(checks[0].summary, contains('代理服务端'));
  });

  test('演示模式三项都跳过', () async {
    demo = true;
    final checks = await manager().diagnose();

    expect(
      checks.every(
        (check) => check.status == CredentialDiagnosticStatus.skipped,
      ),
      isTrue,
    );
  });

  test('手动更新成功后更换 CASTGC 并写入全局更新日志', () async {
    final vm = manager(
      refreshSession: () async {
        cookies = [_cookie('CASTGC', 'tgt-2')];
        await journal.syncCookies(
          cookies,
          username: '923106840000',
          reason: '手动更新凭据',
        );
        ticket = const ServiceTicketProbeResult(
          issued: true,
          valid: true,
          message: 'ST 已签发并通过 CAS 校验',
        );
        await journal.recordServiceTicket(
          service: _ticketService,
          success: true,
          fingerprint: credentialFingerprint('ST-new'),
        );
        return const CredentialRefreshOutcome(success: true, message: '凭据已更新');
      },
    );
    await vm.diagnose();
    final before = vm.records.firstWhere((record) => record.name == 'CASTGC');

    final ok = await vm.refreshNow();

    expect(ok, isTrue);
    expect(vm.lastUpdateSucceeded, isTrue);
    expect(vm.lastUpdateMessage, '凭据已更新');
    final after = vm.records.firstWhere((record) => record.name == 'CASTGC');
    expect(after.fingerprint, isNot(before.fingerprint));
    expect(
      journal.events.any(
        (event) => event.action == CredentialEventAction.replaced,
      ),
      isTrue,
    );
    expect(journal.events.first.action, CredentialEventAction.refreshed);
    expect(journal.events.first.message, '凭据已更新');
  });

  test('手动更新失败保留旧凭据并记录失败日志', () async {
    final vm = manager(
      refreshSession: () async => const CredentialRefreshOutcome(
        success: false,
        message: '当前会话没有保存账号密码',
      ),
    );
    await vm.diagnose();
    final before = vm.records.firstWhere((record) => record.name == 'CASTGC');

    final ok = await vm.refreshNow();

    expect(ok, isFalse);
    expect(vm.lastUpdateSucceeded, isFalse);
    expect(vm.lastUpdateMessage, '当前会话没有保存账号密码');
    final after = vm.records.firstWhere((record) => record.name == 'CASTGC');
    expect(after.fingerprint, before.fingerprint);
    expect(journal.events.first.action, CredentialEventAction.failed);
    expect(journal.events.first.success, isFalse);
  });

  test('没有接入手动更新回调时刷新直接返回且不产生事件', () async {
    final vm = manager();
    await vm.diagnose();
    final eventsBefore = vm.events.length;

    expect(vm.canRefresh, isFalse);
    expect(await vm.refreshNow(), isFalse);
    expect(vm.events.length, eventsBefore);
  });
}
