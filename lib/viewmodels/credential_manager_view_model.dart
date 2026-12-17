import '../models/credential_models.dart';
import '../services/credential_lifecycle.dart';
import 'view_model.dart';

typedef CredentialSnapshotReader = Future<CredentialCookieSnapshot> Function();
typedef CredentialTicketProbe = Future<ServiceTicketProbeResult> Function();
typedef CredentialSessionRefresher =
    Future<CredentialRefreshOutcome> Function();

/// 「凭据管理器」与网络诊断凭据测试的编排层。
///
/// 状态与事件由 [CredentialJournal] 持久化；这里负责从服务层读取当前会话、
/// 运行 CASTGC / Cookie / ST 测试，以及执行用户主动触发的手动更新。
class CredentialManagerViewModel extends ViewModel {
  CredentialManagerViewModel({
    required CredentialJournal journal,
    required CredentialSnapshotReader readSnapshot,
    required CredentialTicketProbe probeServiceTicket,
    CredentialSessionRefresher? refreshSession,
  }) : _journal = journal,
       _readSnapshot = readSnapshot,
       _probeServiceTicket = probeServiceTicket,
       _refreshSession = refreshSession,
       super([journal]);

  final CredentialJournal _journal;
  final CredentialSnapshotReader _readSnapshot;
  final CredentialTicketProbe _probeServiceTicket;
  final CredentialSessionRefresher? _refreshSession;

  bool _updating = false;
  bool? _lastUpdateSucceeded;
  String? _lastUpdateMessage;

  bool get isUpdating => _updating;
  bool? get lastUpdateSucceeded => _lastUpdateSucceeded;
  String? get lastUpdateMessage => _lastUpdateMessage;
  bool get canRefresh => _refreshSession != null;

  List<CredentialRecord> get records => _journal.records;
  List<CredentialEvent> get events => _journal.events;
  int get activeCount => _journal.activeCount;
  DateTime? get lastEventAt => _journal.lastEventAt;

  List<CredentialEvent> eventsFor(String credentialId) => _journal.events
      .where((event) => event.credentialId == credentialId)
      .toList(growable: false);

  Future<void> restore() async {
    await _journal.restore();
    await _journal.refreshExpirations();
    await syncFromService();
  }

  /// 把服务层当前会话同步到持久化日志（值没变时不会产生新事件）。
  Future<void> syncFromService({String reason = '读取本地会话'}) async {
    try {
      final snapshot = await _readSnapshot();
      if (snapshot.demo || !snapshot.localCookiesVisible) return;
      await _journal.syncCookies(
        snapshot.cookies,
        username: snapshot.username,
        reason: reason,
      );
    } catch (_) {
      // 读取失败不覆盖已有状态；下一次测试或刷新会再同步。
    }
  }

  Future<List<CredentialDiagnosticCheck>> diagnose() async {
    await _journal.restore();
    await _journal.refreshExpirations();
    final checks = <CredentialDiagnosticCheck>[];

    CredentialCookieSnapshot? snapshot;
    Object? snapshotError;
    try {
      snapshot = await _readSnapshot();
      if (snapshot.localCookiesVisible && !snapshot.demo) {
        // 空会话也要同步：退出或过期后应把遗留的活动记录标成未获取。
        await _journal.syncCookies(
          snapshot.cookies,
          username: snapshot.username,
          reason: '凭据链路测试',
        );
      }
    } catch (error) {
      snapshotError = error;
    }

    if (snapshot?.demo == true) {
      checks
        ..add(
          const CredentialDiagnosticCheck(
            id: 'cookie',
            title: 'COOKIE',
            status: CredentialDiagnosticStatus.skipped,
            summary: '演示模式',
          ),
        )
        ..add(
          const CredentialDiagnosticCheck(
            id: 'castgc',
            title: 'CASTGC',
            status: CredentialDiagnosticStatus.skipped,
            summary: '演示模式',
          ),
        );
    } else if (snapshot == null) {
      final message = '读取会话失败：${snapshotError?.runtimeType ?? '未知错误'}';
      checks
        ..add(
          CredentialDiagnosticCheck(
            id: 'cookie',
            title: 'COOKIE',
            status: CredentialDiagnosticStatus.failed,
            summary: message,
          ),
        )
        ..add(
          CredentialDiagnosticCheck(
            id: 'castgc',
            title: 'CASTGC',
            status: CredentialDiagnosticStatus.failed,
            summary: message,
          ),
        );
    } else if (!snapshot.localCookiesVisible) {
      checks
        ..add(
          const CredentialDiagnosticCheck(
            id: 'cookie',
            title: 'COOKIE',
            status: CredentialDiagnosticStatus.skipped,
            summary: '代理服务端管理',
          ),
        )
        ..add(
          const CredentialDiagnosticCheck(
            id: 'castgc',
            title: 'CASTGC',
            status: CredentialDiagnosticStatus.skipped,
            summary: '代理服务端管理',
          ),
        );
    } else {
      final records = _journal.records;
      final activeCookies = records
          .where(
            (record) =>
                (record.kind == CredentialKind.cookie ||
                    record.kind == CredentialKind.castgc) &&
                record.status == CredentialStatus.active,
          )
          .toList(growable: false);
      checks.add(
        activeCookies.isEmpty
            ? const CredentialDiagnosticCheck(
                id: 'cookie',
                title: 'COOKIE',
                status: CredentialDiagnosticStatus.failed,
                summary: '未找到 Cookie',
              )
            : CredentialDiagnosticCheck(
                id: 'cookie',
                title: 'COOKIE',
                status: CredentialDiagnosticStatus.passed,
                summary: '有效 Cookie ${activeCookies.length} 个',
                details: [
                  '名称 ${activeCookies.map((record) => record.name).join('、')}',
                ],
              ),
      );

      final castgc = _latestOfKind(records, CredentialKind.castgc);
      checks.add(_castgcCheck(castgc));
    }

    if (snapshot?.demo == true) {
      checks.add(
        const CredentialDiagnosticCheck(
          id: 'st',
          title: 'ST',
          status: CredentialDiagnosticStatus.skipped,
          summary: '演示模式',
        ),
      );
      return checks;
    }

    final stWatch = Stopwatch()..start();
    try {
      final result = await _probeServiceTicket();
      stWatch.stop();
      checks.add(
        CredentialDiagnosticCheck(
          id: 'st',
          title: 'ST',
          status: result.skipped
              ? CredentialDiagnosticStatus.skipped
              : result.valid
              ? CredentialDiagnosticStatus.passed
              : CredentialDiagnosticStatus.failed,
          summary: result.message,
          details: [if (result.userLabel != null) 'CAS 身份 ${result.userLabel}'],
          durationMs: result.durationMs,
        ),
      );
    } catch (error) {
      stWatch.stop();
      checks.add(
        CredentialDiagnosticCheck(
          id: 'st',
          title: 'ST',
          status: CredentialDiagnosticStatus.failed,
          summary: 'ST 测试异常：${error.runtimeType}',
          durationMs: stWatch.elapsedMilliseconds,
        ),
      );
    }

    return checks;
  }

