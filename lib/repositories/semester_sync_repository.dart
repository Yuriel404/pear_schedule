import 'dart:convert';

import '../models/semester_date_catalog.dart';
import '../models/semester_sync_plan.dart';
import '../services/preferences_service.dart';
import '../services/remote_content_service.dart';
import '../services/demo_session.dart';
import 'repository.dart';
import 'settings_repository.dart';

/// 教务处教学周历的取数回调（由教务服务注入，测试可替换）。
///
/// 返回 null 表示「教务处暂时提供不了」（未登录、页面改版、没有该学期），
/// 调用方按“没有这个来源”处理，不抛异常。
typedef JwcSemesterDateFetcher = Future<DateTime?> Function(String semester);

/// 学期开学日期的同步（云端校历 + 教务处教学周历 + 智慧理工教学周历三个远端来源）。
///
/// 职责只有三件：保管远端校历、**判断某个学期要不要打扰用户**、记住用户的选择。
/// 开学日期本身仍然只由 [SettingsRepository] 持有，这里通过它读写，
/// 避免出现两个所有者互相覆盖。
///
/// 数据来源按优先级排列：
/// 1. 云端校历 JSON（[RemoteContentService]，一个文件覆盖全部学期，无需登录）；
/// 2. 教务处教学周历（需要本科登录态）；
/// 3. 智慧理工（ehall2）教学周历（匿名接口，按学期返回已发布行的起始日期）。
///
/// 前两个来源与 ehall2 并列参与判断：任一来源日期不同都要询问用户；本地未设置
/// 且三个来源没有冲突时，直接采用 ehall2 返回的值，不弹窗。
///
/// 一条贯穿始终的原则：**本地没有被同步设为的值，永远不会被远端改写。**
/// 判断依据是"这个日期当初是谁写进去的"（见 [_TrackedDate]）：
/// 只有当它确实来自上一次同步时，才允许跟着远端变；否则一律询问。
abstract class SemesterSyncRepository extends Repository {
  /// 是否开启云端同步；关闭后不请求网络、不提示，也不改动任何本地设置。
  bool get enabled;

  /// 是否已经拿到一份云端校历（哪怕里面一个学期都没有）。
  bool get hasCatalog;

  /// 云端校历；尚未拉取时为空校历。
  SemesterDateCatalog get catalog;

  Future<void> restore();

  Future<void> setEnabled(bool value);

  /// 确保校历已就绪；[force] 用于用户手动点击时的强制重拉。
  ///
  /// [semester] 是当前关心的学期：会尝试云端校历缺该学期时的教务处教学周历，
  /// 以及智慧理工（ehall2）教学周历；不传则只拉云端校历。
  Future<void> ensureCatalog({bool force, String? semester});

  /// 判断某个学期是否需要同步；返回 null 表示"这次不用打扰用户"。
  ///
  /// [forceReview] 是「用户主动要求核对」的语义（手动点「同步开学日期」、
  /// 切换学期）：绕过「已经决定过」与「本地为手动设置」两类抑制，只要
  /// 参考日期与本地不同就照常询问。自动路径（启动补同步）永远传 false。
  SemesterSyncPlan? planFor(String semester, {bool forceReview = false});

  /// 忘掉某个学期的「已决定」记录（切换学期清零开学日期时调用），
  /// 让新学期回到"还没问过"的初始状态。
  Future<void> forgetDecisions(String semester);

  /// [planFor] 返回 null 时用一句话说明现状。
  ///
  /// 自动路径静默时的排查文案、以及设置页「修改开始日期」附近的引导都
  /// 会用到——`planFor` 返回 null 的原因有很多种（本地为手动设置、
  /// 已经问过、已经与云端一致、云端没有这个学期、拉不到校历、同步被关闭），
  /// 不能笼统地说成"没有获取到云端校历"。
  String explainQuiet(String semester);

