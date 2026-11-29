// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agenda_database.dart';

// ignore_for_file: type=lint
class $AgendaEntriesTable extends AgendaEntries
    with TableInfo<$AgendaEntriesTable, AgendaEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgendaEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _locationMeta = const VerificationMeta(
    'location',
  );
  @override
  late final GeneratedColumn<String> location = GeneratedColumn<String>(
    'location',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _dateKeyMeta = const VerificationMeta(
    'dateKey',
  );
  @override
  late final GeneratedColumn<String> dateKey = GeneratedColumn<String>(
    'date_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deadlineKeyMeta = const VerificationMeta(
    'deadlineKey',
  );
  @override
  late final GeneratedColumn<String> deadlineKey = GeneratedColumn<String>(
    'deadline_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _startMinMeta = const VerificationMeta(
    'startMin',
  );
  @override
  late final GeneratedColumn<int> startMin = GeneratedColumn<int>(
    'start_min',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _endMinMeta = const VerificationMeta('endMin');
  @override
  late final GeneratedColumn<int> endMin = GeneratedColumn<int>(
    'end_min',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _allDayMeta = const VerificationMeta('allDay');
  @override
  late final GeneratedColumn<bool> allDay = GeneratedColumn<bool>(
    'all_day',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("all_day" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _doneMeta = const VerificationMeta('done');
  @override
  late final GeneratedColumn<bool> done = GeneratedColumn<bool>(
    'done',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("done" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _courseKeyMeta = const VerificationMeta(
    'courseKey',
  );
  @override
  late final GeneratedColumn<String> courseKey = GeneratedColumn<String>(
    'course_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _courseTitleMeta = const VerificationMeta(
    'courseTitle',
  );
  @override
  late final GeneratedColumn<String> courseTitle = GeneratedColumn<String>(
    'course_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _rruleMeta = const VerificationMeta('rrule');
  @override
  late final GeneratedColumn<String> rrule = GeneratedColumn<String>(
    'rrule',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _exdatesJsonMeta = const VerificationMeta(
    'exdatesJson',
  );
  @override
  late final GeneratedColumn<String> exdatesJson = GeneratedColumn<String>(
    'exdates_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<int> completedAt = GeneratedColumn<int>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    accountId,
    kind,
    title,
    note,
    location,
    dateKey,
    deadlineKey,
    startMin,
    endMin,
    allDay,
    priority,
    done,
    courseKey,
    courseTitle,
    rrule,
    exdatesJson,
    createdAt,
    updatedAt,
    completedAt,
    deletedAt,
    version,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agenda_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgendaEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('location')) {
      context.handle(
        _locationMeta,
        location.isAcceptableOrUnknown(data['location']!, _locationMeta),
      );
    }
    if (data.containsKey('date_key')) {
      context.handle(
        _dateKeyMeta,
        dateKey.isAcceptableOrUnknown(data['date_key']!, _dateKeyMeta),
      );
    }
    if (data.containsKey('deadline_key')) {
      context.handle(
        _deadlineKeyMeta,
        deadlineKey.isAcceptableOrUnknown(
          data['deadline_key']!,
          _deadlineKeyMeta,
        ),
      );
    }
    if (data.containsKey('start_min')) {
      context.handle(
        _startMinMeta,
        startMin.isAcceptableOrUnknown(data['start_min']!, _startMinMeta),
      );
    }
    if (data.containsKey('end_min')) {
      context.handle(
        _endMinMeta,
        endMin.isAcceptableOrUnknown(data['end_min']!, _endMinMeta),
      );
    }
    if (data.containsKey('all_day')) {
      context.handle(
        _allDayMeta,
        allDay.isAcceptableOrUnknown(data['all_day']!, _allDayMeta),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('done')) {
      context.handle(
        _doneMeta,
        done.isAcceptableOrUnknown(data['done']!, _doneMeta),
      );
    }
    if (data.containsKey('course_key')) {
      context.handle(
        _courseKeyMeta,
        courseKey.isAcceptableOrUnknown(data['course_key']!, _courseKeyMeta),
      );
    }
    if (data.containsKey('course_title')) {
      context.handle(
        _courseTitleMeta,
        courseTitle.isAcceptableOrUnknown(
          data['course_title']!,
          _courseTitleMeta,
        ),
      );
    }
    if (data.containsKey('rrule')) {
      context.handle(
        _rruleMeta,
        rrule.isAcceptableOrUnknown(data['rrule']!, _rruleMeta),
      );
    }
    if (data.containsKey('exdates_json')) {
      context.handle(
        _exdatesJsonMeta,
        exdatesJson.isAcceptableOrUnknown(
          data['exdates_json']!,
          _exdatesJsonMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgendaEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgendaEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      location: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}location'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      ),
      deadlineKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}deadline_key'],
      ),
      startMin: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_min'],
      ),
      endMin: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_min'],
      ),
      allDay: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}all_day'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      done: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}done'],
      )!,
      courseKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}course_key'],
      )!,
      courseTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}course_title'],
      )!,
      rrule: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rrule'],
      ),
      exdatesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exdates_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completed_at'],
      ),
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
    );
  }

  @override
  $AgendaEntriesTable createAlias(String alias) {
    return $AgendaEntriesTable(attachedDatabase, alias);
  }
}

class AgendaEntryRow extends DataClass implements Insertable<AgendaEntryRow> {
  final String id;

  /// 数据分区：正式学号 / `guest` / `demo`。换号即换分区，不共用一份数据。
  final String accountId;

  /// `event` 或 `todo`。存枚举名而不是序号，避免以后调整枚举顺序时错位。
  final String kind;
  final String title;
  final String note;
  final String location;

  /// 执行日，`yyyy-MM-dd`。待办可空（未安排）。
  final String? dateKey;

  /// 硬性截止日，`yyyy-MM-dd`。P0 恒为 null，P1 才开放界面。
  final String? deadlineKey;

  /// 距零点分钟数。日程为开始时刻，待办为截止时刻。
  final int? startMin;

  /// 日程结束时刻，允许大于 1440 表示跨零点；待办恒为 null。
  final int? endMin;
  final bool allDay;

  /// 优先级，0 表示未设置。
  final int priority;
  final bool done;
  final String courseKey;
  final String courseTitle;

  /// RFC 5545 重复规则，null 表示不重复。
  final String? rrule;

  /// 重复规则的例外日期，JSON 数组文本。
  final String exdatesJson;
  final int createdAt;
  final int updatedAt;
  final int? completedAt;
  final int? deletedAt;
  final int version;
  const AgendaEntryRow({
    required this.id,
    required this.accountId,
    required this.kind,
    required this.title,
    required this.note,
    required this.location,
    this.dateKey,
    this.deadlineKey,
    this.startMin,
    this.endMin,
    required this.allDay,
    required this.priority,
    required this.done,
    required this.courseKey,
    required this.courseTitle,
    this.rrule,
    required this.exdatesJson,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
    this.deletedAt,
    required this.version,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['account_id'] = Variable<String>(accountId);
    map['kind'] = Variable<String>(kind);
    map['title'] = Variable<String>(title);
    map['note'] = Variable<String>(note);
    map['location'] = Variable<String>(location);
    if (!nullToAbsent || dateKey != null) {
      map['date_key'] = Variable<String>(dateKey);
    }
    if (!nullToAbsent || deadlineKey != null) {
      map['deadline_key'] = Variable<String>(deadlineKey);
    }
    if (!nullToAbsent || startMin != null) {
      map['start_min'] = Variable<int>(startMin);
    }
    if (!nullToAbsent || endMin != null) {
      map['end_min'] = Variable<int>(endMin);
    }
    map['all_day'] = Variable<bool>(allDay);
    map['priority'] = Variable<int>(priority);
    map['done'] = Variable<bool>(done);
    map['course_key'] = Variable<String>(courseKey);
    map['course_title'] = Variable<String>(courseTitle);
    if (!nullToAbsent || rrule != null) {
      map['rrule'] = Variable<String>(rrule);
    }
    map['exdates_json'] = Variable<String>(exdatesJson);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<int>(completedAt);
    }
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['version'] = Variable<int>(version);
    return map;
  }

  AgendaEntriesCompanion toCompanion(bool nullToAbsent) {
    return AgendaEntriesCompanion(
      id: Value(id),
      accountId: Value(accountId),
      kind: Value(kind),
      title: Value(title),
      note: Value(note),
      location: Value(location),
      dateKey: dateKey == null && nullToAbsent
          ? const Value.absent()
          : Value(dateKey),
      deadlineKey: deadlineKey == null && nullToAbsent
          ? const Value.absent()
          : Value(deadlineKey),
      startMin: startMin == null && nullToAbsent
          ? const Value.absent()
          : Value(startMin),
      endMin: endMin == null && nullToAbsent
          ? const Value.absent()
          : Value(endMin),
      allDay: Value(allDay),
      priority: Value(priority),
      done: Value(done),
      courseKey: Value(courseKey),
      courseTitle: Value(courseTitle),
      rrule: rrule == null && nullToAbsent
          ? const Value.absent()
          : Value(rrule),
      exdatesJson: Value(exdatesJson),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      version: Value(version),
    );
  }

