import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/credential_models.dart';
import 'preferences_service.dart';

/// 服务层向凭据日志汇报生命周期事件的接收端。
///
/// 事件只包含动作与摘要；Cookie / ST 原文不会穿过这个接口进入存档。
abstract class CredentialLifecycleSink {
  Future<void> syncCookies(
    List<Map<String, dynamic>> cookies, {
    required String? username,
    required String reason,
  });

  Future<void> recordServiceTicket({
    required String service,
    required bool success,
    String? fingerprint,

    /// 只放在内存快照里供用户确认后查看，不写入存档或日志。
    String? secret,
    String? message,
  });

  /// 已确认 CAS 不能再为该会话签发 ST 时，把本机 CASTGC 标成不可用。
  Future<void> markCastgcInvalid({required String reason});

  Future<void> clearCredentials({required String reason});
}

/// 本机凭据状态与事件日志的持久化存储。
///
/// 设计要点：
/// - 只存状态、时间、作用域、值指纹和事件摘要，不存 Cookie / ST 原文；
/// - 所有变更串行执行，登录、换票与页面读取不会互相覆盖；
/// - 日志有数量上限，避免长期使用后无限增长。
class CredentialJournal extends ChangeNotifier
    implements CredentialLifecycleSink {
  CredentialJournal(
    this._storage, {
    DateTime Function()? now,
    this.ticketFreshFor = const Duration(minutes: 5),
  }) : _now = now ?? DateTime.now;

  static const storageKey = 'credential_manager_journal_v1';
  static const maxEvents = 200;

  /// 这些 Cookie 只负责界面语言等偏好，不是登录凭据。
  static const _ignoredCookieNames = {
    'org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE',
  };

  final PreferencesService _storage;
  final DateTime Function() _now;

  /// ST 一次性且在服务端短期有效；本地用这个窗口展示“是否还新鲜”。
  final Duration ticketFreshFor;

  Map<String, CredentialRecord> _records = {};
  List<CredentialEvent> _events = [];
  Future<void>? _restoreFuture;
  Future<void> _tail = Future<void>.value();
  bool _loaded = false;
  int _sequence = 0;

  bool get isLoaded => _loaded;

  /// 按界面顺序返回：CASTGC 在前，其后是会话 Cookie 与 ST。
  List<CredentialRecord> get records {
    final list = _records.values.toList();
    int kindRank(CredentialKind kind) => switch (kind) {
      CredentialKind.castgc => 0,
      CredentialKind.cookie => 1,
      CredentialKind.serviceTicket => 2,
    };
    int statusRank(CredentialStatus status) =>
        status == CredentialStatus.active ? 0 : 1;
    list.sort((a, b) {
      var result = kindRank(a.kind).compareTo(kindRank(b.kind));
      if (result != 0) return result;
      result = statusRank(a.status).compareTo(statusRank(b.status));
      if (result != 0) return result;
      result = a.scope.compareTo(b.scope);
      if (result != 0) return result;
      return a.name.compareTo(b.name);
    });
    return List.unmodifiable(list);
  }

  /// 最新事件在前。
  List<CredentialEvent> get events => List.unmodifiable(_events);

  int get activeCount => _records.values
      .where((record) => record.status == CredentialStatus.active)
      .length;

  DateTime? get lastEventAt => _events.isEmpty ? null : _events.first.at;

  Future<void> restore() => _restoreFuture ??= _load();

  /// 仅按当前时间刷新过期状态；页面再次打开时调用，无需等下一次 Cookie 变化。
  Future<void> refreshExpirations() => _mutate((_) async {});

  Future<void> _load() async {
    try {
      await _storage.open();
      final raw = _storage.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final data = jsonDecode(raw);
        if (data is Map) {
          final records = <String, CredentialRecord>{};
          final rawRecords = data['records'];
          if (rawRecords is List) {
            for (final item in rawRecords) {
              final record = CredentialRecord.fromJson(item);
              if (record != null) records[record.id] = record;
            }
          }
          final events = <CredentialEvent>[];
          final rawEvents = data['events'];
          if (rawEvents is List) {
            for (final item in rawEvents) {
              final event = CredentialEvent.fromJson(item);
              if (event != null) events.add(event);
            }
          }
          _records = records;
          _events = events.take(maxEvents).toList();
          _sequence = _events.length;
        }
      }
    } catch (_) {
      // 存档损坏时退回空状态，不阻断页面打开。
      _records = {};
      _events = [];
    }
    _loaded = true;
    final now = _now();
    _expireDue(now);
    await _save();
    notifyListeners();
  }

  Future<void> _mutate(Future<void> Function(DateTime now) action) {
    final next = _tail.then((_) async {
      await restore();
      final now = _now();
      await action(now);
      _expireDue(now);
      await _save();
      notifyListeners();
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> syncCookies(
    List<Map<String, dynamic>> cookies, {
    required String? username,
    required String reason,
  }) {
    return _mutate((now) async {
      // 先处理到达过期时间的旧记录，再与新快照比对；否则过期 Cookie 会先被
      // 标成“移除”而不是“过期”。
      _expireDue(now);
      final incoming = <String, _IncomingCookie>{};
      for (final raw in cookies) {
        final name = raw['name']?.toString().trim() ?? '';
        final host = raw['domain']
            ?.toString()
            .replaceFirst(RegExp(r'^\.'), '')
            .trim()
            .toLowerCase();
        final value = raw['value']?.toString() ?? '';
        if (name.isEmpty || host == null || host.isEmpty) continue;
        if (_ignoredCookieNames.contains(name)) continue;
        if (value.isEmpty) continue;
        final path = raw['path']?.toString() ?? '/';
        final expiresMillis = (raw['expires'] as num?)?.toInt();
        final expiresAt = expiresMillis == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(expiresMillis);
        if (expiresAt != null && !expiresAt.isAfter(now)) continue;
        final hostOnly = raw['hostOnly'] == true;
        // 同域同名 Cookie 可能按路径并存，路径必须进稳定 ID，不能用后一个覆盖前一个。
        final id = 'cookie:$host|$path|$name';
        incoming[id] = _IncomingCookie(
          id: id,
          kind: name.toUpperCase() == 'CASTGC'
              ? CredentialKind.castgc
              : CredentialKind.cookie,
          name: name,
          scope: host,
          detail: '${hostOnly ? 'Host Only' : 'Domain'}  $path',
          fingerprint: credentialFingerprint(value),
          rawValue: value,
          expiresAt: expiresAt,
        );
      }

      final existing = Map<String, CredentialRecord>.from(_records);
      for (final cookie in incoming.values) {
        final previous = existing[cookie.id];
        if (previous == null) {
          existing[cookie.id] = CredentialRecord(
            id: cookie.id,
            kind: cookie.kind,
            name: cookie.name,
            scope: cookie.scope,
            status: CredentialStatus.active,
            fingerprint: cookie.fingerprint,
            rawValue: cookie.rawValue,
            acquiredAt: now,
            updatedAt: now,
            expiresAt: cookie.expiresAt,
            detail: cookie.detail,
          );
          _addEvent(
            credentialId: cookie.id,
            credentialName: cookie.name,
            action: CredentialEventAction.acquired,
            at: now,
            message: '$reason：已获取 ${cookie.name}（${cookie.scope}）',
          );
          continue;
        }

        final changed = previous.fingerprint != cookie.fingerprint;
        final wasActive = previous.status == CredentialStatus.active;
        final refreshed = wasActive && previous.expiresAt != cookie.expiresAt;
        existing[cookie.id] = CredentialRecord(
          id: cookie.id,
          kind: cookie.kind,
          name: cookie.name,
          scope: cookie.scope,
          status: CredentialStatus.active,
          fingerprint: cookie.fingerprint,
          rawValue: cookie.rawValue,
          acquiredAt: previous.acquiredAt ?? now,
          updatedAt: changed || refreshed || !wasActive
              ? now
              : previous.updatedAt,
          expiresAt: cookie.expiresAt,
          lastUsedAt: previous.lastUsedAt,
          useCount: changed || !wasActive ? 0 : previous.useCount,
          detail: cookie.detail,
          error: wasActive ? previous.error : null,
        );
        if (changed) {
          _addEvent(
            credentialId: cookie.id,
            credentialName: cookie.name,
            action: CredentialEventAction.replaced,
            at: now,
            message: '$reason：${cookie.name} 已更换为新值',
          );
        } else if (!wasActive) {
          _addEvent(
            credentialId: cookie.id,
            credentialName: cookie.name,
            action: CredentialEventAction.acquired,
            at: now,
            message: '$reason：${cookie.name} 重新可用',
          );
        } else if (refreshed) {
          _addEvent(
            credentialId: cookie.id,
            credentialName: cookie.name,
            action: CredentialEventAction.refreshed,
            at: now,
            message: '$reason：${cookie.name} 有效期已更新',
          );
        }
      }

      for (final entry in existing.entries.toList()) {
        final record = entry.value;
        if (record.kind == CredentialKind.serviceTicket) continue;
        if (incoming.containsKey(record.id)) continue;
        if (record.status != CredentialStatus.active) continue;
        existing[entry.key] = CredentialRecord(
          id: record.id,
          kind: record.kind,
          name: record.name,
          scope: record.scope,
          status: CredentialStatus.missing,
          fingerprint: record.fingerprint,
          acquiredAt: record.acquiredAt,
          updatedAt: now,
          expiresAt: record.expiresAt,
          lastUsedAt: record.lastUsedAt,
          useCount: record.useCount,
          detail: record.detail,
        );
        _addEvent(
          credentialId: record.id,
          credentialName: record.name,
          action: CredentialEventAction.removed,
          at: now,
          message: '$reason：本地会话中已不存在 ${record.name}',
        );
      }

      _records = existing;
    });
  }

  @override
  Future<void> recordServiceTicket({
    required String service,
    required bool success,
    String? fingerprint,
    String? secret,
    String? message,
  }) {
    return _mutate((now) async {
      final scope = _serviceLabel(service);
      final id = 'st:$service';
      final previous = _records[id];
      final credentialName = 'CAS ST  $scope';
      if (!success) {
        final failure = (message ?? '').trim();
        _records[id] = CredentialRecord(
          id: id,
          kind: CredentialKind.serviceTicket,
          name: credentialName,
          scope: service,
          status: CredentialStatus.invalid,
          fingerprint: fingerprint ?? previous?.fingerprint ?? '',
          rawValue: secret,
          acquiredAt: previous?.acquiredAt,
          updatedAt: now,
          expiresAt: previous?.expiresAt,
          lastUsedAt: now,
          useCount: previous?.useCount ?? 0,
          detail: '一次性票据，按 service 独立签发',
          error: failure.isEmpty ? '签发或校验失败' : failure,
        );
        _addEvent(
          credentialId: id,
          credentialName: credentialName,
          action: CredentialEventAction.failed,
          at: now,
          success: false,
          message: failure.isEmpty ? '签发或校验 ST 失败' : failure,
        );
        return;
      }

      final useCount = (previous?.useCount ?? 0) + 1;
      _records[id] = CredentialRecord(
        id: id,
        kind: CredentialKind.serviceTicket,
        name: credentialName,
        scope: service,
        status: CredentialStatus.active,
        fingerprint: fingerprint ?? previous?.fingerprint ?? '',
        rawValue: secret,
        acquiredAt: previous?.acquiredAt ?? now,
        updatedAt: now,
        expiresAt: now.add(ticketFreshFor),
        lastUsedAt: now,
        useCount: useCount,
        detail: '一次性票据；本地保留 ${ticketFreshFor.inMinutes} 分钟新鲜度',
      );
      _addEvent(
        credentialId: id,
        credentialName: credentialName,
        action: CredentialEventAction.used,
        at: now,
        message: '已为 $scope 签发一次性 ST（累计 $useCount 次）',
      );
    });
  }

  @override
  Future<void> markCastgcInvalid({required String reason}) {
    return _mutate((now) async {
      var changed = false;
      final next = <String, CredentialRecord>{};
      for (final entry in _records.entries) {
        final record = entry.value;
        if (record.kind != CredentialKind.castgc ||
            record.status == CredentialStatus.invalid) {
          next[entry.key] = record;
          continue;
        }
        changed = true;
        next[entry.key] = CredentialRecord(
          id: record.id,
          kind: record.kind,
          name: record.name,
          scope: record.scope,
          status: CredentialStatus.invalid,
          fingerprint: record.fingerprint,
          acquiredAt: record.acquiredAt,
          updatedAt: now,
          expiresAt: record.expiresAt,
          lastUsedAt: record.lastUsedAt,
          useCount: record.useCount,
          detail: record.detail,
          error: reason,
        );
        _addEvent(
          credentialId: record.id,
          credentialName: record.name,
          action: CredentialEventAction.failed,
          at: now,
          success: false,
          message: reason,
        );
      }
      if (changed) _records = next;
    });
  }

  @override
  Future<void> clearCredentials({required String reason}) {
    return _mutate((now) async {
      var changed = false;
      final next = <String, CredentialRecord>{};
      for (final entry in _records.entries) {
        final record = entry.value;
        if (record.status == CredentialStatus.active) {
          changed = true;
          next[entry.key] = CredentialRecord(
            id: record.id,
            kind: record.kind,
            name: record.name,
            scope: record.scope,
            status: record.kind == CredentialKind.serviceTicket
                ? CredentialStatus.expired
                : CredentialStatus.missing,
            fingerprint: record.fingerprint,
            acquiredAt: record.acquiredAt,
            updatedAt: now,
            expiresAt: record.expiresAt,
            lastUsedAt: record.lastUsedAt,
            useCount: record.useCount,
            detail: record.detail,
          );
        } else {
          next[entry.key] = record;
        }
      }
      _records = next;
      if (changed) {
        _addEvent(
          credentialId: '',
          credentialName: '凭据管理器',
          action: CredentialEventAction.cleared,
          at: now,
          message: reason,
        );
      }
    });
  }

  /// 手动更新结果本身也记一条全局事件，便于回看“点过但没有成功”。
  Future<void> recordRefresh({required bool success, required String message}) {
    return _mutate((now) async {
      _addEvent(
        credentialId: '',
        credentialName: '凭据管理器',
        action: success
            ? CredentialEventAction.refreshed
            : CredentialEventAction.failed,
        at: now,
        success: success,
        message: message,
      );
    });
  }

  void _expireDue(DateTime now) {
    for (final entry in _records.entries.toList()) {
      final record = entry.value;
      final expiresAt = record.expiresAt;
      if (record.status != CredentialStatus.active ||
          expiresAt == null ||
          expiresAt.isAfter(now)) {
        continue;
      }
      _records[entry.key] = CredentialRecord(
        id: record.id,
        kind: record.kind,
        name: record.name,
        scope: record.scope,
        status: CredentialStatus.expired,
        fingerprint: record.fingerprint,
        acquiredAt: record.acquiredAt,
        updatedAt: now,
        expiresAt: expiresAt,
        lastUsedAt: record.lastUsedAt,
        useCount: record.useCount,
        detail: record.detail,
      );
      _addEvent(
        credentialId: record.id,
        credentialName: record.name,
        action: CredentialEventAction.expired,
        at: now,
        success: false,
        message: record.kind == CredentialKind.serviceTicket
            ? '${record.name} 本地保留期已过，需要重新签发'
            : '${record.name} 已到过期时间，请重新登录或手动更新',
      );
    }
  }

  void _addEvent({
    required String credentialId,
    required String credentialName,
    required CredentialEventAction action,
    required DateTime at,
    required String message,
    bool success = true,
  }) {
    _events.insert(
      0,
      CredentialEvent(
        id: '${at.microsecondsSinceEpoch}-${_sequence++}',
        credentialId: credentialId,
        credentialName: credentialName,
        action: action,
        at: at,
        success: success,
        message: message,
      ),
    );
    if (_events.length > maxEvents) {
      _events = _events.take(maxEvents).toList();
    }
  }

  Future<void> _save() async {
    try {
      await _storage.setString(
        storageKey,
        jsonEncode({
          'version': 1,
          'records': [for (final record in _records.values) record.toJson()],
          'events': [for (final event in _events) event.toJson()],
        }),
      );
    } catch (_) {
      // 日志落盘失败不影响当前会话。
    }
  }

  static String _serviceLabel(String service) {
    final uri = Uri.tryParse(service);
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return service;
  }
}

class _IncomingCookie {
  const _IncomingCookie({
    required this.id,
    required this.kind,
    required this.name,
    required this.scope,
    required this.detail,
    required this.fingerprint,
    required this.rawValue,
    required this.expiresAt,
  });

  final String id;
  final CredentialKind kind;
  final String name;
  final String scope;
  final String detail;
  final String fingerprint;
  final String rawValue;
  final DateTime? expiresAt;
}