  /// 采用远端日期（用户确认或本地为空且无冲突时自动调用）。
  ///
  /// [source] 记录这个日期来自哪个来源（`cloud` 云端校历 / `jwc` 教务处 /
  /// `ehall2` 智慧理工教学周历），设置页的「来源」标注要如实区分。
  Future<void> applyCloudDate(
    String semester,
    DateTime date, {
    String source = 'cloud',
  });

  /// 记下用户对这组来源日期的决定（无论当时选了哪个），
  /// 同一个「教务处|云端|智慧理工」组合不再重复询问。
  Future<void> rememberDecision(
    String semester, {
    DateTime? jwcDate,
    DateTime? cloudDate,
    DateTime? ehall2Date,
  });

  /// 界面里手动改过开学日期后调用，让来源回到"手动"。
  Future<void> noteManualSetting(String? semester);

  /// 当前开学日期的来源文案，用于设置页展示。
  String sourceLabel(String semester);
}

class LocalSemesterSyncRepository extends SemesterSyncRepository {
  LocalSemesterSyncRepository(
    this._remote,
    this._settings,
    this._storage, {
    DemoSession? demoSession,
    JwcSemesterDateFetcher? fetchFromAcademicAffairs,
  }) : _demoSession = demoSession,
       _jwcFetcher = fetchFromAcademicAffairs;

  final RemoteContentService _remote;
  final SettingsRepository _settings;
  final PreferencesService _storage;
  final DemoSession? _demoSession;

  /// 教务处教学周历回退源；为 null（研究生、未装配）时永远不尝试。
  final JwcSemesterDateFetcher? _jwcFetcher;

  static const _enabledKey = 'semester_start_date_cloud_sync';
  static const _trackedKey = 'semester_start_date_tracked';
  static const _decisionsKey = 'semester_start_date_decisions';

  bool _enabled = true;
  bool _restored = false;
  SemesterDateCatalog _catalog = SemesterDateCatalog.empty;

  /// 本次会话是否已经请求过云端校历：无论成败都不再自动重拉，
  /// 避免每次切换学期都让用户等一个网络超时。手动点击可以强制重来。
  bool _catalogRequested = false;

  /// 本次会话内已经尝试过教务处查询的学期：无论成败都不再自动重试，
  /// 避免每次切换学期都白等一次教学周历请求。手动点击（force）可以重来。
  final Set<String> _jwcTried = <String>{};

  /// 本次会话内已经尝试过智慧理工教学周历查询的学期；规则同上。
  final Set<String> _ehall2Tried = <String>{};

  /// 教务处教学周历提供的日期，与云端校历并列持有、互不覆盖：
  /// 来源是互补关系，冲突时要在弹窗里同时展示差异。
  final Map<String, DateTime> _jwcDates = <String, DateTime>{};

  /// 智慧理工（ehall2）教学周历提供的日期；失败或没有该学期时不写入。
  final Map<String, DateTime> _ehall2Dates = <String, DateTime>{};

  /// 归一化学期 → 这个日期当初是谁写进去的。
  Map<String, _TrackedDate> _tracked = const {};

  /// 归一化学期 → 已经问过一次的「来源组合签名」
  /// （`教务处日期|云端日期|智慧理工日期`，缺失的来源记 `-`）。
  /// 同一组日期无论用户当时选了哪个，都不再重复询问。
  Map<String, String> _decisions = const {};

  /// 本次会话内已经提示过"云端没有这个学期"的学期，避免来回切学期反复打扰。
  final Set<String> _missingNotified = <String>{};

  @override
  bool get enabled => _enabled;

  @override
  bool get hasCatalog => !_catalog.isEmpty;

  @override
  SemesterDateCatalog get catalog => _catalog;

  @override
  Future<void> restore() async {
    if (_restored) return;
    final prefs = await _storage.open();
    _enabled = prefs.getBool(_enabledKey) ?? true;
    _tracked = _decodeTracked(prefs.getString(_trackedKey));
    _decisions = _decodeDecisions(prefs.getString(_decisionsKey));
    _restored = true;
    notifyListeners();
  }

