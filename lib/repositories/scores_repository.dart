import 'repository.dart';
import 'dart:convert';
import '../services/preferences_service.dart';
import '../services/demo_data.dart';
import '../services/demo_session.dart';
import '../services/njust_jwc_service.dart';
import '../models/score_entry.dart';
import '../models/cet_score_entry.dart';

abstract class ScoresRepository extends Repository {
  String? get lastError;
  bool get isRefreshing;
  CetScoreEntry? get cetScore;
  List<ScoreEntry> get scores;
  bool get hasScoresCache;
  Future<void> restore();

  /// [spacing] 非空时，在「成绩」与「四六级」两次请求之间等待该时长。
  ///
  /// 启动批量刷新用 1s 错峰，避免连着打教务处。
  /// [jitter] 默认 false：查成绩是用户点出来的操作，不该人为延后；
  /// 只有后台静默补拉会显式传 true。
  /// [includeCet] 默认 true。只关心课程成绩的页面（如「选课情况汇总」）
  /// 传 false，跳过四六级那次请求，已有的四六级缓存保持不变。
  Future<void> refresh({
    required bool isGraduateAccount,
    bool jitter = false,
    Duration? spacing,
    bool includeCet = true,
    bool waitForInFlight = false,
  });
  Future<void> clearRemoteState();
}

class LocalScoresRepository extends ScoresRepository {
  /// 成绩的本地缓存键（公开的原因同 `LocalExamsRepository.storageKey`：
  /// 后台同步要写回同一份存档）。
  static const storageKey = 'score_entries';

  @override
  String? get lastError => _lastError;

  @override
  bool get isRefreshing => _isRefreshing;

  @override
  CetScoreEntry? get cetScore => _cetScore;

  @override
  List<ScoreEntry> get scores => List.unmodifiable(_scores);

  LocalScoresRepository(
    this._service,
    this._storage, {
    DemoSession? demoSession,
  }) : _demoSession = demoSession;
  final NjustJwcService _service;
  final PreferencesService _storage;
  final DemoSession? _demoSession;
  List<ScoreEntry> _scores = const [];
  CetScoreEntry? _cetScore;
  bool _isRefreshing = false;
  String? _lastError;

  /// 远程请求代次；清缓存（换号）时递增，丢弃在途的旧账号结果。
  int _remoteEpoch = 0;
  Future<void>? _refreshFuture;
  @override
  bool get hasScoresCache => _scores.isNotEmpty;
  @override
  Future<void> restore() async {
    if (_demoSession?.active ?? false) {
      _scores = DemoData.scores(_demoSession!);
      _cetScore = DemoData.cetScore;
      notifyListeners();
      return;
    }
    final prefs = await _storage.open();
    _scores = _decodeScores(prefs.getString(storageKey));
    _cetScore = _decodeCetScore(prefs.getString('cet_score_entry'));
    notifyListeners();
  }

  @override
  Future<void> refresh({
    required bool isGraduateAccount,
    bool jitter = false,
    Duration? spacing,
    bool includeCet = true,
    bool waitForInFlight = false,
  }) async {
    while (true) {
      final inFlight = _refreshFuture;
      if (inFlight == null) break;
      // 普通调用复用正在进行的请求；评教完成后的回查要等它结束再拉一次，
      // 否则会拿到评教前就发出的旧结果。
      if (!waitForInFlight) return inFlight;
      await inFlight;
    }
    final future = _runRefresh(
      isGraduateAccount: isGraduateAccount,
      jitter: jitter,
      spacing: spacing,
      includeCet: includeCet,
    );
    _refreshFuture = future;
    try {
      await future;
    } finally {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    }
  }

  Future<void> _runRefresh({
    required bool isGraduateAccount,
    required bool jitter,
    required Duration? spacing,
    required bool includeCet,
  }) async {
    _isRefreshing = true;
    _lastError = null;
    final epoch = _remoteEpoch;
    notifyListeners();
    try {
      final latest = await _service.fetchScores(jitter: jitter);
      // 换号 / 清缓存后旧账号的成绩不能写进当前账号。
      if (epoch != _remoteEpoch) return;
      // 教务返回空列表多半是会话异常 / 页面改版 / 参数被拒，不是“成绩被清空”。
      // 直接覆盖会让本地缓存凭空消失，因此保留旧数据并报错，等下次刷新。
      if (latest.isEmpty && _scores.isNotEmpty) {
        _lastError = '成绩查询返回空列表，已保留本地数据';
        return;
      }
      CetScoreEntry? cet = _cetScore;
      if (includeCet) {
        if (spacing != null && !isGraduateAccount) {
          // 两次请求之间留出间隔（研究生没有四六级，不必等）。
          await Future<void>.delayed(spacing);
          if (epoch != _remoteEpoch) return;
        }
        cet = isGraduateAccount
            ? null
            : await _service.fetchBestCetScore(jitter: jitter);
        if (epoch != _remoteEpoch) return;
      }
      final carriedLatest = carryRetainedScores(latest, _scores);
      _scores = carriedLatest;
      if (includeCet) _cetScore = cet;
      await _persist();
    } catch (error) {
      if (epoch != _remoteEpoch) return;
      _lastError = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (epoch == _remoteEpoch) {
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<void> clearRemoteState() async {
    _remoteEpoch++;
    _refreshFuture = null;
    _isRefreshing = false;
    _scores = const [];
    _cetScore = null;
    _lastError = null;
    if (!(_demoSession?.active ?? false)) {
      await _persist();
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    if (_demoSession?.active ?? false) return;
    final prefs = await _storage.open();
    await prefs.setString(
      storageKey,
      jsonEncode(_scores.map((entry) => entry.toJson()).toList()),
    );
    if (_cetScore == null) {
      await prefs.remove('cet_score_entry');
    } else {
      await prefs.setString('cet_score_entry', jsonEncode(_cetScore!.toJson()));
    }
  }

  List<ScoreEntry> _decodeScores(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (item) =>
                ScoreEntry.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  CetScoreEntry? _decodeCetScore(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return CetScoreEntry.fromJson(map);
    } catch (_) {
      return null;
    }
  }
}
