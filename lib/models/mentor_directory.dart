/// 导师信息镜像总索引 `/data/index.json` 的内容模型。
///
/// 一份索引同时给出两样东西：22 个学院的清单（带学科数与导师数），以及全站
/// 导师的扁平索引。后者一次下载即可在本地做搜索，不必按学院逐个请求。
///
/// 字段与镜像 `API.md` 第 4.1 节一致。`people` 里有 7 条重复（同一位导师的同一
/// 学科在源页面出现两行，`key` 相同），按 `key` 去重后与档案文件数一致。
library;

/// 一个学院。
class MentorCollege {
  const MentorCollege({
    required this.yxsh,
    required this.name,
    required this.disciplineCount,
    required this.supervisorCount,
    this.sourceUrl = '',
  });

  /// 学院编号，三位数字，例如 `101`。名单与档案的取数路径都用它。
  final String yxsh;

  final String name;

  /// 该学院下的一级学科数。
  final int disciplineCount;

  /// 该学院的导师人数。
  final int supervisorCount;

  /// 源页面地址，仅用于「在浏览器中打开」的兜底。
  final String sourceUrl;

  Map<String, Object?> toJson() => {
    'yxsh': yxsh,
    'name': name,
    'disciplines': disciplineCount,
    'supervisors': supervisorCount,
    if (sourceUrl.isNotEmpty) 'url': sourceUrl,
  };

