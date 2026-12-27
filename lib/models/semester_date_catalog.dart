/// 云端校历：一个 JSON 文件里包含全部学期的开学日期。
///
/// 解析思路与公告一致——远端文件的格式不由本应用控制：字段改名、日期写成
/// `2026/8/24`、某个学期忘了填、混入半截内容……都算常态。
///
/// 因此**任何异常都退化成"没有这条数据"**：只跳过出错的条目，不抛异常。
/// 上层拿到什么就用什么，拿不到就当作"云端暂时没有这个学期"。
class SemesterDateEntry {
  const SemesterDateEntry({
    required this.term,
    required this.startDate,
    this.name,
    this.fromAcademicAffairs = false,
  });

  /// 学期标识，与教务系统下拉框的取值一致，例如 `2026-2027-1`。
  final String term;

  /// 开学日期（第 1 周周一），只保留年月日。
  final DateTime startDate;

  /// 可读名称，例如 `2026-2027学年第1学期`。
  ///
  /// 研究生等场景下教务返回的是可读文本而不是 `xnxq01id`，留一份用于兜底匹配。
  final String? name;

  /// 是否来自教务处教学周历（而非云端校历 JSON）。
  ///
  /// 两个来源的数据格式与可靠性不同，界面文案需要区分
  /// （「从云端获取到」/「从教务处获取到」），故记录来源。
  final bool fromAcademicAffairs;
}

/// 全部学期的开学日期。
///
/// key 支持原文（`2026-2027-1`）、归一化结果，以及可读名称
/// （`2026-2027学年第1学期`），因此教务给哪种写法都能命中。
class SemesterDateCatalog {
  const SemesterDateCatalog._(this._items, this._entries);

  /// 没有任何可用学期的空校历（文件读到了，但里面没有能用的条目）。
  static const SemesterDateCatalog empty = SemesterDateCatalog._(
    <SemesterDateEntry>[],
    <String, SemesterDateEntry>{},
  );

  final List<SemesterDateEntry> _items;
  final Map<String, SemesterDateEntry> _entries;

  bool get isEmpty => _items.isEmpty;
  List<SemesterDateEntry> get items => List.unmodifiable(_items);

  /// 某个学期的开学日期；云端没有这个学期时返回 null。
  DateTime? dateOf(String semester) => entryOf(semester)?.startDate;

  /// 某个学期的条目；匹配时依次尝试原文、归一化结果、可读名称。
  SemesterDateEntry? entryOf(String semester) {
    return _entries[normalizeTermKey(semester)];
  }

  /// 由一组条目构建校历；索引规则与 [tryParse] 一致（先出现的条目优先）。
  ///
  /// 供「云端校历 + 教务处回退」合并使用：教务处只补云端缺失的学期，
  /// 追加进同一份校历后，上层查询（[entryOf]）不需要区分来源。
  factory SemesterDateCatalog.fromEntries(List<SemesterDateEntry> entries) {
    if (entries.isEmpty) return empty;
    final index = <String, SemesterDateEntry>{};
    for (final entry in entries) {
      final keys = <String?>[
        normalizeTermKey(entry.term),
        entry.term.trim().toLowerCase(),
        if (entry.name != null) normalizeTermKey(entry.name!),
      ];
      for (final key in keys) {
        if (key != null && key.isNotEmpty) index.putIfAbsent(key, () => entry);
      }
    }
    return SemesterDateCatalog._(
      List.unmodifiable(entries),
      Map.unmodifiable(index),
    );
  }

  /// 解析整个校历文件；顶层结构认不出来时返回 null。
  ///
  /// 接受以下形状（一个文件里包含全部学期）：
  /// - `{"semesters": [{"term": "...", "startDate": "..."}, ...]}`；
  /// - `{"2026-2027-1": "2026-08-24", ...}` 这种「学期 → 日期」的字典；
  /// - `{"2026-2027-1": {"startDate": "...", "name": "..."}, ...}`；
  /// - 裸数组 `[{...}, ...]`。
  ///
  /// 列表键名也做兼容：`semesters` / `terms` / `items` / `data`。
  static SemesterDateCatalog? tryParse(Object? raw) {
    if (raw is! Map && raw is! List) return null;
    final Object? source = raw is Map
        ? raw['semesters'] ?? raw['terms'] ?? raw['items'] ?? raw['data'] ?? raw
        : raw;

    final items = <SemesterDateEntry>[];

    void add(SemesterDateEntry? entry) {
      if (entry == null) return;
      items.add(entry);
    }

    if (source is List) {
      for (final item in source) {
        add(_parseEntry(item));
      }
    } else if (source is Map) {
      for (final pair in source.entries) {
        final term = _readText(pair.key);
        if (term == null || term.isEmpty) continue;
        final Map<Object?, Object?> fields = pair.value is Map
            ? Map<Object?, Object?>.of(pair.value as Map)
            : const {};
        final date = parseDate(
          pair.value is String
              ? pair.value
              : fields['startDate'] ?? fields['date'] ?? fields['start'],
        );
        if (date == null) continue;
        add(
          SemesterDateEntry(
            term: term,
            startDate: date,
            name: _readText(fields['name']) ?? _readText(fields['title']),
          ),
        );
      }
    } else {
      return null;
    }

    if (items.isEmpty) return empty;
    return SemesterDateCatalog.fromEntries(items);
  }

