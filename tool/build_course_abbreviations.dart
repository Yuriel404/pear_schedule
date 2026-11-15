import 'dart:convert';
import 'dart:io';

const _defaultSourceUrl = 'https://kcdg.njust.store/index.json';
const _defaultOverridesPath = 'tool/course_abbreviation_overrides.json';
const _defaultJsonOutputPath = 'tool/course_abbreviation_candidates.json';
const _defaultCsvOutputPath = 'tool/course_abbreviation_candidates.csv';
const _defaultMinLength = 5;

Future<void> main(List<String> arguments) async {
  if (arguments.contains('--help') || arguments.contains('-h')) {
    _printHelp();
    return;
  }

  final sourceUrl = _option(arguments, '--source') ?? _defaultSourceUrl;
  final overridesPath =
      _option(arguments, '--overrides') ?? _defaultOverridesPath;
  final jsonOutputPath =
      _option(arguments, '--output') ?? _defaultJsonOutputPath;
  final csvOutputPath = _option(arguments, '--csv') ?? _defaultCsvOutputPath;
  final minLength =
      int.tryParse(_option(arguments, '--min-length') ?? '') ??
      _defaultMinLength;
  final activeOnly = arguments.contains('--active-only');

  final overrides = await _loadOverrides(overridesPath);
  stdout.writeln('读取课程索引：$sourceUrl');
  final payload = await _downloadJson(sourceUrl);
  if (payload is! List) {
    stderr.writeln('课程索引格式错误：顶层必须是 JSON 数组。');
    exitCode = 2;
    return;
  }

  final aggregates = <String, _CourseAggregate>{};
  var sourceRecords = 0;
  for (final raw in payload) {
    if (raw is! Map) continue;
    sourceRecords++;
    final active = raw['active'] == true;
    if (activeOnly && !active) continue;

    final name = _text(raw['name']);
    if (name.runes.length <= minLength) continue;

    final aggregate = aggregates.putIfAbsent(
      name,
      () => _CourseAggregate(name),
    );
    aggregate.records++;
    if (active) aggregate.activeRecords++;
    final code = _text(raw['code']);
    if (code.isNotEmpty) aggregate.codes.add(code);
    final department = _text(raw['dept']);
    if (department.isNotEmpty) aggregate.departments.add(department);
  }

  final byAbbreviation = <String, List<String>>{};
  final rows = <_MappingRow>[];
  for (final aggregate in aggregates.values) {
    final manual = overrides[_normalize(aggregate.name)];
    final abbreviation = manual ?? _suggest(aggregate.name);
    final row = _MappingRow(
      name: aggregate.name,
      abbreviation: abbreviation,
      status: manual == null ? 'suggested' : 'manual',
      records: aggregate.records,
      activeRecords: aggregate.activeRecords,
      codes: aggregate.codes.toList()..sort(),
      departments: aggregate.departments.toList()..sort(),
    );
    rows.add(row);
    byAbbreviation
        .putIfAbsent(abbreviation, () => <String>[])
        .add(aggregate.name);
  }

  final conflicts = <String, List<String>>{
    for (final entry in byAbbreviation.entries)
      if (entry.value.length > 1) entry.key: entry.value.toList()..sort(),
  };
  for (final row in rows) {
    if (row.status != 'manual' && conflicts.containsKey(row.abbreviation)) {
      row.status = 'conflict';
    }
  }
  rows.sort((left, right) => left.name.compareTo(right.name));

  final generatedAt = DateTime.now().toUtc().toIso8601String();
  final output = <String, Object?>{
    'sourceUrl': sourceUrl,
    'generatedAt': generatedAt,
    'filter': {'nameLengthGreaterThan': minLength, 'activeOnly': activeOnly},
    'sourceRecords': sourceRecords,
    'matchedUniqueNames': rows.length,
    'manualMappings': rows.where((row) => row.status == 'manual').length,
    'suggestedMappings': rows.where((row) => row.status == 'suggested').length,
    'conflictingMappings': rows.where((row) => row.status == 'conflict').length,
    'conflictCount': conflicts.length,
    'conflicts': conflicts,
    'mappings': [for (final row in rows) row.toJson()],
  };

  final jsonFile = File(jsonOutputPath);
  final csvFile = File(csvOutputPath);
  await jsonFile.parent.create(recursive: true);
  await csvFile.parent.create(recursive: true);
  await jsonFile.writeAsString(
    const JsonEncoder.withIndent('  ').convert(output),
  );
  await csvFile.writeAsString(_toCsv(rows), encoding: utf8);

  stdout
    ..writeln('源课程记录：$sourceRecords')
    ..writeln('超过 $minLength 字的课程名：${rows.length}')
    ..writeln('人工映射：${output['manualMappings']}')
    ..writeln('自动候选：${output['suggestedMappings']}')
    ..writeln('候选冲突：${output['conflictingMappings']}')
    ..writeln('JSON：$jsonOutputPath')
    ..writeln('CSV：$csvOutputPath');
}

