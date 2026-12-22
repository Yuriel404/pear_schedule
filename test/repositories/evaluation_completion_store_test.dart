import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/repositories/evaluation_completion_store.dart';
import 'package:njust_schedule/services/preferences_service.dart';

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
  test('已评教课程按账号保存，重启后可恢复', () async {
    final storage = _MemoryStorage();
    final store = EvaluationCompletionStore(storage);
    await store.restore();
    await store.markCompleted('2024001', ['code:06039901']);
    expect(store.isCompleted('2024001', 'code:06039901'), isTrue);
    expect(store.isCompleted('2024002', 'code:06039901'), isFalse);

    final restarted = EvaluationCompletionStore(storage);
    await restarted.restore();
    expect(restarted.isCompleted('2024001', 'code:06039901'), isTrue);
    expect(restarted.isCompleted('2024002', 'code:06039901'), isFalse);
  });

  test('列表刷新时待评课程清除已评教记录，已提交课程保留', () async {
    final storage = _MemoryStorage();
    final store = EvaluationCompletionStore(storage);
    await store.restore();
    await store.markCompleted('2024001', [
      'code:06039901',
      'code:36100002',
      'code:10063001',
    ]);

    await store.syncFromTasks(
      '2024001',
      submitted: {'code:06039901', 'code:36100002'},
      pending: {'code:10063001'},
    );

    expect(store.isCompleted('2024001', 'code:06039901'), isTrue);
    expect(store.isCompleted('2024001', 'code:36100002'), isTrue);
    expect(store.isCompleted('2024001', 'code:10063001'), isFalse);
  });

  test('课程编号缺失时退回课程名作为身份', () {
    expect(
      EvaluationCompletionStore.courseKeyFor(
        courseCode: '  ',
        courseName: ' Python程序设计 ',
      ),
      'name:Python程序设计',
    );
    expect(
      EvaluationCompletionStore.courseKeyFor(
        courseCode: '06039901',
        courseName: 'Python程序设计',
      ),
      'code:06039901',
    );
  });
}