  @override
  Future<void> setEnabled(bool value) async {
    await restore();
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();

    final prefs = await _storage.open();
    await prefs.setBool(_enabledKey, value);
  }

  @override
  Future<void> ensureCatalog({bool force = false, String? semester}) async {
    if (_demoSession?.active ?? false) return;
    await restore();
    if (!_enabled) return;

    // 1. 云端校历：本次会话拉过一次就不再拉（force 除外）。
    if (!_catalogRequested || force) {
      _catalogRequested = true;
      final catalog = await _remote.fetchSemesterDates();
      // 拉不到就维持空校历：界面会按"云端暂时没有数据"处理，不抛也不改本地。
      if (catalog != null) {
        _missingNotified.clear();
        _catalog = catalog;
        notifyListeners();
      }
    }

    // 2. 教务处教学周历与智慧理工教学周历：与云端校历并列的另外两个参考来源。
    //    同一学期一次会话只各查一次（force 除外）；失败等价于"没有这个来源"，
    //    两者并发拉取，互不阻塞，也不影响云端校历单独参与判断。
    final term = semester?.trim() ?? '';
    if (term.isEmpty) return;
    final key = _key(term);
    await Future.wait([
      _ensureJwcDate(term, key, force: force),
      _ensureEhall2Date(term, key, force: force),
    ]);
  }

  Future<void> _ensureJwcDate(
    String term,
    String key, {
    required bool force,
  }) async {
    final fetcher = _jwcFetcher;
    if (fetcher == null) return;
    if (_jwcTried.contains(key) && !force) return;
    _jwcTried.add(key);
    try {
      final date = await fetcher(term);
      if (date != null) {
        _jwcDates[key] = date;
        // 教务处补上了数据："没有这个学期"的提示记录失效了，值得再评估一次。
        _missingNotified.remove(key);
        notifyListeners();
      }
    } catch (_) {
      // 教务处拉取失败（会话失效、页面改版）等价于"没有这个来源"：
      // planFor 会用其它来源继续判断，不影响本地设置。
    }
  }

  Future<void> _ensureEhall2Date(
    String term,
    String key, {
    required bool force,
  }) async {
    if (_ehall2Tried.contains(key) && !force) return;
    _ehall2Tried.add(key);
    try {
      final date = await _remote.fetchTeachingWeekStartDate(term);
      if (date != null) {
        _ehall2Dates[key] = date;
        _missingNotified.remove(key);
        notifyListeners();
      }
    } catch (_) {
      // 接口匿名可访问但可能被网络/跨域/网关拦截；失败等价于"没有这个来源"，
      // 不让异常冒泡阻塞其它来源和本地设置。
    }
  }

