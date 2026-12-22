import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/cet_score_entry.dart';
import 'package:njust_schedule/models/score_entry.dart';
import 'package:njust_schedule/repositories/scores_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

ScoreEntry _entry(String score) {
  return ScoreEntry(
    semester: '2026-2027-1',
    courseCode: '06039901',
    courseName: 'Python程序设计',
    score: score,
    scoreFlag: '',
    credit: '2',
    totalHours: '32',
    assessmentMethod: '',
    courseAttribute: '',
    courseNature: '',
  );
}

class _FakeJwcService extends NjustJwcService {
  List<ScoreEntry> currentScores = [];

  @override
  Future<List<ScoreEntry>> fetchScores({bool jitter = false}) async {
    return List.of(currentScores);
  }

  @override
  Future<CetScoreEntry?> fetchBestCetScore({bool jitter = false}) async => null;
}

class _BlockingJwcService extends NjustJwcService {
  final List<Completer<List<ScoreEntry>>> calls = [];

  @override
  Future<List<ScoreEntry>> fetchScores({bool jitter = false}) {
    final completer = Completer<List<ScoreEntry>>();
    calls.add(completer);
    return completer.future;
  }

  @override
  Future<CetScoreEntry?> fetchBestCetScore({bool jitter = false}) async => null;
}

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  String? getString(String key) => values[key] as String?;

  @override
  bool? getBool(String key) => values[key] as bool?;

  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  test('成绩刷新为请评教时保留上一次成绩，恢复正式分数后清除', () async {
    final service = _FakeJwcService();
    final storage = _MemoryStorage();
    final repository = LocalScoresRepository(service, storage);
    addTearDown(repository.dispose);

    service.currentScores = [_entry('93')];
    await repository.refresh(isGraduateAccount: false, includeCet: false);
    expect(repository.scores.single.displayScore, '93');

    service.currentScores = [_entry('成绩请评教')];
    await repository.refresh(isGraduateAccount: false, includeCet: false);
    final placeholder = repository.scores.single;
    expect(placeholder.score, '成绩请评教');
    expect(placeholder.retainedScore, '93');
    expect(placeholder.displayScore, '93');
    expect(
      storage.values[LocalScoresRepository.storageKey],
      contains('"retainedScore":"93"'),
    );

    // 重启后原始成绩仍在，页面不会退回只剩“成绩请评教”。
    final restarted = LocalScoresRepository(service, storage);
    addTearDown(restarted.dispose);
    await restarted.restore();
    expect(restarted.scores.single.displayScore, '93');

    service.currentScores = [_entry('95')];
    await repository.refresh(isGraduateAccount: false, includeCet: false);
    expect(repository.scores.single.retainedScore, isEmpty);
    expect(repository.scores.single.displayScore, '95');
  });

  test('评教后的回查等待在途请求结束，再发一次新请求', () async {
    final service = _BlockingJwcService();
    final storage = _MemoryStorage();
    final repository = LocalScoresRepository(service, storage);
    addTearDown(repository.dispose);

    final first = repository.refresh(
      isGraduateAccount: false,
      includeCet: false,
    );
    final second = repository.refresh(
      isGraduateAccount: false,
      includeCet: false,
      waitForInFlight: true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(service.calls, hasLength(1));

    service.calls[0].complete([_entry('成绩请评教')]);
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(service.calls, hasLength(2));

    service.calls[1].complete([_entry('93')]);
    await second;
    expect(repository.scores.single.score, '93');
  });
}