Future<Object?> _downloadJson(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'LiKeChengAbbreviationTool',
    );
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    }
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body);
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, String>> _loadOverrides(String path) async {
  final file = File(path);
  if (!await file.exists()) return const {};
  final decoded = jsonDecode(await file.readAsString());
  if (decoded is! Map) {
    throw FormatException('$path 顶层必须是 JSON 对象');
  }
  final result = <String, String>{};
  for (final entry in decoded.entries) {
    final abbreviation = _text(entry.value);
    if (abbreviation.isEmpty) continue;
    result[_normalize(entry.key.toString())] = abbreviation;
  }
  return result;
}

String _suggest(String rawName) {
  var name = _normalizeForDisplay(rawName);
  if (name.isEmpty) return '未命名';
  if (name.runes.length <= 4) return name;

  final qualifier = name.indexOf(RegExp(r'[（(【[]'));
  if (qualifier > 1) {
    name = name.substring(0, qualifier);
  }

  for (final prefix in const [
    '关于',
    '面向',
    '走进',
    '浅谈',
    '漫谈',
    '探索',
    '基于',
    '大学生',
  ]) {
    if (name.startsWith(prefix) &&
        name.runes.length - prefix.runes.length >= 4) {
      name = name.substring(prefix.length);
      break;
    }
  }

  final latinRuns = RegExp(
    r'[A-Za-z][A-Za-z0-9+#.-]{1,}',
  ).allMatches(name).map((match) => match.group(0)!).toList();
  if (latinRuns.isNotEmpty) {
    final latin = latinRuns.first;
    final chinese = name.replaceAll(latin, '');
    final suffix = String.fromCharCodes(chinese.runes.take(2));
    return '$latin$suffix';
  }

  return String.fromCharCodes(name.runes.take(4));
}

String _toCsv(List<_MappingRow> rows) {
  final buffer = StringBuffer();
  buffer.writeln(
    'course_name,abbreviation,status,occurrences,active_records,'
    'course_codes,departments',
  );
  for (final row in rows) {
    buffer.writeln(
      [
        row.name,
        row.abbreviation,
        row.status,
        '${row.records}',
        '${row.activeRecords}',
        row.codes.join('|'),
        row.departments.join('|'),
      ].map(_csvCell).join(','),
    );
  }
  return '\uFEFF$buffer';
}

String _csvCell(String value) => '"${value.replaceAll('"', '""')}"';

String _normalize(String raw) => _normalizeForDisplay(
  raw,
).replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r'[（）()【】\[\]《》<>]'), '');

String _normalizeForDisplay(String raw) =>
    raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _text(Object? value) => value?.toString().trim() ?? '';

String? _option(List<String> args, String name) {
  final prefix = '$name=';
  for (final argument in args) {
    if (argument.startsWith(prefix)) {
      return argument.substring(prefix.length);
    }
  }
  return null;
}

void _printHelp() {
  stdout.writeln('''
从 kcdg.njust.store 提取长课程名并生成简写候选。

用法：
  dart run tool/build_course_abbreviations.dart

可选参数：
  --source=<url>         课程索引地址
  --overrides=<path>     人工覆盖 JSON
  --output=<path>        输出 JSON
  --csv=<path>           输出 CSV
  --min-length=5         只保留长度大于该值的课程名
  --active-only          只处理 active=true 的课程

人工映射写入 tool/course_abbreviation_overrides.json。重新运行后，
覆盖项会标记为 manual，其余项标记为 suggested，同名候选会进入 conflicts。
''');
}

class _CourseAggregate {
  _CourseAggregate(this.name);

  final String name;
  final Set<String> codes = {};
  final Set<String> departments = {};
  int records = 0;
  int activeRecords = 0;
}

class _MappingRow {
  _MappingRow({
    required this.name,
    required this.abbreviation,
    required this.status,
    required this.records,
    required this.activeRecords,
    required this.codes,
    required this.departments,
  });

  final String name;
  final String abbreviation;
  String status;
  final int records;
  final int activeRecords;
  final List<String> codes;
  final List<String> departments;

  Map<String, Object?> toJson() => {
    'name': name,
    'abbreviation': abbreviation,
    'status': status,
    'records': records,
    'activeRecords': activeRecords,
    'codes': codes,
    'departments': departments,
  };
}