  @override
  SemesterSyncPlan? planFor(String semester, {bool forceReview = false}) {
    if (_demoSession?.active ?? false) return null;
    final term = semester.trim();
    if (term.isEmpty || !_enabled) return null;
    final key = _key(term);
    if (!hasCatalog &&
        !_jwcDates.containsKey(key) &&
        !_ehall2Dates.containsKey(key)) {
      return SemesterSyncPlan.unavailable(term);
    }

    final cloudDate = _catalog.entryOf(term)?.startDate;
    final jwcDate = _jwcDates[key];
    final ehall2Date = _ehall2Dates[key];
    final localDate = _settings.semesterStartDate;

    if (cloudDate == null && jwcDate == null && ehall2Date == null) {
      // 三个来源都没有这个学期——不是错误，同一会话只提示一次。
      if (!_missingNotified.add(key)) return null;
      return SemesterSyncPlan.missing(term);
    }

    if (localDate != null) {
      // 参考数据与本地一致：教务处 = 校历 = 智慧理工 = 本地 → 不提示。
      final matchesEveryKnownSource =
          (cloudDate == null || _isSameDay(cloudDate, localDate)) &&
          (jwcDate == null || _isSameDay(jwcDate, localDate)) &&
          (ehall2Date == null || _isSameDay(ehall2Date, localDate));
      if (matchesEveryKnownSource) return null;

      // 本地日期是学生自己坚持设置的（弹窗后手动改过 = manual 且与当前值
      // 一致）→ 自动路径永不打扰，这是「云端不静默覆盖本地」的另一面：
      // 云端也不静默打扰用户。只有手动核对（forceReview）才重新询问。
      final record = _tracked[key];
      final isFirmManual =
          record != null &&
          record.source == 'manual' &&
          _isSameDay(record.date, localDate);
      if (isFirmManual && !forceReview) return null;

      // 这组「教务处|云端|智慧理工」组合已经问过一次（无论当时选了哪个）
      // 就不再打扰，否则用户采用某个来源后，还会因为另一个来源不同又被问一遍。
      if (!forceReview &&
          _decisions[key] ==
              _decisionSignature(jwcDate, cloudDate, ehall2Date)) {
        return null;
      }
    }

    final knownRemoteDates = [
      cloudDate,
      jwcDate,
      ehall2Date,
    ].whereType<DateTime>().toList();
    final hasRemoteConflict = knownRemoteDates.any(
      (date) => !_isSameDay(date, knownRemoteDates.first),
    );
    // 任意两个参考来源冲突 → 展示全部差异，让用户挑，不强推任何一个。
    if (hasRemoteConflict) {
      return SemesterSyncPlan.sourceConflict(
        semester: term,
        jwcDate: jwcDate,
        cloudDate: cloudDate,
        ehall2Date: ehall2Date,
        localDate: localDate,
      );
    }

    // 本地未设置且所有可用来源（含智慧理工教学周历）一致：
    // 无需询问，直接使用该接口值。
    if (localDate == null && ehall2Date != null) {
      return SemesterSyncPlan.autoAdopt(
        semester: term,
        ehall2Date: ehall2Date,
        jwcDate: jwcDate,
        cloudDate: cloudDate,
      );
    }

    // 剩下的就是「参考数据与本地不一致」（含本地未设置但接口无值）。
    return SemesterSyncPlan.referenceMismatch(
      semester: term,
      jwcDate: jwcDate,
      cloudDate: cloudDate,
      ehall2Date: ehall2Date,
      localDate: localDate,
    );
  }