  /// 单条解析。缺 `yxsh` 或 `name` 视为坏行，整份存档里的坏行直接跳过。
  static MentorCollege? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final yxsh = _text(raw['yxsh']);
    final name = _text(raw['name']);
    if (yxsh.isEmpty || name.isEmpty) return null;
    return MentorCollege(
      yxsh: yxsh,
      name: name,
      disciplineCount: _count(raw['disciplines']),
      supervisorCount: _count(raw['supervisors']),
      sourceUrl: _text(raw['url']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MentorCollege &&
      other.yxsh == yxsh &&
      other.name == name &&
      other.disciplineCount == disciplineCount &&
      other.supervisorCount == supervisorCount &&
      other.sourceUrl == sourceUrl;

  @override
  int get hashCode =>
      Object.hash(yxsh, name, disciplineCount, supervisorCount, sourceUrl);
}

/// 扁平索引里的一位导师。只留搜索与跳转需要的字段。
class MentorPerson {
  const MentorPerson({
    required this.name,
    required this.yxsh,
    required this.discipline,
    required this.doctoral,
    required this.key,
  });

  final String name;

  /// 所属学院编号，学院名称由 [MentorDirectory.collegeNameOf] 换算。
  final String yxsh;

  /// 一级学科名称，带学科代码前缀，例如 `0811 控制科学与工程`。
  final String discipline;

  final bool doctoral;

  /// 档案键，档案地址的 SHA-1。同一条记录可能在同一学科出现两行，靠它去重。
  final String key;

  /// 存档里的写法：定长数组，省掉键名。
  ///
  /// 索引有两千多条，字段名重复一遍就是几百 KB。顺序固定为
  /// 姓名、学院编号、学科、是否博导、档案键，**不要调整**，旧存档按这个顺序读。
  List<Object?> toRow() => [name, yxsh, discipline, doctoral ? 1 : 0, key];

  Map<String, Object?> toJson() => {
    'name': name,
    'yxsh': yxsh,
    'discipline': discipline,
    'doctoral': doctoral,
    'key': key,
  };

  /// 兼容两种写法：存档里的定长数组，以及镜像原始 JSON 的键值对。
  static MentorPerson? fromJson(Object? raw) {
    if (raw is List) {
      if (raw.length < 5) return null;
      final name = _text(raw[0]);
      final yxsh = _text(raw[1]);
      final key = _text(raw[4]);
      if (name.isEmpty || key.isEmpty) return null;
      return MentorPerson(
        name: name,
        yxsh: yxsh,
        discipline: _text(raw[2]),
        doctoral: raw[3] == 1 || raw[3] == true,
        key: key,
      );
    }
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    final key = _text(raw['key']);
    if (name.isEmpty || key.isEmpty) return null;
    return MentorPerson(
      name: name,
      yxsh: _text(raw['yxsh']),
      discipline: _text(raw['discipline']),
      doctoral: raw['doctoral'] == true,
      key: key,
    );
  }

  @override
  bool operator ==(Object other) => other is MentorPerson && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// 一份完整索引：学院清单、全站导师、以及两个时间戳。
class MentorDirectory {
  const MentorDirectory({
    required this.colleges,
    required this.people,
    required this.generatedAt,
    required this.cachedAt,
  });

  final List<MentorCollege> colleges;

  /// 已按 [MentorPerson.key] 去重。
  final List<MentorPerson> people;

  /// 镜像生成这份数据的时间。只用于展示「更新于」，不参与缓存判断。
  final DateTime generatedAt;

  /// 本地取到这份数据的时间，由调用方给出。缓存有效期按它算。
  final DateTime cachedAt;

  bool get isEmpty => colleges.isEmpty;

  /// 学院名称，取不到时返回空串。
  String collegeNameOf(String yxsh) {
    for (final college in colleges) {
      if (college.yxsh == yxsh) return college.name;
    }
    return '';
  }

  /// 全站搜索。姓名、学科、学院名称命中都算，空查询返回空列表。
  ///
  /// 本地过滤两千多条，一次几十微秒，不必建索引。
  List<MentorPerson> search(String query, {int limit = 80}) {
    final needle = query.trim();
    if (needle.isEmpty) return const <MentorPerson>[];

    final names = <String, String>{
      for (final college in colleges) college.yxsh: college.name,
    };
    final hits = <MentorPerson>[];
    for (final person in people) {
      final matched =
          person.name.contains(needle) ||
          person.discipline.contains(needle) ||
          (names[person.yxsh] ?? '').contains(needle);
      if (!matched) continue;
      hits.add(person);
      if (hits.length >= limit) break;
    }
    return hits;
  }

  Map<String, Object?> toJson() => {
    'cachedAt': cachedAt.toIso8601String(),
    'generatedAt': generatedAt.toIso8601String(),
    'colleges': [for (final college in colleges) college.toJson()],
    'people': [for (final person in people) person.toRow()],
  };

  /// 整份存档解析。学院列表为空返回 null：空目录等同于没取到数据，留着只会
  /// 渲染一个空列表，不如当作没有缓存重新取。
  static MentorDirectory? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final collegesRaw = raw['colleges'];
    if (collegesRaw is! List) return null;

    final colleges = <MentorCollege>[];
    for (final item in collegesRaw) {
      final college = MentorCollege.fromJson(item);
      if (college != null) colleges.add(college);
    }
    if (colleges.isEmpty) return null;

    final people = <MentorPerson>[];
    final seen = <String>{};
    for (final item in (raw['people'] as List? ?? const [])) {
      final person = MentorPerson.fromJson(item);
      // 镜像的 people 有重复行，落到本地只留第一次出现的那条。
      if (person == null || !seen.add(person.key)) continue;
      people.add(person);
    }

    final cachedAt = _time(raw['cachedAt'] ?? raw['fetchedAt']);
    final generatedAt = _time(raw['generatedAt']);
    return MentorDirectory(
      colleges: colleges,
      people: people,
      generatedAt: generatedAt,
      cachedAt: cachedAt,
    );
  }
}

String _text(Object? value) => value is String ? value.trim() : '';

/// 时间解析不了时退回纪元时间，页面会显示「未知」而不是崩掉。
DateTime _time(Object? value) {
  final text = _text(value);
  if (text.isEmpty) return DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.tryParse(text) ?? DateTime.fromMillisecondsSinceEpoch(0);
}

int _count(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}