  factory AgendaEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgendaEntryRow(
      id: serializer.fromJson<String>(json['id']),
      accountId: serializer.fromJson<String>(json['accountId']),
      kind: serializer.fromJson<String>(json['kind']),
      title: serializer.fromJson<String>(json['title']),
      note: serializer.fromJson<String>(json['note']),
      location: serializer.fromJson<String>(json['location']),
      dateKey: serializer.fromJson<String?>(json['dateKey']),
      deadlineKey: serializer.fromJson<String?>(json['deadlineKey']),
      startMin: serializer.fromJson<int?>(json['startMin']),
      endMin: serializer.fromJson<int?>(json['endMin']),
      allDay: serializer.fromJson<bool>(json['allDay']),
      priority: serializer.fromJson<int>(json['priority']),
      done: serializer.fromJson<bool>(json['done']),
      courseKey: serializer.fromJson<String>(json['courseKey']),
      courseTitle: serializer.fromJson<String>(json['courseTitle']),
      rrule: serializer.fromJson<String?>(json['rrule']),
      exdatesJson: serializer.fromJson<String>(json['exdatesJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      completedAt: serializer.fromJson<int?>(json['completedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      version: serializer.fromJson<int>(json['version']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'accountId': serializer.toJson<String>(accountId),
      'kind': serializer.toJson<String>(kind),
      'title': serializer.toJson<String>(title),
      'note': serializer.toJson<String>(note),
      'location': serializer.toJson<String>(location),
      'dateKey': serializer.toJson<String?>(dateKey),
      'deadlineKey': serializer.toJson<String?>(deadlineKey),
      'startMin': serializer.toJson<int?>(startMin),
      'endMin': serializer.toJson<int?>(endMin),
      'allDay': serializer.toJson<bool>(allDay),
      'priority': serializer.toJson<int>(priority),
      'done': serializer.toJson<bool>(done),
      'courseKey': serializer.toJson<String>(courseKey),
      'courseTitle': serializer.toJson<String>(courseTitle),
      'rrule': serializer.toJson<String?>(rrule),
      'exdatesJson': serializer.toJson<String>(exdatesJson),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'completedAt': serializer.toJson<int?>(completedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'version': serializer.toJson<int>(version),
    };
  }

  AgendaEntryRow copyWith({
    String? id,
    String? accountId,
    String? kind,
    String? title,
    String? note,
    String? location,
    Value<String?> dateKey = const Value.absent(),
    Value<String?> deadlineKey = const Value.absent(),
    Value<int?> startMin = const Value.absent(),
    Value<int?> endMin = const Value.absent(),
    bool? allDay,
    int? priority,
    bool? done,
    String? courseKey,
    String? courseTitle,
    Value<String?> rrule = const Value.absent(),
    String? exdatesJson,
    int? createdAt,
    int? updatedAt,
    Value<int?> completedAt = const Value.absent(),
    Value<int?> deletedAt = const Value.absent(),
    int? version,
  }) => AgendaEntryRow(
    id: id ?? this.id,
    accountId: accountId ?? this.accountId,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    note: note ?? this.note,
    location: location ?? this.location,
    dateKey: dateKey.present ? dateKey.value : this.dateKey,
    deadlineKey: deadlineKey.present ? deadlineKey.value : this.deadlineKey,
    startMin: startMin.present ? startMin.value : this.startMin,
    endMin: endMin.present ? endMin.value : this.endMin,
    allDay: allDay ?? this.allDay,
    priority: priority ?? this.priority,
    done: done ?? this.done,
    courseKey: courseKey ?? this.courseKey,
    courseTitle: courseTitle ?? this.courseTitle,
    rrule: rrule.present ? rrule.value : this.rrule,
    exdatesJson: exdatesJson ?? this.exdatesJson,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    version: version ?? this.version,
  );
  AgendaEntryRow copyWithCompanion(AgendaEntriesCompanion data) {
    return AgendaEntryRow(
      id: data.id.present ? data.id.value : this.id,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      note: data.note.present ? data.note.value : this.note,
      location: data.location.present ? data.location.value : this.location,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      deadlineKey: data.deadlineKey.present
          ? data.deadlineKey.value
          : this.deadlineKey,
      startMin: data.startMin.present ? data.startMin.value : this.startMin,
      endMin: data.endMin.present ? data.endMin.value : this.endMin,
      allDay: data.allDay.present ? data.allDay.value : this.allDay,
      priority: data.priority.present ? data.priority.value : this.priority,
      done: data.done.present ? data.done.value : this.done,
      courseKey: data.courseKey.present ? data.courseKey.value : this.courseKey,
      courseTitle: data.courseTitle.present
          ? data.courseTitle.value
          : this.courseTitle,
      rrule: data.rrule.present ? data.rrule.value : this.rrule,
      exdatesJson: data.exdatesJson.present
          ? data.exdatesJson.value
          : this.exdatesJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      version: data.version.present ? data.version.value : this.version,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgendaEntryRow(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('location: $location, ')
          ..write('dateKey: $dateKey, ')
          ..write('deadlineKey: $deadlineKey, ')
          ..write('startMin: $startMin, ')
          ..write('endMin: $endMin, ')
          ..write('allDay: $allDay, ')
          ..write('priority: $priority, ')
          ..write('done: $done, ')
          ..write('courseKey: $courseKey, ')
          ..write('courseTitle: $courseTitle, ')
          ..write('rrule: $rrule, ')
          ..write('exdatesJson: $exdatesJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('completedAt: $completedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('version: $version')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    accountId,
    kind,
    title,
    note,
    location,
    dateKey,
    deadlineKey,
    startMin,
    endMin,
    allDay,
    priority,
    done,
    courseKey,
    courseTitle,
    rrule,
    exdatesJson,
    createdAt,
    updatedAt,
    completedAt,
    deletedAt,
    version,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgendaEntryRow &&
          other.id == this.id &&
          other.accountId == this.accountId &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.note == this.note &&
          other.location == this.location &&
          other.dateKey == this.dateKey &&
          other.deadlineKey == this.deadlineKey &&
          other.startMin == this.startMin &&
          other.endMin == this.endMin &&
          other.allDay == this.allDay &&
          other.priority == this.priority &&
          other.done == this.done &&
          other.courseKey == this.courseKey &&
          other.courseTitle == this.courseTitle &&
          other.rrule == this.rrule &&
          other.exdatesJson == this.exdatesJson &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.completedAt == this.completedAt &&
          other.deletedAt == this.deletedAt &&
          other.version == this.version);
}

class AgendaEntriesCompanion extends UpdateCompanion<AgendaEntryRow> {
  final Value<String> id;
  final Value<String> accountId;
  final Value<String> kind;
  final Value<String> title;
  final Value<String> note;
  final Value<String> location;
  final Value<String?> dateKey;
  final Value<String?> deadlineKey;
  final Value<int?> startMin;
  final Value<int?> endMin;
  final Value<bool> allDay;
  final Value<int> priority;
  final Value<bool> done;
  final Value<String> courseKey;
  final Value<String> courseTitle;
  final Value<String?> rrule;
  final Value<String> exdatesJson;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> completedAt;
  final Value<int?> deletedAt;
  final Value<int> version;
  final Value<int> rowid;
  const AgendaEntriesCompanion({
    this.id = const Value.absent(),
    this.accountId = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.note = const Value.absent(),
    this.location = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.deadlineKey = const Value.absent(),
    this.startMin = const Value.absent(),
    this.endMin = const Value.absent(),
    this.allDay = const Value.absent(),
    this.priority = const Value.absent(),
    this.done = const Value.absent(),
    this.courseKey = const Value.absent(),
    this.courseTitle = const Value.absent(),
    this.rrule = const Value.absent(),
    this.exdatesJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgendaEntriesCompanion.insert({
    required String id,
    required String accountId,
    required String kind,
    required String title,
    this.note = const Value.absent(),
    this.location = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.deadlineKey = const Value.absent(),
    this.startMin = const Value.absent(),
    this.endMin = const Value.absent(),
    this.allDay = const Value.absent(),
    this.priority = const Value.absent(),
    this.done = const Value.absent(),
    this.courseKey = const Value.absent(),
    this.courseTitle = const Value.absent(),
    this.rrule = const Value.absent(),
    this.exdatesJson = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.completedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.version = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       accountId = Value(accountId),
       kind = Value(kind),
       title = Value(title),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<AgendaEntryRow> custom({
    Expression<String>? id,
    Expression<String>? accountId,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<String>? note,
    Expression<String>? location,
    Expression<String>? dateKey,
    Expression<String>? deadlineKey,
    Expression<int>? startMin,
    Expression<int>? endMin,
    Expression<bool>? allDay,
    Expression<int>? priority,
    Expression<bool>? done,
    Expression<String>? courseKey,
    Expression<String>? courseTitle,
    Expression<String>? rrule,
    Expression<String>? exdatesJson,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? completedAt,
    Expression<int>? deletedAt,
    Expression<int>? version,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (accountId != null) 'account_id': accountId,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (note != null) 'note': note,
      if (location != null) 'location': location,
      if (dateKey != null) 'date_key': dateKey,
      if (deadlineKey != null) 'deadline_key': deadlineKey,
      if (startMin != null) 'start_min': startMin,
      if (endMin != null) 'end_min': endMin,
      if (allDay != null) 'all_day': allDay,
      if (priority != null) 'priority': priority,
      if (done != null) 'done': done,
      if (courseKey != null) 'course_key': courseKey,
      if (courseTitle != null) 'course_title': courseTitle,
      if (rrule != null) 'rrule': rrule,
      if (exdatesJson != null) 'exdates_json': exdatesJson,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (completedAt != null) 'completed_at': completedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (version != null) 'version': version,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgendaEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? accountId,
    Value<String>? kind,
    Value<String>? title,
    Value<String>? note,
    Value<String>? location,
    Value<String?>? dateKey,
    Value<String?>? deadlineKey,
    Value<int?>? startMin,
    Value<int?>? endMin,
    Value<bool>? allDay,
    Value<int>? priority,
    Value<bool>? done,
    Value<String>? courseKey,
    Value<String>? courseTitle,
    Value<String?>? rrule,
    Value<String>? exdatesJson,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? completedAt,
    Value<int?>? deletedAt,
    Value<int>? version,
    Value<int>? rowid,
  }) {
    return AgendaEntriesCompanion(
      id: id ?? this.id,
      accountId: accountId ?? this.accountId,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      note: note ?? this.note,
      location: location ?? this.location,
      dateKey: dateKey ?? this.dateKey,
      deadlineKey: deadlineKey ?? this.deadlineKey,
      startMin: startMin ?? this.startMin,
      endMin: endMin ?? this.endMin,
      allDay: allDay ?? this.allDay,
      priority: priority ?? this.priority,
      done: done ?? this.done,
      courseKey: courseKey ?? this.courseKey,
      courseTitle: courseTitle ?? this.courseTitle,
      rrule: rrule ?? this.rrule,
      exdatesJson: exdatesJson ?? this.exdatesJson,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: completedAt ?? this.completedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      version: version ?? this.version,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (location.present) {
      map['location'] = Variable<String>(location.value);
    }
    if (dateKey.present) {
      map['date_key'] = Variable<String>(dateKey.value);
    }
    if (deadlineKey.present) {
      map['deadline_key'] = Variable<String>(deadlineKey.value);
    }
    if (startMin.present) {
      map['start_min'] = Variable<int>(startMin.value);
    }
    if (endMin.present) {
      map['end_min'] = Variable<int>(endMin.value);
    }
    if (allDay.present) {
      map['all_day'] = Variable<bool>(allDay.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (done.present) {
      map['done'] = Variable<bool>(done.value);
    }
    if (courseKey.present) {
      map['course_key'] = Variable<String>(courseKey.value);
    }
    if (courseTitle.present) {
      map['course_title'] = Variable<String>(courseTitle.value);
    }
    if (rrule.present) {
      map['rrule'] = Variable<String>(rrule.value);
    }
    if (exdatesJson.present) {
      map['exdates_json'] = Variable<String>(exdatesJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<int>(completedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgendaEntriesCompanion(')
          ..write('id: $id, ')
          ..write('accountId: $accountId, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('note: $note, ')
          ..write('location: $location, ')
          ..write('dateKey: $dateKey, ')
          ..write('deadlineKey: $deadlineKey, ')
          ..write('startMin: $startMin, ')
          ..write('endMin: $endMin, ')
          ..write('allDay: $allDay, ')
          ..write('priority: $priority, ')
          ..write('done: $done, ')
          ..write('courseKey: $courseKey, ')
          ..write('courseTitle: $courseTitle, ')
          ..write('rrule: $rrule, ')
          ..write('exdatesJson: $exdatesJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('completedAt: $completedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('version: $version, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgendaRemindersTable extends AgendaReminders
    with TableInfo<$AgendaRemindersTable, AgendaReminderRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgendaRemindersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES agenda_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _offsetMinutesMeta = const VerificationMeta(
    'offsetMinutes',
  );
  @override
  late final GeneratedColumn<int> offsetMinutes = GeneratedColumn<int>(
    'offset_minutes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _absoluteAtMeta = const VerificationMeta(
    'absoluteAt',
  );
  @override
  late final GeneratedColumn<int> absoluteAt = GeneratedColumn<int>(
    'absolute_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _osNotificationIdMeta = const VerificationMeta(
    'osNotificationId',
  );
  @override
  late final GeneratedColumn<int> osNotificationId = GeneratedColumn<int>(
    'os_notification_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _firedMeta = const VerificationMeta('fired');
  @override
  late final GeneratedColumn<bool> fired = GeneratedColumn<bool>(
    'fired',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("fired" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entryId,
    offsetMinutes,
    absoluteAt,
    osNotificationId,
    fired,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agenda_reminders';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgendaReminderRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('offset_minutes')) {
      context.handle(
        _offsetMinutesMeta,
        offsetMinutes.isAcceptableOrUnknown(
          data['offset_minutes']!,
          _offsetMinutesMeta,
        ),
      );
    }
    if (data.containsKey('absolute_at')) {
      context.handle(
        _absoluteAtMeta,
        absoluteAt.isAcceptableOrUnknown(data['absolute_at']!, _absoluteAtMeta),
      );
    }
    if (data.containsKey('os_notification_id')) {
      context.handle(
        _osNotificationIdMeta,
        osNotificationId.isAcceptableOrUnknown(
          data['os_notification_id']!,
          _osNotificationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_osNotificationIdMeta);
    }
    if (data.containsKey('fired')) {
      context.handle(
        _firedMeta,
        fired.isAcceptableOrUnknown(data['fired']!, _firedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgendaReminderRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgendaReminderRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      offsetMinutes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}offset_minutes'],
      ),
      absoluteAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}absolute_at'],
      ),
      osNotificationId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}os_notification_id'],
      )!,
      fired: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}fired'],
      )!,
    );
  }

  @override
  $AgendaRemindersTable createAlias(String alias) {
    return $AgendaRemindersTable(attachedDatabase, alias);
  }
}

class AgendaReminderRow extends DataClass
    implements Insertable<AgendaReminderRow> {
  final String id;
  final String entryId;

  /// 相对开始时刻的偏移分钟数（提前为负）；与 [absoluteAt] 二者取一。
  final int? offsetMinutes;

  /// 绝对触发时刻的毫秒时间戳。
  final int? absoluteAt;

  /// 提交给系统的通知 id，取消时按它撤回。
  final int osNotificationId;
  final bool fired;
  const AgendaReminderRow({
    required this.id,
    required this.entryId,
    this.offsetMinutes,
    this.absoluteAt,
    required this.osNotificationId,
    required this.fired,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['entry_id'] = Variable<String>(entryId);
    if (!nullToAbsent || offsetMinutes != null) {
      map['offset_minutes'] = Variable<int>(offsetMinutes);
    }
    if (!nullToAbsent || absoluteAt != null) {
      map['absolute_at'] = Variable<int>(absoluteAt);
    }
    map['os_notification_id'] = Variable<int>(osNotificationId);
    map['fired'] = Variable<bool>(fired);
    return map;
  }

  AgendaRemindersCompanion toCompanion(bool nullToAbsent) {
    return AgendaRemindersCompanion(
      id: Value(id),
      entryId: Value(entryId),
      offsetMinutes: offsetMinutes == null && nullToAbsent
          ? const Value.absent()
          : Value(offsetMinutes),
      absoluteAt: absoluteAt == null && nullToAbsent
          ? const Value.absent()
          : Value(absoluteAt),
      osNotificationId: Value(osNotificationId),
      fired: Value(fired),
    );
  }

  factory AgendaReminderRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgendaReminderRow(
      id: serializer.fromJson<String>(json['id']),
      entryId: serializer.fromJson<String>(json['entryId']),
      offsetMinutes: serializer.fromJson<int?>(json['offsetMinutes']),
      absoluteAt: serializer.fromJson<int?>(json['absoluteAt']),
      osNotificationId: serializer.fromJson<int>(json['osNotificationId']),
      fired: serializer.fromJson<bool>(json['fired']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'entryId': serializer.toJson<String>(entryId),
      'offsetMinutes': serializer.toJson<int?>(offsetMinutes),
      'absoluteAt': serializer.toJson<int?>(absoluteAt),
      'osNotificationId': serializer.toJson<int>(osNotificationId),
      'fired': serializer.toJson<bool>(fired),
    };
  }

  AgendaReminderRow copyWith({
    String? id,
    String? entryId,
    Value<int?> offsetMinutes = const Value.absent(),
    Value<int?> absoluteAt = const Value.absent(),
    int? osNotificationId,
    bool? fired,
  }) => AgendaReminderRow(
    id: id ?? this.id,
    entryId: entryId ?? this.entryId,
    offsetMinutes: offsetMinutes.present
        ? offsetMinutes.value
        : this.offsetMinutes,
    absoluteAt: absoluteAt.present ? absoluteAt.value : this.absoluteAt,
    osNotificationId: osNotificationId ?? this.osNotificationId,
    fired: fired ?? this.fired,
  );
  AgendaReminderRow copyWithCompanion(AgendaRemindersCompanion data) {
    return AgendaReminderRow(
      id: data.id.present ? data.id.value : this.id,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      offsetMinutes: data.offsetMinutes.present
          ? data.offsetMinutes.value
          : this.offsetMinutes,
      absoluteAt: data.absoluteAt.present
          ? data.absoluteAt.value
          : this.absoluteAt,
      osNotificationId: data.osNotificationId.present
          ? data.osNotificationId.value
          : this.osNotificationId,
      fired: data.fired.present ? data.fired.value : this.fired,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgendaReminderRow(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('offsetMinutes: $offsetMinutes, ')
          ..write('absoluteAt: $absoluteAt, ')
          ..write('osNotificationId: $osNotificationId, ')
          ..write('fired: $fired')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entryId,
    offsetMinutes,
    absoluteAt,
    osNotificationId,
    fired,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgendaReminderRow &&
          other.id == this.id &&
          other.entryId == this.entryId &&
          other.offsetMinutes == this.offsetMinutes &&
          other.absoluteAt == this.absoluteAt &&
          other.osNotificationId == this.osNotificationId &&
          other.fired == this.fired);
}

class AgendaRemindersCompanion extends UpdateCompanion<AgendaReminderRow> {
  final Value<String> id;
  final Value<String> entryId;
  final Value<int?> offsetMinutes;
  final Value<int?> absoluteAt;
  final Value<int> osNotificationId;
  final Value<bool> fired;
  final Value<int> rowid;
  const AgendaRemindersCompanion({
    this.id = const Value.absent(),
    this.entryId = const Value.absent(),
    this.offsetMinutes = const Value.absent(),
    this.absoluteAt = const Value.absent(),
    this.osNotificationId = const Value.absent(),
    this.fired = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgendaRemindersCompanion.insert({
    required String id,
    required String entryId,
    this.offsetMinutes = const Value.absent(),
    this.absoluteAt = const Value.absent(),
    required int osNotificationId,
    this.fired = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       entryId = Value(entryId),
       osNotificationId = Value(osNotificationId);
  static Insertable<AgendaReminderRow> custom({
    Expression<String>? id,
    Expression<String>? entryId,
    Expression<int>? offsetMinutes,
    Expression<int>? absoluteAt,
    Expression<int>? osNotificationId,
    Expression<bool>? fired,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entryId != null) 'entry_id': entryId,
      if (offsetMinutes != null) 'offset_minutes': offsetMinutes,
      if (absoluteAt != null) 'absolute_at': absoluteAt,
      if (osNotificationId != null) 'os_notification_id': osNotificationId,
      if (fired != null) 'fired': fired,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgendaRemindersCompanion copyWith({
    Value<String>? id,
    Value<String>? entryId,
    Value<int?>? offsetMinutes,
    Value<int?>? absoluteAt,
    Value<int>? osNotificationId,
    Value<bool>? fired,
    Value<int>? rowid,
  }) {
    return AgendaRemindersCompanion(
      id: id ?? this.id,
      entryId: entryId ?? this.entryId,
      offsetMinutes: offsetMinutes ?? this.offsetMinutes,
      absoluteAt: absoluteAt ?? this.absoluteAt,
      osNotificationId: osNotificationId ?? this.osNotificationId,
      fired: fired ?? this.fired,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (offsetMinutes.present) {
      map['offset_minutes'] = Variable<int>(offsetMinutes.value);
    }
    if (absoluteAt.present) {
      map['absolute_at'] = Variable<int>(absoluteAt.value);
    }
    if (osNotificationId.present) {
      map['os_notification_id'] = Variable<int>(osNotificationId.value);
    }
    if (fired.present) {
      map['fired'] = Variable<bool>(fired.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgendaRemindersCompanion(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('offsetMinutes: $offsetMinutes, ')
          ..write('absoluteAt: $absoluteAt, ')
          ..write('osNotificationId: $osNotificationId, ')
          ..write('fired: $fired, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgendaSubtasksTable extends AgendaSubtasks
    with TableInfo<$AgendaSubtasksTable, AgendaSubtaskRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgendaSubtasksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES agenda_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _doneMeta = const VerificationMeta('done');
  @override
  late final GeneratedColumn<bool> done = GeneratedColumn<bool>(
    'done',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("done" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entryId,
    title,
    done,
    sortOrder,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agenda_subtasks';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgendaSubtaskRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('done')) {
      context.handle(
        _doneMeta,
        done.isAcceptableOrUnknown(data['done']!, _doneMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgendaSubtaskRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgendaSubtaskRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      done: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}done'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AgendaSubtasksTable createAlias(String alias) {
    return $AgendaSubtasksTable(attachedDatabase, alias);
  }
}

class AgendaSubtaskRow extends DataClass
    implements Insertable<AgendaSubtaskRow> {
  final String id;
  final String entryId;
  final String title;
  final bool done;
  final int sortOrder;
  final int updatedAt;
  const AgendaSubtaskRow({
    required this.id,
    required this.entryId,
    required this.title,
    required this.done,
    required this.sortOrder,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['entry_id'] = Variable<String>(entryId);
    map['title'] = Variable<String>(title);
    map['done'] = Variable<bool>(done);
    map['sort_order'] = Variable<int>(sortOrder);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  AgendaSubtasksCompanion toCompanion(bool nullToAbsent) {
    return AgendaSubtasksCompanion(
      id: Value(id),
      entryId: Value(entryId),
      title: Value(title),
      done: Value(done),
      sortOrder: Value(sortOrder),
      updatedAt: Value(updatedAt),
    );
  }

  factory AgendaSubtaskRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgendaSubtaskRow(
      id: serializer.fromJson<String>(json['id']),
      entryId: serializer.fromJson<String>(json['entryId']),
      title: serializer.fromJson<String>(json['title']),
      done: serializer.fromJson<bool>(json['done']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'entryId': serializer.toJson<String>(entryId),
      'title': serializer.toJson<String>(title),
      'done': serializer.toJson<bool>(done),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  AgendaSubtaskRow copyWith({
    String? id,
    String? entryId,
    String? title,
    bool? done,
    int? sortOrder,
    int? updatedAt,
  }) => AgendaSubtaskRow(
    id: id ?? this.id,
    entryId: entryId ?? this.entryId,
    title: title ?? this.title,
    done: done ?? this.done,
    sortOrder: sortOrder ?? this.sortOrder,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AgendaSubtaskRow copyWithCompanion(AgendaSubtasksCompanion data) {
    return AgendaSubtaskRow(
      id: data.id.present ? data.id.value : this.id,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      title: data.title.present ? data.title.value : this.title,
      done: data.done.present ? data.done.value : this.done,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgendaSubtaskRow(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('title: $title, ')
          ..write('done: $done, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, entryId, title, done, sortOrder, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgendaSubtaskRow &&
          other.id == this.id &&
          other.entryId == this.entryId &&
          other.title == this.title &&
          other.done == this.done &&
          other.sortOrder == this.sortOrder &&
          other.updatedAt == this.updatedAt);
}

class AgendaSubtasksCompanion extends UpdateCompanion<AgendaSubtaskRow> {
  final Value<String> id;
  final Value<String> entryId;
  final Value<String> title;
  final Value<bool> done;
  final Value<int> sortOrder;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const AgendaSubtasksCompanion({
    this.id = const Value.absent(),
    this.entryId = const Value.absent(),
    this.title = const Value.absent(),
    this.done = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgendaSubtasksCompanion.insert({
    required String id,
    required String entryId,
    required String title,
    this.done = const Value.absent(),
    this.sortOrder = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       entryId = Value(entryId),
       title = Value(title),
       updatedAt = Value(updatedAt);
  static Insertable<AgendaSubtaskRow> custom({
    Expression<String>? id,
    Expression<String>? entryId,
    Expression<String>? title,
    Expression<bool>? done,
    Expression<int>? sortOrder,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entryId != null) 'entry_id': entryId,
      if (title != null) 'title': title,
      if (done != null) 'done': done,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgendaSubtasksCompanion copyWith({
    Value<String>? id,
    Value<String>? entryId,
    Value<String>? title,
    Value<bool>? done,
    Value<int>? sortOrder,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return AgendaSubtasksCompanion(
      id: id ?? this.id,
      entryId: entryId ?? this.entryId,
      title: title ?? this.title,
      done: done ?? this.done,
      sortOrder: sortOrder ?? this.sortOrder,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (done.present) {
      map['done'] = Variable<bool>(done.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgendaSubtasksCompanion(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('title: $title, ')
          ..write('done: $done, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgendaRecurrenceOverridesTable extends AgendaRecurrenceOverrides
    with
        TableInfo<
          $AgendaRecurrenceOverridesTable,
          AgendaRecurrenceOverrideRow
        > {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgendaRecurrenceOverridesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES agenda_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _instanceDateKeyMeta = const VerificationMeta(
    'instanceDateKey',
  );
  @override
  late final GeneratedColumn<String> instanceDateKey = GeneratedColumn<String>(
    'instance_date_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _overrideTitleMeta = const VerificationMeta(
    'overrideTitle',
  );
  @override
  late final GeneratedColumn<String> overrideTitle = GeneratedColumn<String>(
    'override_title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _overrideStartMinMeta = const VerificationMeta(
    'overrideStartMin',
  );
  @override
  late final GeneratedColumn<int> overrideStartMin = GeneratedColumn<int>(
    'override_start_min',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _overrideEndMinMeta = const VerificationMeta(
    'overrideEndMin',
  );
  @override
  late final GeneratedColumn<int> overrideEndMin = GeneratedColumn<int>(
    'override_end_min',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _overrideLocationMeta = const VerificationMeta(
    'overrideLocation',
  );
  @override
  late final GeneratedColumn<String> overrideLocation = GeneratedColumn<String>(
    'override_location',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _doneMeta = const VerificationMeta('done');
  @override
  late final GeneratedColumn<bool> done = GeneratedColumn<bool>(
    'done',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("done" IN (0, 1))',
    ),
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<int> completedAt = GeneratedColumn<int>(
    'completed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cancelledMeta = const VerificationMeta(
    'cancelled',
  );
  @override
  late final GeneratedColumn<bool> cancelled = GeneratedColumn<bool>(
    'cancelled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("cancelled" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    entryId,
    instanceDateKey,
    overrideTitle,
    overrideStartMin,
    overrideEndMin,
    overrideLocation,
    done,
    completedAt,
    cancelled,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agenda_recurrence_overrides';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgendaRecurrenceOverrideRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('instance_date_key')) {
      context.handle(
        _instanceDateKeyMeta,
        instanceDateKey.isAcceptableOrUnknown(
          data['instance_date_key']!,
          _instanceDateKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_instanceDateKeyMeta);
    }
    if (data.containsKey('override_title')) {
      context.handle(
        _overrideTitleMeta,
        overrideTitle.isAcceptableOrUnknown(
          data['override_title']!,
          _overrideTitleMeta,
        ),
      );
    }
    if (data.containsKey('override_start_min')) {
      context.handle(
        _overrideStartMinMeta,
        overrideStartMin.isAcceptableOrUnknown(
          data['override_start_min']!,
          _overrideStartMinMeta,
        ),
      );
    }
    if (data.containsKey('override_end_min')) {
      context.handle(
        _overrideEndMinMeta,
        overrideEndMin.isAcceptableOrUnknown(
          data['override_end_min']!,
          _overrideEndMinMeta,
        ),
      );
    }
    if (data.containsKey('override_location')) {
      context.handle(
        _overrideLocationMeta,
        overrideLocation.isAcceptableOrUnknown(
          data['override_location']!,
          _overrideLocationMeta,
        ),
      );
    }
    if (data.containsKey('done')) {
      context.handle(
        _doneMeta,
        done.isAcceptableOrUnknown(data['done']!, _doneMeta),
      );
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    }
    if (data.containsKey('cancelled')) {
      context.handle(
        _cancelledMeta,
        cancelled.isAcceptableOrUnknown(data['cancelled']!, _cancelledMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entryId, instanceDateKey};
  @override
  AgendaRecurrenceOverrideRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgendaRecurrenceOverrideRow(
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      instanceDateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}instance_date_key'],
      )!,
      overrideTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}override_title'],
      ),
      overrideStartMin: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}override_start_min'],
      ),
      overrideEndMin: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}override_end_min'],
      ),
      overrideLocation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}override_location'],
      ),
      done: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}done'],
      ),
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completed_at'],
      ),
      cancelled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}cancelled'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AgendaRecurrenceOverridesTable createAlias(String alias) {
    return $AgendaRecurrenceOverridesTable(attachedDatabase, alias);
  }
}

class AgendaRecurrenceOverrideRow extends DataClass
    implements Insertable<AgendaRecurrenceOverrideRow> {
  final String entryId;

  /// 被改的那一次原本的执行日。
  final String instanceDateKey;
  final String? overrideTitle;
  final int? overrideStartMin;
  final int? overrideEndMin;
  final String? overrideLocation;
  final bool? done;
  final int? completedAt;
  final bool cancelled;
  final int updatedAt;
  const AgendaRecurrenceOverrideRow({
    required this.entryId,
    required this.instanceDateKey,
    this.overrideTitle,
    this.overrideStartMin,
    this.overrideEndMin,
    this.overrideLocation,
    this.done,
    this.completedAt,
    required this.cancelled,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entry_id'] = Variable<String>(entryId);
    map['instance_date_key'] = Variable<String>(instanceDateKey);
    if (!nullToAbsent || overrideTitle != null) {
      map['override_title'] = Variable<String>(overrideTitle);
    }
    if (!nullToAbsent || overrideStartMin != null) {
      map['override_start_min'] = Variable<int>(overrideStartMin);
    }
    if (!nullToAbsent || overrideEndMin != null) {
      map['override_end_min'] = Variable<int>(overrideEndMin);
    }
    if (!nullToAbsent || overrideLocation != null) {
      map['override_location'] = Variable<String>(overrideLocation);
    }
    if (!nullToAbsent || done != null) {
      map['done'] = Variable<bool>(done);
    }
    if (!nullToAbsent || completedAt != null) {
      map['completed_at'] = Variable<int>(completedAt);
    }
    map['cancelled'] = Variable<bool>(cancelled);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  AgendaRecurrenceOverridesCompanion toCompanion(bool nullToAbsent) {
    return AgendaRecurrenceOverridesCompanion(
      entryId: Value(entryId),
      instanceDateKey: Value(instanceDateKey),
      overrideTitle: overrideTitle == null && nullToAbsent
          ? const Value.absent()
          : Value(overrideTitle),
      overrideStartMin: overrideStartMin == null && nullToAbsent
          ? const Value.absent()
          : Value(overrideStartMin),
      overrideEndMin: overrideEndMin == null && nullToAbsent
          ? const Value.absent()
          : Value(overrideEndMin),
      overrideLocation: overrideLocation == null && nullToAbsent
          ? const Value.absent()
          : Value(overrideLocation),
      done: done == null && nullToAbsent ? const Value.absent() : Value(done),
      completedAt: completedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(completedAt),
      cancelled: Value(cancelled),
      updatedAt: Value(updatedAt),
    );
  }

  factory AgendaRecurrenceOverrideRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgendaRecurrenceOverrideRow(
      entryId: serializer.fromJson<String>(json['entryId']),
      instanceDateKey: serializer.fromJson<String>(json['instanceDateKey']),
      overrideTitle: serializer.fromJson<String?>(json['overrideTitle']),
      overrideStartMin: serializer.fromJson<int?>(json['overrideStartMin']),
      overrideEndMin: serializer.fromJson<int?>(json['overrideEndMin']),
      overrideLocation: serializer.fromJson<String?>(json['overrideLocation']),
      done: serializer.fromJson<bool?>(json['done']),
      completedAt: serializer.fromJson<int?>(json['completedAt']),
      cancelled: serializer.fromJson<bool>(json['cancelled']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entryId': serializer.toJson<String>(entryId),
      'instanceDateKey': serializer.toJson<String>(instanceDateKey),
      'overrideTitle': serializer.toJson<String?>(overrideTitle),
      'overrideStartMin': serializer.toJson<int?>(overrideStartMin),
      'overrideEndMin': serializer.toJson<int?>(overrideEndMin),
      'overrideLocation': serializer.toJson<String?>(overrideLocation),
      'done': serializer.toJson<bool?>(done),
      'completedAt': serializer.toJson<int?>(completedAt),
      'cancelled': serializer.toJson<bool>(cancelled),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  AgendaRecurrenceOverrideRow copyWith({
    String? entryId,
    String? instanceDateKey,
    Value<String?> overrideTitle = const Value.absent(),
    Value<int?> overrideStartMin = const Value.absent(),
    Value<int?> overrideEndMin = const Value.absent(),
    Value<String?> overrideLocation = const Value.absent(),
    Value<bool?> done = const Value.absent(),
    Value<int?> completedAt = const Value.absent(),
    bool? cancelled,
    int? updatedAt,
  }) => AgendaRecurrenceOverrideRow(
    entryId: entryId ?? this.entryId,
    instanceDateKey: instanceDateKey ?? this.instanceDateKey,
    overrideTitle: overrideTitle.present
        ? overrideTitle.value
        : this.overrideTitle,
    overrideStartMin: overrideStartMin.present
        ? overrideStartMin.value
        : this.overrideStartMin,
    overrideEndMin: overrideEndMin.present
        ? overrideEndMin.value
        : this.overrideEndMin,
    overrideLocation: overrideLocation.present
        ? overrideLocation.value
        : this.overrideLocation,
    done: done.present ? done.value : this.done,
    completedAt: completedAt.present ? completedAt.value : this.completedAt,
    cancelled: cancelled ?? this.cancelled,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AgendaRecurrenceOverrideRow copyWithCompanion(
    AgendaRecurrenceOverridesCompanion data,
  ) {
    return AgendaRecurrenceOverrideRow(
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      instanceDateKey: data.instanceDateKey.present
          ? data.instanceDateKey.value
          : this.instanceDateKey,
      overrideTitle: data.overrideTitle.present
          ? data.overrideTitle.value
          : this.overrideTitle,
      overrideStartMin: data.overrideStartMin.present
          ? data.overrideStartMin.value
          : this.overrideStartMin,
      overrideEndMin: data.overrideEndMin.present
          ? data.overrideEndMin.value
          : this.overrideEndMin,
      overrideLocation: data.overrideLocation.present
          ? data.overrideLocation.value
          : this.overrideLocation,
      done: data.done.present ? data.done.value : this.done,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      cancelled: data.cancelled.present ? data.cancelled.value : this.cancelled,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgendaRecurrenceOverrideRow(')
          ..write('entryId: $entryId, ')
          ..write('instanceDateKey: $instanceDateKey, ')
          ..write('overrideTitle: $overrideTitle, ')
          ..write('overrideStartMin: $overrideStartMin, ')
          ..write('overrideEndMin: $overrideEndMin, ')
          ..write('overrideLocation: $overrideLocation, ')
          ..write('done: $done, ')
          ..write('completedAt: $completedAt, ')
          ..write('cancelled: $cancelled, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    entryId,
    instanceDateKey,
    overrideTitle,
    overrideStartMin,
    overrideEndMin,
    overrideLocation,
    done,
    completedAt,
    cancelled,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgendaRecurrenceOverrideRow &&
          other.entryId == this.entryId &&
          other.instanceDateKey == this.instanceDateKey &&
          other.overrideTitle == this.overrideTitle &&
          other.overrideStartMin == this.overrideStartMin &&
          other.overrideEndMin == this.overrideEndMin &&
          other.overrideLocation == this.overrideLocation &&
          other.done == this.done &&
          other.completedAt == this.completedAt &&
          other.cancelled == this.cancelled &&
          other.updatedAt == this.updatedAt);
}

class AgendaRecurrenceOverridesCompanion
    extends UpdateCompanion<AgendaRecurrenceOverrideRow> {
  final Value<String> entryId;
  final Value<String> instanceDateKey;
  final Value<String?> overrideTitle;
  final Value<int?> overrideStartMin;
  final Value<int?> overrideEndMin;
  final Value<String?> overrideLocation;
  final Value<bool?> done;
  final Value<int?> completedAt;
  final Value<bool> cancelled;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const AgendaRecurrenceOverridesCompanion({
    this.entryId = const Value.absent(),
    this.instanceDateKey = const Value.absent(),
    this.overrideTitle = const Value.absent(),
    this.overrideStartMin = const Value.absent(),
    this.overrideEndMin = const Value.absent(),
    this.overrideLocation = const Value.absent(),
    this.done = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.cancelled = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgendaRecurrenceOverridesCompanion.insert({
    required String entryId,
    required String instanceDateKey,
    this.overrideTitle = const Value.absent(),
    this.overrideStartMin = const Value.absent(),
    this.overrideEndMin = const Value.absent(),
    this.overrideLocation = const Value.absent(),
    this.done = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.cancelled = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : entryId = Value(entryId),
       instanceDateKey = Value(instanceDateKey),
       updatedAt = Value(updatedAt);
  static Insertable<AgendaRecurrenceOverrideRow> custom({
    Expression<String>? entryId,
    Expression<String>? instanceDateKey,
    Expression<String>? overrideTitle,
    Expression<int>? overrideStartMin,
    Expression<int>? overrideEndMin,
    Expression<String>? overrideLocation,
    Expression<bool>? done,
    Expression<int>? completedAt,
    Expression<bool>? cancelled,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entryId != null) 'entry_id': entryId,
      if (instanceDateKey != null) 'instance_date_key': instanceDateKey,
      if (overrideTitle != null) 'override_title': overrideTitle,
      if (overrideStartMin != null) 'override_start_min': overrideStartMin,
      if (overrideEndMin != null) 'override_end_min': overrideEndMin,
      if (overrideLocation != null) 'override_location': overrideLocation,
      if (done != null) 'done': done,
      if (completedAt != null) 'completed_at': completedAt,
      if (cancelled != null) 'cancelled': cancelled,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgendaRecurrenceOverridesCompanion copyWith({
    Value<String>? entryId,
    Value<String>? instanceDateKey,
    Value<String?>? overrideTitle,
    Value<int?>? overrideStartMin,
    Value<int?>? overrideEndMin,
    Value<String?>? overrideLocation,
    Value<bool?>? done,
    Value<int?>? completedAt,
    Value<bool>? cancelled,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return AgendaRecurrenceOverridesCompanion(
      entryId: entryId ?? this.entryId,
      instanceDateKey: instanceDateKey ?? this.instanceDateKey,
      overrideTitle: overrideTitle ?? this.overrideTitle,
      overrideStartMin: overrideStartMin ?? this.overrideStartMin,
      overrideEndMin: overrideEndMin ?? this.overrideEndMin,
      overrideLocation: overrideLocation ?? this.overrideLocation,
      done: done ?? this.done,
      completedAt: completedAt ?? this.completedAt,
      cancelled: cancelled ?? this.cancelled,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (instanceDateKey.present) {
      map['instance_date_key'] = Variable<String>(instanceDateKey.value);
    }
    if (overrideTitle.present) {
      map['override_title'] = Variable<String>(overrideTitle.value);
    }
    if (overrideStartMin.present) {
      map['override_start_min'] = Variable<int>(overrideStartMin.value);
    }
    if (overrideEndMin.present) {
      map['override_end_min'] = Variable<int>(overrideEndMin.value);
    }
    if (overrideLocation.present) {
      map['override_location'] = Variable<String>(overrideLocation.value);
    }
    if (done.present) {
      map['done'] = Variable<bool>(done.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<int>(completedAt.value);
    }
    if (cancelled.present) {
      map['cancelled'] = Variable<bool>(cancelled.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgendaRecurrenceOverridesCompanion(')
          ..write('entryId: $entryId, ')
          ..write('instanceDateKey: $instanceDateKey, ')
          ..write('overrideTitle: $overrideTitle, ')
          ..write('overrideStartMin: $overrideStartMin, ')
          ..write('overrideEndMin: $overrideEndMin, ')
          ..write('overrideLocation: $overrideLocation, ')
          ..write('done: $done, ')
          ..write('completedAt: $completedAt, ')
          ..write('cancelled: $cancelled, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AgendaDatabase extends GeneratedDatabase {
  _$AgendaDatabase(QueryExecutor e) : super(e);
  $AgendaDatabaseManager get managers => $AgendaDatabaseManager(this);
  late final $AgendaEntriesTable agendaEntries = $AgendaEntriesTable(this);
  late final $AgendaRemindersTable agendaReminders = $AgendaRemindersTable(
    this,
  );
  late final $AgendaSubtasksTable agendaSubtasks = $AgendaSubtasksTable(this);
  late final $AgendaRecurrenceOverridesTable agendaRecurrenceOverrides =
      $AgendaRecurrenceOverridesTable(this);
  late final Index idxAgendaEntriesAccountDate = Index(
    'idx_agenda_entries_account_date',
    'CREATE INDEX idx_agenda_entries_account_date ON agenda_entries (account_id, date_key, deleted_at)',
  );
  late final Index idxAgendaEntriesAccountCourse = Index(
    'idx_agenda_entries_account_course',
    'CREATE INDEX idx_agenda_entries_account_course ON agenda_entries (account_id, course_key, done)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    agendaEntries,
    agendaReminders,
    agendaSubtasks,
    agendaRecurrenceOverrides,
    idxAgendaEntriesAccountDate,
    idxAgendaEntriesAccountCourse,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'agenda_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('agenda_reminders', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'agenda_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('agenda_subtasks', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'agenda_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [
        TableUpdate('agenda_recurrence_overrides', kind: UpdateKind.delete),
      ],
    ),
  ]);
}

typedef $$AgendaEntriesTableCreateCompanionBuilder =
    AgendaEntriesCompanion Function({
      required String id,
      required String accountId,
      required String kind,
      required String title,
      Value<String> note,
      Value<String> location,
      Value<String?> dateKey,
      Value<String?> deadlineKey,
      Value<int?> startMin,
      Value<int?> endMin,
      Value<bool> allDay,
      Value<int> priority,
      Value<bool> done,
      Value<String> courseKey,
      Value<String> courseTitle,
      Value<String?> rrule,
      Value<String> exdatesJson,
      required int createdAt,
      required int updatedAt,
      Value<int?> completedAt,
      Value<int?> deletedAt,
      Value<int> version,
      Value<int> rowid,
    });
typedef $$AgendaEntriesTableUpdateCompanionBuilder =
    AgendaEntriesCompanion Function({
      Value<String> id,
      Value<String> accountId,
      Value<String> kind,
      Value<String> title,
      Value<String> note,
      Value<String> location,
      Value<String?> dateKey,
      Value<String?> deadlineKey,
      Value<int?> startMin,
      Value<int?> endMin,
      Value<bool> allDay,
      Value<int> priority,
      Value<bool> done,
      Value<String> courseKey,
      Value<String> courseTitle,
      Value<String?> rrule,
      Value<String> exdatesJson,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int?> completedAt,
      Value<int?> deletedAt,
      Value<int> version,
      Value<int> rowid,
    });

final class $$AgendaEntriesTableReferences
    extends
        BaseReferences<_$AgendaDatabase, $AgendaEntriesTable, AgendaEntryRow> {
  $$AgendaEntriesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static MultiTypedResultKey<$AgendaRemindersTable, List<AgendaReminderRow>>
  _agendaRemindersRefsTable(_$AgendaDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.agendaReminders,
        aliasName: 'agenda_entries__id__agenda_reminders__entry_id',
      );

  $$AgendaRemindersTableProcessedTableManager get agendaRemindersRefs {
    final manager = $$AgendaRemindersTableTableManager(
      $_db,
      $_db.agendaReminders,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _agendaRemindersRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$AgendaSubtasksTable, List<AgendaSubtaskRow>>
  _agendaSubtasksRefsTable(_$AgendaDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.agendaSubtasks,
        aliasName: 'agenda_entries__id__agenda_subtasks__entry_id',
      );

  $$AgendaSubtasksTableProcessedTableManager get agendaSubtasksRefs {
    final manager = $$AgendaSubtasksTableTableManager(
      $_db,
      $_db.agendaSubtasks,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_agendaSubtasksRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $AgendaRecurrenceOverridesTable,
    List<AgendaRecurrenceOverrideRow>
  >
  _agendaRecurrenceOverridesRefsTable(_$AgendaDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.agendaRecurrenceOverrides,
        aliasName: 'agenda_entries__id__agenda_recurrence_overrides__entry_id',
      );

  $$AgendaRecurrenceOverridesTableProcessedTableManager
  get agendaRecurrenceOverridesRefs {
    final manager = $$AgendaRecurrenceOverridesTableTableManager(
      $_db,
      $_db.agendaRecurrenceOverrides,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _agendaRecurrenceOverridesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$AgendaEntriesTableFilterComposer
    extends Composer<_$AgendaDatabase, $AgendaEntriesTable> {
  $$AgendaEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get location => $composableBuilder(
    column: $table.location,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deadlineKey => $composableBuilder(
    column: $table.deadlineKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMin => $composableBuilder(
    column: $table.startMin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMin => $composableBuilder(
    column: $table.endMin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get allDay => $composableBuilder(
    column: $table.allDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get courseKey => $composableBuilder(
    column: $table.courseKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get courseTitle => $composableBuilder(
    column: $table.courseTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rrule => $composableBuilder(
    column: $table.rrule,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exdatesJson => $composableBuilder(
    column: $table.exdatesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> agendaRemindersRefs(
    Expression<bool> Function($$AgendaRemindersTableFilterComposer f) f,
  ) {
    final $$AgendaRemindersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.agendaReminders,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaRemindersTableFilterComposer(
            $db: $db,
            $table: $db.agendaReminders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> agendaSubtasksRefs(
    Expression<bool> Function($$AgendaSubtasksTableFilterComposer f) f,
  ) {
    final $$AgendaSubtasksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.agendaSubtasks,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaSubtasksTableFilterComposer(
            $db: $db,
            $table: $db.agendaSubtasks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> agendaRecurrenceOverridesRefs(
    Expression<bool> Function($$AgendaRecurrenceOverridesTableFilterComposer f)
    f,
  ) {
    final $$AgendaRecurrenceOverridesTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.agendaRecurrenceOverrides,
          getReferencedColumn: (t) => t.entryId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$AgendaRecurrenceOverridesTableFilterComposer(
                $db: $db,
                $table: $db.agendaRecurrenceOverrides,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$AgendaEntriesTableOrderingComposer
    extends Composer<_$AgendaDatabase, $AgendaEntriesTable> {
  $$AgendaEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get location => $composableBuilder(
    column: $table.location,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deadlineKey => $composableBuilder(
    column: $table.deadlineKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMin => $composableBuilder(
    column: $table.startMin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMin => $composableBuilder(
    column: $table.endMin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get allDay => $composableBuilder(
    column: $table.allDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get courseKey => $composableBuilder(
    column: $table.courseKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get courseTitle => $composableBuilder(
    column: $table.courseTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rrule => $composableBuilder(
    column: $table.rrule,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exdatesJson => $composableBuilder(
    column: $table.exdatesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AgendaEntriesTableAnnotationComposer
    extends Composer<_$AgendaDatabase, $AgendaEntriesTable> {
  $$AgendaEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get location =>
      $composableBuilder(column: $table.location, builder: (column) => column);

  GeneratedColumn<String> get dateKey =>
      $composableBuilder(column: $table.dateKey, builder: (column) => column);

  GeneratedColumn<String> get deadlineKey => $composableBuilder(
    column: $table.deadlineKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get startMin =>
      $composableBuilder(column: $table.startMin, builder: (column) => column);

  GeneratedColumn<int> get endMin =>
      $composableBuilder(column: $table.endMin, builder: (column) => column);

  GeneratedColumn<bool> get allDay =>
      $composableBuilder(column: $table.allDay, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<bool> get done =>
      $composableBuilder(column: $table.done, builder: (column) => column);

  GeneratedColumn<String> get courseKey =>
      $composableBuilder(column: $table.courseKey, builder: (column) => column);

  GeneratedColumn<String> get courseTitle => $composableBuilder(
    column: $table.courseTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rrule =>
      $composableBuilder(column: $table.rrule, builder: (column) => column);

  GeneratedColumn<String> get exdatesJson => $composableBuilder(
    column: $table.exdatesJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  Expression<T> agendaRemindersRefs<T extends Object>(
    Expression<T> Function($$AgendaRemindersTableAnnotationComposer a) f,
  ) {
    final $$AgendaRemindersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.agendaReminders,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaRemindersTableAnnotationComposer(
            $db: $db,
            $table: $db.agendaReminders,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> agendaSubtasksRefs<T extends Object>(
    Expression<T> Function($$AgendaSubtasksTableAnnotationComposer a) f,
  ) {
    final $$AgendaSubtasksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.agendaSubtasks,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaSubtasksTableAnnotationComposer(
            $db: $db,
            $table: $db.agendaSubtasks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> agendaRecurrenceOverridesRefs<T extends Object>(
    Expression<T> Function($$AgendaRecurrenceOverridesTableAnnotationComposer a)
    f,
  ) {
    final $$AgendaRecurrenceOverridesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.agendaRecurrenceOverrides,
          getReferencedColumn: (t) => t.entryId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$AgendaRecurrenceOverridesTableAnnotationComposer(
                $db: $db,
                $table: $db.agendaRecurrenceOverrides,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$AgendaEntriesTableTableManager
    extends
        RootTableManager<
          _$AgendaDatabase,
          $AgendaEntriesTable,
          AgendaEntryRow,
          $$AgendaEntriesTableFilterComposer,
          $$AgendaEntriesTableOrderingComposer,
          $$AgendaEntriesTableAnnotationComposer,
          $$AgendaEntriesTableCreateCompanionBuilder,
          $$AgendaEntriesTableUpdateCompanionBuilder,
          (AgendaEntryRow, $$AgendaEntriesTableReferences),
          AgendaEntryRow,
          PrefetchHooks Function({
            bool agendaRemindersRefs,
            bool agendaSubtasksRefs,
            bool agendaRecurrenceOverridesRefs,
          })
        > {
  $$AgendaEntriesTableTableManager(
    _$AgendaDatabase db,
    $AgendaEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgendaEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgendaEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AgendaEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<String> location = const Value.absent(),
                Value<String?> dateKey = const Value.absent(),
                Value<String?> deadlineKey = const Value.absent(),
                Value<int?> startMin = const Value.absent(),
                Value<int?> endMin = const Value.absent(),
                Value<bool> allDay = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<bool> done = const Value.absent(),
                Value<String> courseKey = const Value.absent(),
                Value<String> courseTitle = const Value.absent(),
                Value<String?> rrule = const Value.absent(),
                Value<String> exdatesJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> completedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaEntriesCompanion(
                id: id,
                accountId: accountId,
                kind: kind,
                title: title,
                note: note,
                location: location,
                dateKey: dateKey,
                deadlineKey: deadlineKey,
                startMin: startMin,
                endMin: endMin,
                allDay: allDay,
                priority: priority,
                done: done,
                courseKey: courseKey,
                courseTitle: courseTitle,
                rrule: rrule,
                exdatesJson: exdatesJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                completedAt: completedAt,
                deletedAt: deletedAt,
                version: version,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String accountId,
                required String kind,
                required String title,
                Value<String> note = const Value.absent(),
                Value<String> location = const Value.absent(),
                Value<String?> dateKey = const Value.absent(),
                Value<String?> deadlineKey = const Value.absent(),
                Value<int?> startMin = const Value.absent(),
                Value<int?> endMin = const Value.absent(),
                Value<bool> allDay = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<bool> done = const Value.absent(),
                Value<String> courseKey = const Value.absent(),
                Value<String> courseTitle = const Value.absent(),
                Value<String?> rrule = const Value.absent(),
                Value<String> exdatesJson = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int?> completedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaEntriesCompanion.insert(
                id: id,
                accountId: accountId,
                kind: kind,
                title: title,
                note: note,
                location: location,
                dateKey: dateKey,
                deadlineKey: deadlineKey,
                startMin: startMin,
                endMin: endMin,
                allDay: allDay,
                priority: priority,
                done: done,
                courseKey: courseKey,
                courseTitle: courseTitle,
                rrule: rrule,
                exdatesJson: exdatesJson,
                createdAt: createdAt,
                updatedAt: updatedAt,
                completedAt: completedAt,
                deletedAt: deletedAt,
                version: version,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AgendaEntriesTable, AgendaEntryRow>(table),
                  $$AgendaEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                agendaRemindersRefs = false,
                agendaSubtasksRefs = false,
                agendaRecurrenceOverridesRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (agendaRemindersRefs) db.agendaReminders,
                    if (agendaSubtasksRefs) db.agendaSubtasks,
                    if (agendaRecurrenceOverridesRefs)
                      db.agendaRecurrenceOverrides,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (agendaRemindersRefs)
                        await $_getPrefetchedDataByColumns<
                          AgendaEntryRow,
                          $AgendaEntriesTable,
                          AgendaReminderRow,
                          $AgendaRemindersTable
                        >(
                          currentTable: table,
                          referencedTable: $$AgendaEntriesTableReferences
                              ._agendaRemindersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$AgendaEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).agendaRemindersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                      if (agendaSubtasksRefs)
                        await $_getPrefetchedDataByColumns<
                          AgendaEntryRow,
                          $AgendaEntriesTable,
                          AgendaSubtaskRow,
                          $AgendaSubtasksTable
                        >(
                          currentTable: table,
                          referencedTable: $$AgendaEntriesTableReferences
                              ._agendaSubtasksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$AgendaEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).agendaSubtasksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                      if (agendaRecurrenceOverridesRefs)
                        await $_getPrefetchedDataByColumns<
                          AgendaEntryRow,
                          $AgendaEntriesTable,
                          AgendaRecurrenceOverrideRow,
                          $AgendaRecurrenceOverridesTable
                        >(
                          currentTable: table,
                          referencedTable: $$AgendaEntriesTableReferences
                              ._agendaRecurrenceOverridesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$AgendaEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).agendaRecurrenceOverridesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$AgendaEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AgendaDatabase,
      $AgendaEntriesTable,
      AgendaEntryRow,
      $$AgendaEntriesTableFilterComposer,
      $$AgendaEntriesTableOrderingComposer,
      $$AgendaEntriesTableAnnotationComposer,
      $$AgendaEntriesTableCreateCompanionBuilder,
      $$AgendaEntriesTableUpdateCompanionBuilder,
      (AgendaEntryRow, $$AgendaEntriesTableReferences),
      AgendaEntryRow,
      PrefetchHooks Function({
        bool agendaRemindersRefs,
        bool agendaSubtasksRefs,
        bool agendaRecurrenceOverridesRefs,
      })
    >;
typedef $$AgendaRemindersTableCreateCompanionBuilder =
    AgendaRemindersCompanion Function({
      required String id,
      required String entryId,
      Value<int?> offsetMinutes,
      Value<int?> absoluteAt,
      required int osNotificationId,
      Value<bool> fired,
      Value<int> rowid,
    });
typedef $$AgendaRemindersTableUpdateCompanionBuilder =
    AgendaRemindersCompanion Function({
      Value<String> id,
      Value<String> entryId,
      Value<int?> offsetMinutes,
      Value<int?> absoluteAt,
      Value<int> osNotificationId,
      Value<bool> fired,
      Value<int> rowid,
    });

final class $$AgendaRemindersTableReferences
    extends
        BaseReferences<
          _$AgendaDatabase,
          $AgendaRemindersTable,
          AgendaReminderRow
        > {
  $$AgendaRemindersTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $AgendaEntriesTable _entryIdTable(_$AgendaDatabase db) => db
      .agendaEntries
      .createAlias('agenda_reminders__entry_id__agenda_entries__id');

  $$AgendaEntriesTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<String>('entry_id')!;

    final manager = $$AgendaEntriesTableTableManager(
      $_db,
      $_db.agendaEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AgendaRemindersTableFilterComposer
    extends Composer<_$AgendaDatabase, $AgendaRemindersTable> {
  $$AgendaRemindersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get offsetMinutes => $composableBuilder(
    column: $table.offsetMinutes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get absoluteAt => $composableBuilder(
    column: $table.absoluteAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get osNotificationId => $composableBuilder(
    column: $table.osNotificationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get fired => $composableBuilder(
    column: $table.fired,
    builder: (column) => ColumnFilters(column),
  );

  $$AgendaEntriesTableFilterComposer get entryId {
    final $$AgendaEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableFilterComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRemindersTableOrderingComposer
    extends Composer<_$AgendaDatabase, $AgendaRemindersTable> {
  $$AgendaRemindersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get offsetMinutes => $composableBuilder(
    column: $table.offsetMinutes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get absoluteAt => $composableBuilder(
    column: $table.absoluteAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get osNotificationId => $composableBuilder(
    column: $table.osNotificationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get fired => $composableBuilder(
    column: $table.fired,
    builder: (column) => ColumnOrderings(column),
  );

  $$AgendaEntriesTableOrderingComposer get entryId {
    final $$AgendaEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRemindersTableAnnotationComposer
    extends Composer<_$AgendaDatabase, $AgendaRemindersTable> {
  $$AgendaRemindersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get offsetMinutes => $composableBuilder(
    column: $table.offsetMinutes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get absoluteAt => $composableBuilder(
    column: $table.absoluteAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get osNotificationId => $composableBuilder(
    column: $table.osNotificationId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get fired =>
      $composableBuilder(column: $table.fired, builder: (column) => column);

  $$AgendaEntriesTableAnnotationComposer get entryId {
    final $$AgendaEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRemindersTableTableManager
    extends
        RootTableManager<
          _$AgendaDatabase,
          $AgendaRemindersTable,
          AgendaReminderRow,
          $$AgendaRemindersTableFilterComposer,
          $$AgendaRemindersTableOrderingComposer,
          $$AgendaRemindersTableAnnotationComposer,
          $$AgendaRemindersTableCreateCompanionBuilder,
          $$AgendaRemindersTableUpdateCompanionBuilder,
          (AgendaReminderRow, $$AgendaRemindersTableReferences),
          AgendaReminderRow,
          PrefetchHooks Function({bool entryId})
        > {
  $$AgendaRemindersTableTableManager(
    _$AgendaDatabase db,
    $AgendaRemindersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgendaRemindersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgendaRemindersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AgendaRemindersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> entryId = const Value.absent(),
                Value<int?> offsetMinutes = const Value.absent(),
                Value<int?> absoluteAt = const Value.absent(),
                Value<int> osNotificationId = const Value.absent(),
                Value<bool> fired = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaRemindersCompanion(
                id: id,
                entryId: entryId,
                offsetMinutes: offsetMinutes,
                absoluteAt: absoluteAt,
                osNotificationId: osNotificationId,
                fired: fired,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String entryId,
                Value<int?> offsetMinutes = const Value.absent(),
                Value<int?> absoluteAt = const Value.absent(),
                required int osNotificationId,
                Value<bool> fired = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaRemindersCompanion.insert(
                id: id,
                entryId: entryId,
                offsetMinutes: offsetMinutes,
                absoluteAt: absoluteAt,
                osNotificationId: osNotificationId,
                fired: fired,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AgendaRemindersTable, AgendaReminderRow>(table),
                  $$AgendaRemindersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({entryId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (entryId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.entryId,
                                referencedTable:
                                    $$AgendaRemindersTableReferences
                                        ._entryIdTable(db),
                                referencedColumn:
                                    $$AgendaRemindersTableReferences
                                        ._entryIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AgendaRemindersTableProcessedTableManager =
    ProcessedTableManager<
      _$AgendaDatabase,
      $AgendaRemindersTable,
      AgendaReminderRow,
      $$AgendaRemindersTableFilterComposer,
      $$AgendaRemindersTableOrderingComposer,
      $$AgendaRemindersTableAnnotationComposer,
      $$AgendaRemindersTableCreateCompanionBuilder,
      $$AgendaRemindersTableUpdateCompanionBuilder,
      (AgendaReminderRow, $$AgendaRemindersTableReferences),
      AgendaReminderRow,
      PrefetchHooks Function({bool entryId})
    >;
typedef $$AgendaSubtasksTableCreateCompanionBuilder =
    AgendaSubtasksCompanion Function({
      required String id,
      required String entryId,
      required String title,
      Value<bool> done,
      Value<int> sortOrder,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$AgendaSubtasksTableUpdateCompanionBuilder =
    AgendaSubtasksCompanion Function({
      Value<String> id,
      Value<String> entryId,
      Value<String> title,
      Value<bool> done,
      Value<int> sortOrder,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$AgendaSubtasksTableReferences
    extends
        BaseReferences<
          _$AgendaDatabase,
          $AgendaSubtasksTable,
          AgendaSubtaskRow
        > {
  $$AgendaSubtasksTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $AgendaEntriesTable _entryIdTable(_$AgendaDatabase db) => db
      .agendaEntries
      .createAlias('agenda_subtasks__entry_id__agenda_entries__id');

  $$AgendaEntriesTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<String>('entry_id')!;

    final manager = $$AgendaEntriesTableTableManager(
      $_db,
      $_db.agendaEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AgendaSubtasksTableFilterComposer
    extends Composer<_$AgendaDatabase, $AgendaSubtasksTable> {
  $$AgendaSubtasksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$AgendaEntriesTableFilterComposer get entryId {
    final $$AgendaEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableFilterComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaSubtasksTableOrderingComposer
    extends Composer<_$AgendaDatabase, $AgendaSubtasksTable> {
  $$AgendaSubtasksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$AgendaEntriesTableOrderingComposer get entryId {
    final $$AgendaEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaSubtasksTableAnnotationComposer
    extends Composer<_$AgendaDatabase, $AgendaSubtasksTable> {
  $$AgendaSubtasksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<bool> get done =>
      $composableBuilder(column: $table.done, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$AgendaEntriesTableAnnotationComposer get entryId {
    final $$AgendaEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaSubtasksTableTableManager
    extends
        RootTableManager<
          _$AgendaDatabase,
          $AgendaSubtasksTable,
          AgendaSubtaskRow,
          $$AgendaSubtasksTableFilterComposer,
          $$AgendaSubtasksTableOrderingComposer,
          $$AgendaSubtasksTableAnnotationComposer,
          $$AgendaSubtasksTableCreateCompanionBuilder,
          $$AgendaSubtasksTableUpdateCompanionBuilder,
          (AgendaSubtaskRow, $$AgendaSubtasksTableReferences),
          AgendaSubtaskRow,
          PrefetchHooks Function({bool entryId})
        > {
  $$AgendaSubtasksTableTableManager(
    _$AgendaDatabase db,
    $AgendaSubtasksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgendaSubtasksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgendaSubtasksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AgendaSubtasksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> entryId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<bool> done = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaSubtasksCompanion(
                id: id,
                entryId: entryId,
                title: title,
                done: done,
                sortOrder: sortOrder,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String entryId,
                required String title,
                Value<bool> done = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => AgendaSubtasksCompanion.insert(
                id: id,
                entryId: entryId,
                title: title,
                done: done,
                sortOrder: sortOrder,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AgendaSubtasksTable, AgendaSubtaskRow>(table),
                  $$AgendaSubtasksTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({entryId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (entryId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.entryId,
                                referencedTable: $$AgendaSubtasksTableReferences
                                    ._entryIdTable(db),
                                referencedColumn:
                                    $$AgendaSubtasksTableReferences
                                        ._entryIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AgendaSubtasksTableProcessedTableManager =
    ProcessedTableManager<
      _$AgendaDatabase,
      $AgendaSubtasksTable,
      AgendaSubtaskRow,
      $$AgendaSubtasksTableFilterComposer,
      $$AgendaSubtasksTableOrderingComposer,
      $$AgendaSubtasksTableAnnotationComposer,
      $$AgendaSubtasksTableCreateCompanionBuilder,
      $$AgendaSubtasksTableUpdateCompanionBuilder,
      (AgendaSubtaskRow, $$AgendaSubtasksTableReferences),
      AgendaSubtaskRow,
      PrefetchHooks Function({bool entryId})
    >;
typedef $$AgendaRecurrenceOverridesTableCreateCompanionBuilder =
    AgendaRecurrenceOverridesCompanion Function({
      required String entryId,
      required String instanceDateKey,
      Value<String?> overrideTitle,
      Value<int?> overrideStartMin,
      Value<int?> overrideEndMin,
      Value<String?> overrideLocation,
      Value<bool?> done,
      Value<int?> completedAt,
      Value<bool> cancelled,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$AgendaRecurrenceOverridesTableUpdateCompanionBuilder =
    AgendaRecurrenceOverridesCompanion Function({
      Value<String> entryId,
      Value<String> instanceDateKey,
      Value<String?> overrideTitle,
      Value<int?> overrideStartMin,
      Value<int?> overrideEndMin,
      Value<String?> overrideLocation,
      Value<bool?> done,
      Value<int?> completedAt,
      Value<bool> cancelled,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$AgendaRecurrenceOverridesTableReferences
    extends
        BaseReferences<
          _$AgendaDatabase,
          $AgendaRecurrenceOverridesTable,
          AgendaRecurrenceOverrideRow
        > {
  $$AgendaRecurrenceOverridesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $AgendaEntriesTable _entryIdTable(_$AgendaDatabase db) => db
      .agendaEntries
      .createAlias('agenda_recurrence_overrides__entry_id__agenda_entries__id');

  $$AgendaEntriesTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<String>('entry_id')!;

    final manager = $$AgendaEntriesTableTableManager(
      $_db,
      $_db.agendaEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AgendaRecurrenceOverridesTableFilterComposer
    extends Composer<_$AgendaDatabase, $AgendaRecurrenceOverridesTable> {
  $$AgendaRecurrenceOverridesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get instanceDateKey => $composableBuilder(
    column: $table.instanceDateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get overrideTitle => $composableBuilder(
    column: $table.overrideTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get overrideStartMin => $composableBuilder(
    column: $table.overrideStartMin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get overrideEndMin => $composableBuilder(
    column: $table.overrideEndMin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get overrideLocation => $composableBuilder(
    column: $table.overrideLocation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get cancelled => $composableBuilder(
    column: $table.cancelled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$AgendaEntriesTableFilterComposer get entryId {
    final $$AgendaEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableFilterComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRecurrenceOverridesTableOrderingComposer
    extends Composer<_$AgendaDatabase, $AgendaRecurrenceOverridesTable> {
  $$AgendaRecurrenceOverridesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get instanceDateKey => $composableBuilder(
    column: $table.instanceDateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get overrideTitle => $composableBuilder(
    column: $table.overrideTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get overrideStartMin => $composableBuilder(
    column: $table.overrideStartMin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get overrideEndMin => $composableBuilder(
    column: $table.overrideEndMin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get overrideLocation => $composableBuilder(
    column: $table.overrideLocation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get cancelled => $composableBuilder(
    column: $table.cancelled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$AgendaEntriesTableOrderingComposer get entryId {
    final $$AgendaEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRecurrenceOverridesTableAnnotationComposer
    extends Composer<_$AgendaDatabase, $AgendaRecurrenceOverridesTable> {
  $$AgendaRecurrenceOverridesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get instanceDateKey => $composableBuilder(
    column: $table.instanceDateKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get overrideTitle => $composableBuilder(
    column: $table.overrideTitle,
    builder: (column) => column,
  );

  GeneratedColumn<int> get overrideStartMin => $composableBuilder(
    column: $table.overrideStartMin,
    builder: (column) => column,
  );

  GeneratedColumn<int> get overrideEndMin => $composableBuilder(
    column: $table.overrideEndMin,
    builder: (column) => column,
  );

  GeneratedColumn<String> get overrideLocation => $composableBuilder(
    column: $table.overrideLocation,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get done =>
      $composableBuilder(column: $table.done, builder: (column) => column);

  GeneratedColumn<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get cancelled =>
      $composableBuilder(column: $table.cancelled, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$AgendaEntriesTableAnnotationComposer get entryId {
    final $$AgendaEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.agendaEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AgendaEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.agendaEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AgendaRecurrenceOverridesTableTableManager
    extends
        RootTableManager<
          _$AgendaDatabase,
          $AgendaRecurrenceOverridesTable,
          AgendaRecurrenceOverrideRow,
          $$AgendaRecurrenceOverridesTableFilterComposer,
          $$AgendaRecurrenceOverridesTableOrderingComposer,
          $$AgendaRecurrenceOverridesTableAnnotationComposer,
          $$AgendaRecurrenceOverridesTableCreateCompanionBuilder,
          $$AgendaRecurrenceOverridesTableUpdateCompanionBuilder,
          (
            AgendaRecurrenceOverrideRow,
            $$AgendaRecurrenceOverridesTableReferences,
          ),
          AgendaRecurrenceOverrideRow,
          PrefetchHooks Function({bool entryId})
        > {
  $$AgendaRecurrenceOverridesTableTableManager(
    _$AgendaDatabase db,
    $AgendaRecurrenceOverridesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgendaRecurrenceOverridesTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AgendaRecurrenceOverridesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AgendaRecurrenceOverridesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> entryId = const Value.absent(),
                Value<String> instanceDateKey = const Value.absent(),
                Value<String?> overrideTitle = const Value.absent(),
                Value<int?> overrideStartMin = const Value.absent(),
                Value<int?> overrideEndMin = const Value.absent(),
                Value<String?> overrideLocation = const Value.absent(),
                Value<bool?> done = const Value.absent(),
                Value<int?> completedAt = const Value.absent(),
                Value<bool> cancelled = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgendaRecurrenceOverridesCompanion(
                entryId: entryId,
                instanceDateKey: instanceDateKey,
                overrideTitle: overrideTitle,
                overrideStartMin: overrideStartMin,
                overrideEndMin: overrideEndMin,
                overrideLocation: overrideLocation,
                done: done,
                completedAt: completedAt,
                cancelled: cancelled,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entryId,
                required String instanceDateKey,
                Value<String?> overrideTitle = const Value.absent(),
                Value<int?> overrideStartMin = const Value.absent(),
                Value<int?> overrideEndMin = const Value.absent(),
                Value<String?> overrideLocation = const Value.absent(),
                Value<bool?> done = const Value.absent(),
                Value<int?> completedAt = const Value.absent(),
                Value<bool> cancelled = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => AgendaRecurrenceOverridesCompanion.insert(
                entryId: entryId,
                instanceDateKey: instanceDateKey,
                overrideTitle: overrideTitle,
                overrideStartMin: overrideStartMin,
                overrideEndMin: overrideEndMin,
                overrideLocation: overrideLocation,
                done: done,
                completedAt: completedAt,
                cancelled: cancelled,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AgendaRecurrenceOverridesTable,
                    AgendaRecurrenceOverrideRow
                  >(table),
                  $$AgendaRecurrenceOverridesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({entryId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (entryId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.entryId,
                                referencedTable:
                                    $$AgendaRecurrenceOverridesTableReferences
                                        ._entryIdTable(db),
                                referencedColumn:
                                    $$AgendaRecurrenceOverridesTableReferences
                                        ._entryIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AgendaRecurrenceOverridesTableProcessedTableManager =
    ProcessedTableManager<
      _$AgendaDatabase,
      $AgendaRecurrenceOverridesTable,
      AgendaRecurrenceOverrideRow,
      $$AgendaRecurrenceOverridesTableFilterComposer,
      $$AgendaRecurrenceOverridesTableOrderingComposer,
      $$AgendaRecurrenceOverridesTableAnnotationComposer,
      $$AgendaRecurrenceOverridesTableCreateCompanionBuilder,
      $$AgendaRecurrenceOverridesTableUpdateCompanionBuilder,
      (AgendaRecurrenceOverrideRow, $$AgendaRecurrenceOverridesTableReferences),
      AgendaRecurrenceOverrideRow,
      PrefetchHooks Function({bool entryId})
    >;

class $AgendaDatabaseManager {
  final _$AgendaDatabase _db;
  $AgendaDatabaseManager(this._db);
  $$AgendaEntriesTableTableManager get agendaEntries =>
      $$AgendaEntriesTableTableManager(_db, _db.agendaEntries);
  $$AgendaRemindersTableTableManager get agendaReminders =>
      $$AgendaRemindersTableTableManager(_db, _db.agendaReminders);
  $$AgendaSubtasksTableTableManager get agendaSubtasks =>
      $$AgendaSubtasksTableTableManager(_db, _db.agendaSubtasks);
  $$AgendaRecurrenceOverridesTableTableManager get agendaRecurrenceOverrides =>
      $$AgendaRecurrenceOverridesTableTableManager(
        _db,
        _db.agendaRecurrenceOverrides,
      );
}