  /// 供网络诊断 ViewModel 直接注入的测试入口。
  Future<List<CredentialDiagnosticCheck>> runDiagnosticChecks() => diagnose();

  CredentialDiagnosticCheck _castgcCheck(CredentialRecord? record) {
    if (record == null) {
      return const CredentialDiagnosticCheck(
        id: 'castgc',
        title: 'CASTGC',
        status: CredentialDiagnosticStatus.failed,
        summary: '未找到 CASTGC',
      );
    }
    if (record.status == CredentialStatus.active) {
      return CredentialDiagnosticCheck(
        id: 'castgc',
        title: 'CASTGC',
        status: CredentialDiagnosticStatus.passed,
        summary: 'CASTGC 有效',
        details: ['作用域 ${record.scope}', _expiryDescription(record)],
      );
    }
    final reason = switch (record.status) {
      CredentialStatus.expired => 'CASTGC 已过期',
      CredentialStatus.missing => '未找到 CASTGC',
      CredentialStatus.invalid => record.error ?? 'CASTGC 不可用',
      CredentialStatus.unsupported => '不支持',
      CredentialStatus.active => 'CASTGC 有效',
    };
    return CredentialDiagnosticCheck(
      id: 'castgc',
      title: 'CASTGC',
      status: CredentialDiagnosticStatus.failed,
      summary: reason,
    );
  }

  CredentialRecord? _latestOfKind(
    List<CredentialRecord> records,
    CredentialKind kind,
  ) {
    final matches = records
        .where((record) => record.kind == kind)
        .toList(growable: false);
    if (matches.isEmpty) return null;
    matches.sort((a, b) {
      final at = a.updatedAt ?? a.acquiredAt;
      final bt = b.updatedAt ?? b.acquiredAt;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
    return matches.first;
  }

  String _expiryDescription(CredentialRecord record) {
    final expires = record.expiresAt;
    if (expires == null) return '到期时间：会话级';
    return '到期时间：${_formatTime(expires)}';
  }

  /// 手动触发更新：重新走保存的账号登录、换取新 CASTGC，再测试一张 ST。
  Future<bool> refreshNow() async {
    if (_updating || _refreshSession == null) return false;
    _updating = true;
    _lastUpdateSucceeded = null;
    _lastUpdateMessage = null;
    updateState(() {});

    CredentialRefreshOutcome outcome;
    try {
      outcome = await _refreshSession();
    } catch (error) {
      outcome = CredentialRefreshOutcome(
        success: false,
        message: '更新失败：${error.runtimeType}',
      );
    }
    if (outcome.success) {
      await syncFromService(reason: '手动更新凭据');
    }
    await _journal.recordRefresh(
      success: outcome.success,
      message: outcome.message,
    );
    _lastUpdateSucceeded = outcome.success;
    _lastUpdateMessage = outcome.message;
    _updating = false;
    updateState(() {});
    return outcome.success;
  }
}

String _formatTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final local = time.toLocal();
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
