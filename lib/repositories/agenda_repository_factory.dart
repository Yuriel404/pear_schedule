import 'package:flutter/foundation.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../data/agenda_database.dart';
import '../services/preferences_service.dart';
import 'agenda_repository.dart';
import 'drift_agenda_repository.dart';
import 'preferences_agenda_repository.dart';

/// 按平台选择日程仓库实现。
///
/// - Web：SharedPreferences。浏览器里没有 SQLite 文件，Drift 需要额外加载
///   WASM 资源，属于本次范围外的构建改动。
/// - iOS / Android / Windows：Drift。响应式查询、事务与 FTS5 检索都靠它。
///
/// [database] 只给测试用：传一个内存库就能在不碰真实文件的前提下跑契约测试。
AgendaRepository createAgendaRepository({
  required PreferencesService preferences,
  required String accountId,
  AgendaDatabase? database,
  DateTime Function()? now,
  bool ownsDatabase = false,
}) {
  if (database != null) {
    return DriftAgendaRepository(
      database: database,
      accountId: accountId,
      preferences: preferences,
      now: now,
      ownsDatabase: ownsDatabase,
    );
  }
  if (kIsWeb) {
    return PreferencesAgendaRepository(
      preferences,
      accountId: accountId,
      now: now,
    );
  }
  return DriftAgendaRepository(
    database: AgendaDatabase(driftDatabase(name: 'agenda')),
    accountId: accountId,
    preferences: preferences,
    now: now,
    ownsDatabase: true,
  );
}
