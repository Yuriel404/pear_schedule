import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/ecard_card_balance.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/services/ecard_energy_service.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/session_persistence.dart';

class _FakeJwcService extends NjustJwcService {}

class _NoopSessionPersistence implements SessionPersistence {
  @override
  Future<PersistedSession?> read() async => null;

  @override
  Future<void> write({
    required String username,
    required List<Map<String, dynamic>> cookies,
  }) async {}

  @override
  Future<void> clear() async {}
}

class _FakeEcardService extends EcardEnergyService {
  _FakeEcardService() : super(sessionPersistence: _NoopSessionPersistence());

  int calls = 0;
  bool shouldFail = false;
  EcardCardBalance balance = const EcardCardBalance(
    cardAccountCents: 0,
    electronicAccountCents: 890,
  );

  @override
  Future<EcardCardBalance> loadCampusCardBalance() async {
    calls++;
    if (shouldFail) throw const DormEnergyException('network unavailable');
    return balance;
  }
}

class _FakeStorage implements PreferencesService {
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

const _student = '923000001';

Future<(LocalAccountRepository, _FakeEcardService, _FakeStorage)>
_createRepository(DateTime Function() now) async {
  final storage = _FakeStorage();
  await storage.setString('last_login_student_id', _student);
  final ecard = _FakeEcardService();
  final repository = LocalAccountRepository(
    _FakeJwcService(),
    storage,
    now: now,
    ecardService: ecard,
  );
  await repository.restore();
  return (repository, ecard, storage);
}

void main() {
  test('首次请求后写入缓存，24 小时内不再请求一卡通接口', () async {
    var now = DateTime(2026, 12, 17, 8);
    final (repository, ecard, storage) = await _createRepository(() => now);

    final first = await repository.fetchCampusCardBalance();
    expect(first.displayText, '余额8.90元');
    expect(ecard.calls, 1);
    expect(
      storage.values[LocalAccountRepository.campusCardBalanceCacheKey(
        _student,
      )],
      isNotNull,
    );

    ecard.balance = const EcardCardBalance(
      cardAccountCents: 100,
      electronicAccountCents: 0,
    );
    now = now.add(const Duration(hours: 23, minutes: 59));
    final cached = await repository.fetchCampusCardBalance();

    expect(cached.displayText, '余额8.90元');
    expect(ecard.calls, 1);
  });

  test('满 24 小时后自动刷新，用户主动刷新立即请求', () async {
    var now = DateTime(2026, 12, 17, 8);
    final (repository, ecard, _) = await _createRepository(() => now);

    await repository.fetchCampusCardBalance();
    expect(ecard.calls, 1);

    ecard.balance = const EcardCardBalance(
      cardAccountCents: 120,
      electronicAccountCents: 0,
    );
    final refreshed = await repository.fetchCampusCardBalance(
      forceRefresh: true,
    );
    expect(refreshed.displayText, '余额1.20元');
    expect(ecard.calls, 2);

    ecard.balance = const EcardCardBalance(
      cardAccountCents: 340,
      electronicAccountCents: 0,
    );
    now = now.add(const Duration(hours: 24));
    final nextDay = await repository.fetchCampusCardBalance();
    expect(nextDay.displayText, '余额3.40元');
    expect(ecard.calls, 3);
  });

  test('接口失败时沿用缓存中的上一份余额', () async {
    var now = DateTime(2026, 12, 17, 8);
    final (repository, ecard, _) = await _createRepository(() => now);

    await repository.fetchCampusCardBalance();
    ecard.shouldFail = true;
    now = now.add(const Duration(hours: 25));
    final fallback = await repository.fetchCampusCardBalance();

    expect(fallback.displayText, '余额8.90元');
    expect(ecard.calls, 2);
  });

  test('退出登录清除校园卡余额缓存', () async {
    var now = DateTime(2026, 12, 17, 8);
    final (repository, _, storage) = await _createRepository(() => now);

    await repository.fetchCampusCardBalance();
    final key = LocalAccountRepository.campusCardBalanceCacheKey(_student);
    expect(storage.values[key], isNotNull);

    await repository.logout();
    expect(storage.values[key], isNull);
  });
}
