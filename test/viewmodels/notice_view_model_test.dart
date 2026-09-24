import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_notice.dart';
import 'package:njust_schedule/repositories/notice_repository.dart';
import 'package:njust_schedule/repositories/update_repository.dart';
import 'package:njust_schedule/services/app_metadata_service.dart';
import 'package:njust_schedule/services/app_update_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/services/remote_content_service.dart';
import 'package:njust_schedule/viewmodels/notice_view_model.dart';

class _FakeStorage implements PreferencesService {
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

/// 可控的仓储替身：用它构造"拉取抛异常 / 返回内容"两类场景。
class _StubRepository extends NoticeRepository {
  _StubRepository({this.update, this.notices = const [], this.throws = false})
    : super(RemoteContentService(), AppMetadataService(), _FakeStorage());

  final RemoteUpdate? update;
  final List<RemoteNotice> notices;
  final bool throws;
  int updateCalls = 0;
  int noticeCalls = 0;
  RemoteUpdate? markedUpdate;
  List<RemoteNotice> markedNotices = const [];

  @override
  Future<RemoteUpdate?> pendingUpdate() async {
    updateCalls++;
    if (throws) throw StateError('boom');
    return update;
  }

  @override
  Future<List<RemoteNotice>> pendingNotices() async {
    noticeCalls++;
    if (throws) throw StateError('boom');
    return notices;
  }

  @override
  Future<void> markUpdatePrompted(RemoteUpdate update) async {
    markedUpdate = update;
  }

  @override
  Future<void> markNoticesSeen(List<RemoteNotice> notices) async {
    markedNotices = notices;
  }
}

NoticeViewModel _viewModel(_StubRepository repository) => NoticeViewModel(
  repository,
  UpdateRepository(AppMetadataService(), AppUpdateService()),
);

void main() {
  const update = RemoteUpdate(version: '1.1.6', notes: '修复解析');
  const notice = RemoteNotice(id: 'a', title: 'A', body: 'B');

  group('自动检查：静默降级', () {
    test('有内容时进入待展示状态', () async {
      final viewModel = _viewModel(
        _StubRepository(update: update, notices: const [notice]),
      );
      await viewModel.refreshIfStale(ttl: Duration.zero);
      expect(viewModel.pendingUpdate, isNotNull);
      expect(viewModel.pendingNotices, hasLength(1));
      expect(viewModel.hasPending, isTrue);
      viewModel.dispose();
    });

    test('没有内容时保持空，且 hasPending 为 false', () async {
      final viewModel = _viewModel(_StubRepository());
      await viewModel.refreshIfStale(ttl: Duration.zero);
      expect(viewModel.pendingUpdate, isNull);
      expect(viewModel.pendingNotices, isEmpty);
      expect(viewModel.hasPending, isFalse);
      viewModel.dispose();
    });

    test('仓储抛异常时不上抛，状态退化为"无内容"', () async {
      final viewModel = _viewModel(_StubRepository(throws: true));
      await expectLater(
        viewModel.refreshIfStale(ttl: Duration.zero),
        completes,
      );
      expect(viewModel.hasPending, isFalse);
      viewModel.dispose();
    });

    test('TTL 内不重复请求', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);
      expect(repository.updateCalls, 1);

      await viewModel.refreshIfStale(ttl: const Duration(minutes: 30));
      expect(repository.updateCalls, 1, reason: 'TTL 内应跳过');

      await viewModel.refreshIfStale(ttl: Duration.zero);
      expect(repository.updateCalls, 2, reason: '强制检查应重新请求');
      viewModel.dispose();
    });

    test('已释放后不再 notifyListeners', () async {
      final viewModel = _viewModel(_StubRepository(update: update));
      viewModel.dispose();
      await expectLater(
        viewModel.refreshIfStale(ttl: Duration.zero),
        completes,
      );
    });
  });

  group('展示之后的记账', () {
    test('更新弹窗关掉后清空，并记下这一版已提示', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);

      await viewModel.markUpdateShown();
      expect(viewModel.pendingUpdate, isNull);
      expect(repository.markedUpdate?.version, '1.1.6');
      viewModel.dispose();
    });

    test('公告弹窗关掉后清空，并记下已读', () async {
      final repository = _StubRepository(notices: const [notice]);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);

      await viewModel.markNoticesShown();
      expect(viewModel.pendingNotices, isEmpty);
      expect(repository.markedNotices.single.id, 'a');
      viewModel.dispose();
    });
  });

  group('用户主动更新', () {
    test('没有待更新内容时是空操作', () async {
      final viewModel = _viewModel(_StubRepository());
      expect(await viewModel.installPendingUpdate(), isEmpty);
      viewModel.dispose();
    });
  });
}
