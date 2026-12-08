import '../models/employment_info.dart';
import '../services/employment_service.dart';

/// 就业信息仓储。
///
/// 只在进程内缓存已取到的页和详情，不落盘：列表随时可能新增或撤回，
/// 而且详情里的图片地址带约 15 分钟有效期的签名，跨天缓存没有意义。
class EmploymentRepository {
  EmploymentRepository({EmploymentService? service})
    : _service = service ?? EmploymentService();

  final EmploymentService _service;
  final Map<String, EmploymentPage> _pages = {};
  final Map<String, EmploymentDetail> _details = {};

  Future<EmploymentPage> loadPage(
    EmploymentColumn column, {
    required int page,
    String keyword = '',
  }) async {
    final key = '${column.id}|$page|${keyword.trim()}';
    final cached = _pages[key];
    if (cached != null) return cached;
    final result = await _service.fetchPage(
      column,
      page: page,
      keyword: keyword,
    );
    _pages[key] = result;
    return result;
  }

  Future<EmploymentDetail> loadDetail(
    EmploymentColumn column,
    String id,
  ) async {
    final key = '${column.id}|$id';
    final cached = _details[key];
    if (cached != null) return cached;
    final result = await _service.fetchDetail(column, id);
    _details[key] = result;
    return result;
  }

  void clearCache() {
    _pages.clear();
    _details.clear();
  }
}
