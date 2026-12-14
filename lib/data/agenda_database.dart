import 'package:drift/drift.dart';

part 'agenda_database.g.dart';

/// 日程条目表。
///
/// 一条记录同时承载日程（`event`）与待办（`todo`），靠 [kind] 区分，
/// 与 `AgendaEntry` 模型一一对应。字段命名按 SQL 习惯用 snake_case，
/// Drift 会把列名从 Dart 字段名自动转换。
///
/// [deletedAt] 非 null 表示软删除：所有常规查询都必须附加
/// `deleted_at IS NULL`，撤销就是把该列写回 null。
@DataClassName('AgendaEntryRow')
@TableIndex(
  name: 'idx_agenda_entries_account_date',
  columns: {#accountId, #dateKey, #deletedAt},
)
@TableIndex(
  name: 'idx_agenda_entries_account_course',
  columns: {#accountId, #courseKey, #done},
)
class AgendaEntries extends Table {
  TextColumn get id => text()();

  /// 数据分区：正式学号 / `guest` / `demo`。换号即换分区，不共用一份数据。
  TextColumn get accountId => text()();

  /// `event` 或 `todo`。存枚举名而不是序号，避免以后调整枚举顺序时错位。
  TextColumn get kind => text()();

  TextColumn get title => text()();

  TextColumn get note => text().withDefault(const Constant(''))();

  TextColumn get location => text().withDefault(const Constant(''))();

  /// 执行日，`yyyy-MM-dd`。待办可空（未安排）。
  TextColumn get dateKey => text().nullable()();

  /// 硬性截止日，`yyyy-MM-dd`。P0 恒为 null，P1 才开放界面。
  TextColumn get deadlineKey => text().nullable()();

  /// 距零点分钟数。日程为开始时刻，待办为截止时刻。
  IntColumn get startMin => integer().nullable()();

  /// 日程结束时刻，允许大于 1440 表示跨零点；待办恒为 null。
  IntColumn get endMin => integer().nullable()();

  BoolColumn get allDay => boolean().withDefault(const Constant(false))();

  /// 优先级，0 表示未设置。
  IntColumn get priority => integer().withDefault(const Constant(0))();

  BoolColumn get done => boolean().withDefault(const Constant(false))();

  TextColumn get courseKey => text().withDefault(const Constant(''))();

  TextColumn get courseTitle => text().withDefault(const Constant(''))();

  /// RFC 5545 重复规则，null 表示不重复。
  TextColumn get rrule => text().nullable()();

  /// 重复规则的例外日期，JSON 数组文本。
  TextColumn get exdatesJson => text().withDefault(const Constant('[]'))();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get completedAt => integer().nullable()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get version => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 提醒。一条日程可以挂多条（准点、提前 5 分钟、提前 1 天…）。
@DataClassName('AgendaReminderRow')
class AgendaReminders extends Table {
  TextColumn get id => text()();

  TextColumn get entryId =>
      text().references(AgendaEntries, #id, onDelete: KeyAction.cascade)();

  /// 相对开始时刻的偏移分钟数（提前为负）；与 [absoluteAt] 二者取一。
  IntColumn get offsetMinutes => integer().nullable()();

  /// 绝对触发时刻的毫秒时间戳。
  IntColumn get absoluteAt => integer().nullable()();

  /// 提交给系统的通知 id，取消时按它撤回。
  IntColumn get osNotificationId => integer()();

  BoolColumn get fired => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 子任务。单条目上限 20 条，由仓库层校验。
@DataClassName('AgendaSubtaskRow')
class AgendaSubtasks extends Table {
  TextColumn get id => text()();

  TextColumn get entryId =>
      text().references(AgendaEntries, #id, onDelete: KeyAction.cascade)();

  TextColumn get title => text()();

  BoolColumn get done => boolean().withDefault(const Constant(false))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// 重复规则的「单次例外」：改时间、改标题、标记完成或取消某一次。
@DataClassName('AgendaRecurrenceOverrideRow')
class AgendaRecurrenceOverrides extends Table {
  TextColumn get entryId =>
      text().references(AgendaEntries, #id, onDelete: KeyAction.cascade)();

  /// 被改的那一次原本的执行日。
  TextColumn get instanceDateKey => text()();

  TextColumn get overrideTitle => text().nullable()();

  IntColumn get overrideStartMin => integer().nullable()();

  IntColumn get overrideEndMin => integer().nullable()();

  TextColumn get overrideLocation => text().nullable()();

  BoolColumn get done => boolean().nullable()();

  IntColumn get completedAt => integer().nullable()();

  BoolColumn get cancelled => boolean().withDefault(const Constant(false))();

  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {entryId, instanceDateKey};
}

/// 日程与待办的 SQLite 存储。
///
/// 检索用 FTS5 外部内容表（`content='agenda_entries'`），由三个触发器维持：
/// 新增/更新时按 `deleted_at IS NULL` 决定是否入索引，删除时移出。
///
/// 关键细节：FTS5 的 `'delete'` 命令要求给出的列值与索引里的一致，删除一条
/// **从未进过索引**的行（软删除的行）会报 `database disk image is malformed`。
/// 因此两个删除分支都带 `WHERE old.deleted_at IS NULL`。
@DriftDatabase(
  tables: [
    AgendaEntries,
    AgendaReminders,
    AgendaSubtasks,
    AgendaRecurrenceOverrides,
  ],
)
class AgendaDatabase extends _$AgendaDatabase {
  AgendaDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await ensureSearchIndex(rebuild: true);
    },
    onUpgrade: (m, from, to) async {
      // 目前只有 v1。以后加表或列时在此按 from 逐段迁移，不要重建库。
      await m.createAll();
      await ensureSearchIndex();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// 创建 FTS5 虚表与三个同步触发器。
  ///
  /// 全部语句都是 `IF NOT EXISTS`，可以重复执行；虚拟表在 Drift 的
  /// 表声明里表达不了，只能手写 SQL。
  Future<void> ensureSearchIndex({bool rebuild = false}) async {
    await customStatement('''
      CREATE VIRTUAL TABLE IF NOT EXISTS agenda_entries_fts USING fts5(
        title, note, location, course_title,
        content = 'agenda_entries',
        content_rowid = 'rowid'
      )
    ''');
    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS agenda_entries_fts_ai
      AFTER INSERT ON agenda_entries BEGIN
        INSERT INTO agenda_entries_fts(rowid, title, note, location, course_title)
        SELECT new.rowid, new.title, new.note, new.location, new.course_title
        WHERE new.deleted_at IS NULL;
      END
    ''');
    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS agenda_entries_fts_ad
      AFTER DELETE ON agenda_entries BEGIN
        INSERT INTO agenda_entries_fts(
          agenda_entries_fts, rowid, title, note, location, course_title
        )
        SELECT 'delete', old.rowid, old.title, old.note, old.location,
               old.course_title
        WHERE old.deleted_at IS NULL;
      END
    ''');
    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS agenda_entries_fts_au
      AFTER UPDATE ON agenda_entries BEGIN
        INSERT INTO agenda_entries_fts(
          agenda_entries_fts, rowid, title, note, location, course_title
        )
        SELECT 'delete', old.rowid, old.title, old.note, old.location,
               old.course_title
        WHERE old.deleted_at IS NULL;
        INSERT INTO agenda_entries_fts(rowid, title, note, location, course_title)
        SELECT new.rowid, new.title, new.note, new.location, new.course_title
        WHERE new.deleted_at IS NULL;
      END
    ''');
    if (rebuild) {
      await customStatement(
        "INSERT INTO agenda_entries_fts(agenda_entries_fts) VALUES('rebuild')",
      );
    }
  }

  /// 全文检索。只返回未软删除的条目，按 `accountId` 隔离。
  ///
  /// [query] 由调用方给出用户原始输入，这里统一转成 FTS5 的前缀查询，
  /// 避免 `-`、`*` 这类字符被当成语法。
  Future<List<AgendaEntryRow>> search(
    String accountId,
    String query, {
    int limit = 50,
  }) async {
    final tokens = query
        .split(RegExp(r'\s+'))
        .map((token) => token.replaceAll(RegExp(r'''["*:^\-()]'''), ''))
        .where((token) => token.isNotEmpty)
        .map((token) => '"$token"*')
        .toList();
    if (tokens.isEmpty) return const [];
    final rows = await customSelect(
      '''
      SELECT e.* FROM agenda_entries_fts f
      JOIN agenda_entries e ON e.rowid = f.rowid
      WHERE agenda_entries_fts MATCH ?1
        AND e.account_id = ?2
        AND e.deleted_at IS NULL
      ORDER BY rank
      LIMIT ?3
      ''',
      variables: [
        Variable.withString(tokens.join(' ')),
        Variable.withString(accountId),
        Variable.withInt(limit),
      ],
      readsFrom: {agendaEntries},
    ).get();
    // `mapFromRow` 是异步的（要经过类型转换器），逐行转换后保序返回。
    return Future.wait(rows.map(agendaEntries.mapFromRow));
  }

  Future<void> wipeAccount(String accountId) async {
    await (delete(
      agendaEntries,
    )..where((t) => t.accountId.equals(accountId))).go();
  }
}
