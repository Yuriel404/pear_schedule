import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/lost_found_item.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/viewmodels/lost_found_view_model.dart';

class _FakeService extends NjustJwcService {
  _FakeService({this.fail = false});

  final bool fail;
  int calls = 0;

  @override
  bool get isLoggedIn => true;

  @override
  Future<({List<LostFoundItem> items, int total})> fetchLostFoundItems({
    required LostFoundType type,
    String itemType = 'all',
    String searchText = '',
    int pageNumber = 1,
    int pageSize = 10,
  }) async {
    calls += 1;
    if (fail) throw Exception('网络不可用');
    return (items: <LostFoundItem>[], total: 0);
  }
}

void main() {
  group('失物招领首次加载状态', () {
    test('首帧就显示骨架：初始态为真，且不会被误判成空态', () {
      final viewModel = LostFoundViewModel(_FakeService());

      expect(viewModel.initialLoading, isTrue);
      expect(viewModel.isEmpty, isFalse);
      expect(viewModel.loading, isFalse);
    });

    test('请求结束后无论成功失败都退出初始态，让结果或错误页能显示', () async {
      final ok = LostFoundViewModel(_FakeService());
      await ok.load();

      expect(ok.initialLoading, isFalse);
      expect(ok.isEmpty, isTrue);

      final failed = LostFoundViewModel(_FakeService(fail: true));
      await failed.load();

      expect(failed.initialLoading, isFalse);
      expect(failed.error, isNotNull);
      expect(failed.isEmpty, isFalse);
    });
  });
}