  static SemesterDateEntry? _parseEntry(Object? raw) {
    if (raw is! Map) return null;
    final term =
        _readText(raw['term']) ??
        _readText(raw['semester']) ??
        _readText(raw['xnxq01id']) ??
        _readText(raw['id']) ??
        _readText(raw['name']) ??
        _readText(raw['title']);
    if (term == null || term.isEmpty) return null;
    final date = parseDate(
      raw['startDate'] ??
          raw['start_date'] ??
          raw['date'] ??
          raw['start'] ??
          raw['startTime'],
    );
    if (date == null) return null;
    final name = _readText(raw['name']) ?? _readText(raw['title']);
    return SemesterDateEntry(
      term: term,
      startDate: date,
      name: name == term ? null : name,
    );
  }

  /// 日期解析：`2026-08-24` / `2026/8/24` / `20260824` 都认，
  /// 非法日期（`2026-02-31`）返回 null 而不是「悄悄进位」。
  ///
  /// 供云端校历与智慧理工教学周历等远端日期解析共用，避免各写一套口径。
  static DateTime? parseDate(Object? raw) {
    if (raw is DateTime) return raw;
    if (raw is num) return _build(raw.toString());
    if (raw is! String) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;
    if (RegExp(r'^\d{8}$').hasMatch(text)) return _build(text);
    final match = RegExp(
      r'(\d{4})\D{1,2}(\d{1,2})\D{1,2}(\d{1,2})',
    ).firstMatch(text);
    if (match == null) return null;
    return _build(
      '${match.group(1)}${match.group(2)!.padLeft(2, '0')}${match.group(3)!.padLeft(2, '0')}',
    );
  }

  /// 8 位数字（`20260824`）→ 日期。
  static DateTime? _build(String digits) {
    if (!RegExp(r'^\d{8}$').hasMatch(digits)) return null;
    final year = int.tryParse(digits.substring(0, 4));
    final month = int.tryParse(digits.substring(4, 6));
    final day = int.tryParse(digits.substring(6, 8));
    if (year == null || month == null || day == null) return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  static String? _readText(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (raw is num) return raw.toString();
    return null;
  }
}

/// 学期标识归一化：`2026-2027-1`、`2026/2027/1`、`2026-2027学年第1学期`
/// 都会归一到 `2026-2027-1`。
///
/// 教务系统本科返回的是 `xnxq01id` 的值，研究生返回的是可读文本，
/// 后台维护校历时写哪种都不影响匹配。研究生门户的 `2026-2027秋学期` /
/// `2026-2027春学期` 与本科的 `-1` / `-2` 是同一学期，这里一并归一。
String normalizeTermKey(String raw) {
  var text = raw.trim().toLowerCase();
  if (text.isEmpty) return '';
  text = text.replaceAll(RegExp(r'[—–－_/]'), '-');
  text = text.replaceAll(RegExp(r'\s+'), '');
  final standard = RegExp(r'^(\d{4})-(\d{4})-0?([1-4])$').firstMatch(text);
  if (standard != null) {
    return '${standard.group(1)}-${standard.group(2)}-${standard.group(3)}';
  }
  final seasonal = RegExp(
    r'^(\d{4})-?(\d{4})(?:学年)?(秋|春)(?:季)?(?:学期)?$',
  ).firstMatch(text);
  if (seasonal != null) {
    final season = seasonal.group(3) == '秋' ? '1' : '2';
    return '${seasonal.group(1)}-${seasonal.group(2)}-$season';
  }
  final readable = RegExp(
    r'^(\d{4})-?(\d{4}).*?([1-4])(?:学期)?$',
  ).firstMatch(text);
  if (readable != null) {
    return '${readable.group(1)}-${readable.group(2)}-${readable.group(3)}';
  }
  return text;
}

/// 由学期标识推断开学日期所在的自然年。
///
/// 教学周历上往往只写「月-日」不写年份（甚至整份校历只有年月），
/// 这时必须靠学期标识把年份补全，否则会发生跨年歧义：
///
/// - `2026-2027-1` 是秋季学期，第 1 周落在学年的**第一年**（2026 年 8/9 月）；
/// - `2026-2027-2` 是春季学期，第 1 周落在学年的**第二年**（2027 年 2/3 月）。
///
/// 无法识别学期标识时返回 null，由调用方放弃年份推断。
int? inferAcademicYearForTerm(String term) {
  final normalized = normalizeTermKey(term);
  final match = RegExp(r'^(\d{4})-(\d{4})-([1-4])$').firstMatch(normalized);
  if (match == null) return null;
  final firstYear = int.tryParse(match.group(1)!);
  final secondYear = int.tryParse(match.group(2)!);
  final semesterIndex = int.tryParse(match.group(3)!);
  if (firstYear == null || secondYear == null || semesterIndex == null) {
    return null;
  }
  // 第 1 学期（秋季）在学年起始的那一年开学；第 2 学期及短学期都在次年。
  return semesterIndex == 1 ? firstYear : secondYear;
}

/// 学期序号：`2026-2027-1` → 1，`2026-2027-2` → 2；识别不出时返回 1。
///
/// 供教务处解析结果做月份合理性检查（秋季学期开学月份应在下半年，
/// 春季学期应在上半年），避免把周次、节次误认成日期。
int semesterIndexOf(String term) {
  final normalized = normalizeTermKey(term);
  final match = RegExp(r'-(\d)$').firstMatch(normalized);
  return int.tryParse(match?.group(1) ?? '') ?? 1;
}

/// 日期的统一写法：`2026-08-24`。提示语、弹窗、存档共用这一份，
/// 避免出现 `2026-8-24` 之类的歧义。
String formatSemesterDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
