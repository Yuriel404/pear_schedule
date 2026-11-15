import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/ehall2_personal_data.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _FakePersonalDataService extends NjustJwcService {
  int calls = 0;
  bool shouldFail = false;
  List<Ehall2PersonalDataItem> items = [
    _item('余额16.00元', wid: '1'),
    _item('余额10.52元', wid: '2'),
    _item('当前超期0册', wid: '3'),
    _item('未读：2封', wid: '4'),
  ];

  @override
  Future<List<Ehall2PersonalDataItem>> fetchEhall2PersonalData({
    bool forceRefresh = false,
  }) async {
    calls++;
    if (shouldFail) throw Exception('network unavailable');
    return items;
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

const _studentA = '923000001';
const _studentB = '923000002';

Ehall2PersonalDataItem _item(String info, {required String wid}) {
  return Ehall2PersonalDataItem(
    wid: wid,
    title: Ehall2PersonalDataItem.displayTitles[wid] ?? '',
    mainInfo: info,
    subInfo: '',
  );
}

Future<LocalAccountRepository> _createRepository(
  _FakePersonalDataService service,
  _FakeStorage storage, {
  required String studentId,
  required DateTime Function() now,
}) async {
  await storage.setString('last_login_student_id', studentId);
  final repository = LocalAccountRepository(service, storage, now: now);
  await repository.restore();
  return repository;
}

void main() {
  test('首次加载请求接口并写入缓存，23小时59分内直接复用', () async {
    var now = DateTime(2026, 11, 15, 8);
    final service = _FakePersonalDataService();
    final storage = _FakeStorage();
    final repository = await _createRepository(
      service,
      storage,
      studentId: _studentA,
      now: () => now,
    );

    final first = await repository.fetchEhall2PersonalData();
    expect(first.first.mainInfo, '余额16.00元');
    expect(service.calls, 1);
    expect(
      storage.values[LocalAccountRepository.ehall2PersonalDataCacheKey(
        _studentA,
      )],
      isNotNull,
    );

    service.items = [_item('余额99.00元', wid: '1')];
    now = now.add(const Duration(hours: 23, minutes: 59));
    final cached = await repository.fetchEhall2PersonalData();

    expect(cached.first.mainInfo, '余额16.00元');
    expect(service.calls, 1);
  });

  test('缓存满24小时后自动刷新，手动同步会无条件强制刷新', () async {
    var now = DateTime(2026, 11, 15, 8);
    final service = _FakePersonalDataService();
    final storage = _FakeStorage();
    final repository = await _createRepository(
      service,
      storage,
      studentId: _studentA,
      now: () => now,
    );

    await repository.fetchEhall2PersonalData();

    service.items = [_item('余额20.00元', wid: '1')];
    now = now.add(const Duration(hours: 24));
    final refreshed = await repository.fetchEhall2PersonalData();
    expect(refreshed.single.mainInfo, '余额20.00元');
    expect(service.calls, 2);

    service.items = [_item('余额30.00元', wid: '1')];
    final forced = await repository.fetchEhall2PersonalData(forceRefresh: true);
    expect(forced.single.mainInfo, '余额30.00元');
    expect(service.calls, 3);
  });

  test('过期后接口失败时继续展示上一份缓存', () async {
    var now = DateTime(2026, 11, 15, 8);
    final service = _FakePersonalDataService();
    final storage = _FakeStorage();
    final repository = await _createRepository(
      service,
      storage,
      studentId: _studentA,
      now: () => now,
    );

    await repository.fetchEhall2PersonalData();
    service.shouldFail = true;
    now = now.add(const Duration(hours: 25));

    final fallback = await repository.fetchEhall2PersonalData();

    expect(fallback.first.mainInfo, '余额16.00元');
    expect(service.calls, 2);
  });

  test('缓存按学号隔离，不会把上一个账号的数据展示给另一个账号', () async {
    final now = DateTime(2026, 11, 15, 8);
    final storage = _FakeStorage();

    final serviceA = _FakePersonalDataService()
      ..items = [_item('账号A余额', wid: '1')];
    final repositoryA = await _createRepository(
      serviceA,
      storage,
      studentId: _studentA,
      now: () => now,
    );
    await repositoryA.fetchEhall2PersonalData();

    final serviceB = _FakePersonalDataService()
      ..items = [_item('账号B余额', wid: '1')];
    final repositoryB = await _createRepository(
      serviceB,
      storage,
      studentId: _studentB,
      now: () => now,
    );
    final resultB = await repositoryB.fetchEhall2PersonalData();

    expect(resultB.single.mainInfo, '账号B余额');
    expect(serviceB.calls, 1);
    expect(
      storage.values[LocalAccountRepository.ehall2PersonalDataCacheKey(
        _studentA,
      )],
      contains('账号A余额'),
    );
  });

  test('退出登录会清除当前学号的个人数据缓存', () async {
    final now = DateTime(2026, 11, 15, 8);
    final service = _FakePersonalDataService();
    final storage = _FakeStorage();
    final repository = await _createRepository(
      service,
      storage,
      studentId: _studentA,
      now: () => now,
    );
    await repository.fetchEhall2PersonalData();
    final cacheKey = LocalAccountRepository.ehall2PersonalDataCacheKey(
      _studentA,
    );
    expect(storage.values[cacheKey], isNotNull);

    await repository.logout();

    expect(storage.values[cacheKey], isNull);
  });
}
