import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';
import 'package:njust_schedule/repositories/employment_repository.dart';
import 'package:njust_schedule/services/employment_service.dart';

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
}
