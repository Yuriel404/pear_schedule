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

  /// 单独控制"胶囊依据的可用更新"，用于模拟"用户装上新版本后远端不再更新"。
  RemoteUpdate? available;
  bool availableOverridden = false;
  bool availableThrows = false;

  void setAvailable(RemoteUpdate? value) {
    available = value;
    availableOverridden = true;
  }
  int updateCalls = 0;
  int noticeCalls = 0;
  int availableCalls = 0;
  RemoteUpdate? markedUpdate;
  List<RemoteNotice> markedNotices = const [];

  @override
  Future<RemoteUpdate?> pendingUpdate() async {
    updateCalls++;
    if (throws) throw StateError('boom');
    return update;
  }

  @override
  Future<RemoteUpdate?> availableUpdate() async {
    availableCalls++;
    if (throws || availableThrows) throw StateError('boom');
    return availableOverridden ? available : update;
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

/// 模拟 Web 端：没有可安装的 APK，因此不该检查、也不该提示"应用更新"。
class _WebUpdates extends UpdateRepository {
  _WebUpdates() : super(AppMetadataService(), AppUpdateService());

  @override
  bool get shouldShowApkUpdate => false;
}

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

    test('Web 端不检查也不提示更新，公告照常展示', () async {
      final repository = _StubRepository(
        update: update,
        notices: const [notice],
      );
      final viewModel = NoticeViewModel(repository, _WebUpdates());
      await viewModel.refreshIfStale(ttl: Duration.zero);

      expect(viewModel.pendingUpdate, isNull);
      expect(viewModel.availableUpdate, isNull);
      expect(viewModel.pendingNotices, hasLength(1), reason: '公告与更新互不影响');
      expect(repository.updateCalls, 0, reason: '不该为无法安装的更新发请求');
      expect(repository.availableCalls, 0);

      // 页面级校验同理：Web 端保持"没有可用更新"，右上角也不出现胶囊。
      await viewModel.refreshAvailableUpdate(force: true);
      expect(viewModel.availableUpdate, isNull);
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

    test('装上新版本后校验：胶囊立刻消失，待提示状态一并作废', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);
      expect(viewModel.availableUpdate, isNotNull);

      // 用户装上了新版本：远端不再比本机新。
      repository.setAvailable(null);
      await viewModel.refreshAvailableUpdate(force: true);
      expect(viewModel.availableUpdate, isNull);
      // 不该再为"已经装好的版本"弹更新弹窗。
      expect(viewModel.pendingUpdate, isNull);
      viewModel.dispose();
    });

    test('校验拉不到数据时保持原值：网络问题不构成「已更新」', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);

      repository.availableThrows = true;
      await viewModel.refreshAvailableUpdate(force: true);
      expect(viewModel.availableUpdate?.version, '1.1.6');
      viewModel.dispose();
    });

    test('非强制校验按最小间隔节流，强制校验每次都走', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);
      final baseline = repository.availableCalls;

      await viewModel.refreshAvailableUpdate();
      await viewModel.refreshAvailableUpdate();
      expect(repository.availableCalls, baseline + 1, reason: '节流内只请求一次');

      await viewModel.refreshAvailableUpdate(force: true);
      expect(repository.availableCalls, baseline + 2, reason: '强制校验不节流');
      viewModel.dispose();
    });

    test('「有新版本」胶囊不受「已提示」影响：弹窗关掉后仍在', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);

      // 自动弹窗展示并关掉：待展示状态清空，但胶囊依据的 availableUpdate 不变，
      // 直到用户真正装上新版本。
      await viewModel.markUpdateShown();
      expect(viewModel.pendingUpdate, isNull);
      expect(viewModel.availableUpdate?.version, '1.1.6');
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

    test('弹窗已提示过（pendingUpdate 为空）时，胶囊打开的更新仍可安装', () async {
      final repository = _StubRepository(update: update);
      final viewModel = _viewModel(repository);
      await viewModel.refreshIfStale(ttl: Duration.zero);
      await viewModel.markUpdateShown();
      expect(viewModel.pendingUpdate, isNull);

      // 胶囊把 availableUpdate 塞回 pendingUpdate 后，「立即更新」可用。
      viewModel.pendingUpdate ??= viewModel.availableUpdate;
      expect(await viewModel.installPendingUpdate(), isNotEmpty);
      viewModel.dispose();
    });
  });
}
