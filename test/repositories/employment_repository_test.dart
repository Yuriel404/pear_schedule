import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';
import 'package:njust_schedule/repositories/employment_repository.dart';
import 'package:njust_schedule/services/employment_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeService extends EmploymentService {
  int pageCalls = 0;
  int detailCalls = 0;

  @override
  Future<EmploymentPage> fetchPage(
    EmploymentColumn column, {
    required int page,
    int size = 20,
    String keyword = '',
  }) async {
    pageCalls++;
    return EmploymentPage(
      records: [EmploymentItem(column: column, id: '$page', title: '条目 $page')],
      page: page,
      totalPages: 2,
      total: 2,
    );
  }

  @override
  Future<EmploymentDetail> fetchDetail(
    EmploymentColumn column,
    String id,
  ) async {
    detailCalls++;
    return EmploymentDetail(title: '详情 $id');
  }
}

void main() {
  test('同一页与同一详情只请求一次，关键词不同会重新请求', () async {
    final service = _FakeService();
    final repository = EmploymentRepository(service: service);

    final first = await repository.loadPage(EmploymentColumn.fairs, page: 1);
    final second = await repository.loadPage(EmploymentColumn.fairs, page: 1);
    expect(second, same(first));
    expect(service.pageCalls, 1);

    await repository.loadPage(EmploymentColumn.fairs, page: 1, keyword: '考研');
    expect(service.pageCalls, 2);

    final detail = await repository.loadDetail(EmploymentColumn.fairs, '42');
    await repository.loadDetail(EmploymentColumn.fairs, '42');
    expect(detail.title, '详情 42');
    expect(service.detailCalls, 1);
  });

  test('清空缓存后重新请求', () async {
    final service = _FakeService();
    final repository = EmploymentRepository(service: service);
    await repository.loadPage(EmploymentColumn.jobs, page: 1);
    repository.clearCache();
    await repository.loadPage(EmploymentColumn.jobs, page: 1);
    expect(service.pageCalls, 2);
  });

  test('第一页写入本地缓存，冷启动可恢复，过期后失效', () async {
    final storage = _MemoryStorage();
    final service = _FakeService();
    final now = DateTime(2026, 12, 19, 10);
    final repository = EmploymentRepository(
      service: service,
      preferences: storage,
      now: () => now,
    );
    final page = await repository.loadPage(EmploymentColumn.fairs, page: 1);
    expect(page.records.single.title, '条目 1');
    expect(
      storage.values.containsKey(
        '${EmploymentRepository.cachePrefix}${EmploymentColumn.fairs.id}',
      ),
      isTrue,
    );

    final restored = EmploymentRepository(
      service: service,
      preferences: storage,
      now: () => now.add(const Duration(minutes: 9)),
    );
    final cached = restored.cachedPage(EmploymentColumn.fairs);
    expect(cached, isNotNull);
    expect(cached!.records.single.title, '条目 1');
    expect(cached.total, 2);
    expect(service.pageCalls, 1);

    // 过期缓存不再返回，后续网络请求会覆盖旧存档。
    final expired = EmploymentRepository(
      service: service,
      preferences: storage,
      now: () => now.add(const Duration(minutes: 11)),
    );
    expect(expired.cachedPage(EmploymentColumn.fairs), isNull);
  });

  test('预加载跳过已有缓存，只请求缺失相邻栏目的第一页', () async {
    final service = _FakeService();
    final repository = EmploymentRepository(service: service);
    await repository.loadPage(EmploymentColumn.fairs, page: 1);
    expect(service.pageCalls, 1);

    await repository.preloadColumns([
      EmploymentColumn.fairs,
      EmploymentColumn.lectures,
      EmploymentColumn.jobs,
    ]);
    expect(service.pageCalls, 3);
    expect(repository.cachedPage(EmploymentColumn.lectures), isNotNull);
    expect(repository.cachedPage(EmploymentColumn.jobs), isNotNull);

    // 已缓存的栏目不会重复预取。
    await repository.preloadColumns([EmploymentColumn.lectures]);
    expect(service.pageCalls, 3);
  });
}