  @override
  Future<void> applyCloudDate(
    String semester,
    DateTime date, {
    String source = 'cloud',
  }) async {
    if (_demoSession?.active ?? false) return;
    final term = semester.trim();
    if (term.isEmpty) return;
    await restore();
    await _settings.setSemesterStartDate(date);
    final normalized = DateTime(date.year, date.month, date.day);
    _tracked = Map<String, _TrackedDate>.of(_tracked)
      ..[_key(term)] = _TrackedDate(date: normalized, source: source);
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> rememberDecision(
    String semester, {
    DateTime? jwcDate,
    DateTime? cloudDate,
    DateTime? ehall2Date,
  }) async {
    if (_demoSession?.active ?? false) return;
    final term = semester.trim();
    if (term.isEmpty) return;
    await restore();
    _decisions = Map<String, String>.of(_decisions)
      ..[_key(term)] = _decisionSignature(jwcDate, cloudDate, ehall2Date);
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> forgetDecisions(String semester) async {
    if (_demoSession?.active ?? false) return;
    final term = semester.trim();
    if (term.isEmpty) return;
    await restore();
    _decisions = Map<String, String>.of(_decisions)..remove(_key(term));
    // 「云端没有这个学期」的提示记录也一并失效：清零后重新评估一次才公平。
    _missingNotified.remove(_key(term));
    await _persist();
    notifyListeners();
  }

  @override
  Future<void> noteManualSetting(String? semester) async {
    if (_demoSession?.active ?? false) return;
    final term = semester?.trim() ?? '';
    final localDate = _settings.semesterStartDate;
    if (term.isEmpty || localDate == null) return;
    await restore();
    final normalized = DateTime(localDate.year, localDate.month, localDate.day);
    final record = _tracked[_key(term)];
    if (record != null &&
        !record.fromRemote &&
        _isSameDay(record.date, normalized)) {
      return;
    }
    _tracked = Map<String, _TrackedDate>.of(_tracked)
      ..[_key(term)] = _TrackedDate(date: normalized, source: 'manual');
    // 手动改过之后，之前"这个云端日期问过了"的记录也就失效了：
    // 用户的口味变了，下次值得再问一次。
    _decisions = Map<String, String>.of(_decisions)..remove(_key(term));
    await _persist();
    notifyListeners();
  }

  @override
  String explainQuiet(String semester) {
    if (_demoSession?.active ?? false) {
      return '本地演示模式使用固定的演示开学日期，不读取云端校历。';
    }
    final term = semester.trim();
    if (!_enabled) {
      return '开学日期同步已关闭：需要时可在「开学日期同步」开关重新打开。';
    }
    final cloudDate = _catalog.entryOf(term)?.startDate;
    final jwcDate = _jwcDates[_key(term)];
    final ehall2Date = _ehall2Dates[_key(term)];
    final localDate = _settings.semesterStartDate;
    if (cloudDate == null && jwcDate == null && ehall2Date == null) {
      if (!hasCatalog) {
        return '暂时没有获取到校历数据，可稍后重试或在下方手动选择日期。';
      }
      // 与 planFor 里那句保持同一个说法。
      return SemesterSyncPlan.missing(term).message;
    }
    // planFor 为 null 的剩下两种：全部一致、或这组数据之前已经决定过
    //（同一批数据不反复弹窗，手动核对时用一句话说明现状）。
    final localMatchesAll =
        localDate != null &&
        (cloudDate == null || _isSameDay(cloudDate, localDate)) &&
        (jwcDate == null || _isSameDay(jwcDate, localDate)) &&
        (ehall2Date == null || _isSameDay(ehall2Date, localDate));
    if (localMatchesAll) {
      return '本地日期与参考日期一致（${formatSemesterDate(localDate)}），无需更新。';
    }
    if (localDate == null) {
      return '本学期待设置：可点击下方「选择开始日期」手动选择，'
          '或点击「同步开学日期」采用参考日期。';
    }
    // 本地是学生自己坚持设置的日期：自动路径不再打扰，
    // 说明里要交代清楚"不会被自动覆盖"，避免用户以为同步坏了。
    final record = _tracked[_key(semester)];
    final isFirmManual =
        record != null &&
        record.source == 'manual' &&
        _isSameDay(record.date, localDate);
    if (isFirmManual) {
      return '本地日期 ${formatSemesterDate(localDate)} 为手动设置，'
          '不会被自动同步覆盖（参考日期：教务处系统 '
          '${jwcDate == null ? '未提供' : formatSemesterDate(jwcDate)}、'
          '云端校历 ${cloudDate == null ? '未提供' : formatSemesterDate(cloudDate)}、'
          '智慧理工教学周历 ${ehall2Date == null ? '未提供' : formatSemesterDate(ehall2Date)}）。'
          '如需改用参考日期，可点击「同步开学日期」重新核对。';
    }
    // 本地与参考不一致、但已经决定过：如实说明两边分别是什么，
    // 不解释历史决定（用户想改用参考日期时，「修改开始日期」随时可用）。
    return '本地日期 ${formatSemesterDate(localDate)} 与参考日期不一致：'
        '教务处系统 ${jwcDate == null ? '未提供' : formatSemesterDate(jwcDate)}、'
        '云端校历 ${cloudDate == null ? '未提供' : formatSemesterDate(cloudDate)}、'
        '智慧理工教学周历 ${ehall2Date == null ? '未提供' : formatSemesterDate(ehall2Date)}。'
        '如需改用参考日期，可点击「修改开始日期」选择。';
  }

  @override
  String sourceLabel(String semester) {
    if (_demoSession?.active ?? false) return '本地演示';
    final date = _settings.semesterStartDate;
    if (date == null) return '尚未设置';
    final record = _tracked[_key(semester)];
    // 没有记录（本功能上线前就设置好的）或记录与当前值不一致（之后改过），
    // 都按"手动设置"对待——宁可保守，也不要把用户的值当成同步数据。
    if (record == null || !_isSameDay(record.date, date)) return '手动设置';
    switch (record.source) {
      case 'jwc':
        return '教务处同步';
      case 'cloud':
        return '云端同步';
      case 'ehall2':
        return '智慧理工同步';
      default:
        return '手动设置';
    }
  }

  String _key(String term) => normalizeTermKey(term);

  /// 一组「教务处|云端|智慧理工」日期的唯一签名；缺失的来源记 `-`。
  String _decisionSignature(
    DateTime? jwcDate,
    DateTime? cloudDate,
    DateTime? ehall2Date,
  ) {
    final jwc = jwcDate == null ? '-' : formatSemesterDate(jwcDate);
    final cloud = cloudDate == null ? '-' : formatSemesterDate(cloudDate);
    final ehall2 = ehall2Date == null ? '-' : formatSemesterDate(ehall2Date);
    return '$jwc|$cloud|$ehall2';
  }

  bool _isSameDay(DateTime left, DateTime right) =>
      left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;

  Future<void> _persist() async {
    final prefs = await _storage.open();
    await prefs.setString(_trackedKey, _encodeTracked());
    await prefs.setString(_decisionsKey, jsonEncode(_decisions));
  }

  String _encodeTracked() => jsonEncode({
    for (final entry in _tracked.entries)
      entry.key: {
        'date': formatSemesterDate(entry.value.date),
        'source': entry.value.source,
        // 兼容旧版存档的布尔字段；新版以 source 为准。
        'cloud': entry.value.fromRemote,
      },
  });

  Map<String, _TrackedDate> _decodeTracked(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, _TrackedDate>{};
      for (final pair in decoded.entries) {
        final fields = pair.value;
        if (fields is! Map) continue;
        final date = _decode(fields['date']?.toString());
        if (date == null) continue;
        // 新存档带 source（cloud / jwc / ehall2 / manual）；旧存档只有 cloud 布尔值。
        final rawSource = fields['source'];
        final source =
            (rawSource == 'cloud' ||
                rawSource == 'jwc' ||
                rawSource == 'ehall2' ||
                rawSource == 'manual')
            ? rawSource.toString()
            : (fields['cloud'] == true ? 'cloud' : 'manual');
        result[pair.key.toString()] = _TrackedDate(date: date, source: source);
      }
      return result;
    } catch (_) {
      // 存档损坏等价于没有存档：最坏的结果只是多问一次。
      return const {};
    }
  }

  Map<String, String> _decodeDecisions(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return <String, String>{
        for (final pair in decoded.entries)
          if (pair.value is String) pair.key.toString(): pair.value as String,
      };
    } catch (_) {
      return const {};
    }
  }

  /// 读回 `yyyy-MM-dd`；格式不对或日期非法（如 `2026-02-31`）返回 null。
  DateTime? _decode(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }
}

/// 一个学期里，本地这个开学日期当初是谁写进去的。
class _TrackedDate {
  const _TrackedDate({required this.date, required this.source});

  final DateTime date;

  /// 写入来源：`cloud`（云端校历）/ `jwc`（教务处教学周历）
  /// / `ehall2`（智慧理工教学周历）/ `manual`（学生自己设置）。
  ///
  /// 来自任一远端来源的日期，远端再变时可以直接跟着更新（仍会询问）；
  /// 学生自己设置/修改过的日期，远端不允许覆盖。
  final String source;

  bool get fromRemote =>
      source == 'cloud' || source == 'jwc' || source == 'ehall2';
}
