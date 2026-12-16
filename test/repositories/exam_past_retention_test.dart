import 'package:flutter_test/flutter_test.dart';

import 'package:njust_schedule/models/exam_entry.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

/// 考试「考完就消失」的防护：
/// - 教务不再返回的已考完考试继续留在列表里，供置灰/划线展示；
/// - 尚未考完的考试若被教务移除（取消/改期），不应当作历史记录留着；
/// - 教务偶发空列表时不能抹掉本地已有记录。
void main() {
  const semester = '2026-2027-1';
  const pastTime = '2026-12-10 09:00~11:00';
  const futureTime = '2026-12-28 14:00~16:00';
  final fixedNow = DateTime(2026, 12, 16, 12);

  late _MemoryStorage storage;
  late _FakeJwcService service;

  LocalExamsRepository repo() => LocalExamsRepository(
    service,
    storage,
    accountKeyProvider: () => '922110800724',
    now: () => fixedNow,
  );

  ExamEntry exam({
    String code = 'A001',
    String name = '高等数学',
    String time = futureTime,
    String room = 'A101',
    String seat = '1',
    String semesterName = semester,
  }) => ExamEntry(
    semester: semesterName,
    courseCode: code,
    courseName: name,
    examTime: time,
    examRoom: room,
    seatNumber: seat,
  );

  setUp(() {
    storage = _MemoryStorage();
    service = _FakeJwcService();
  });

  test('已考完且教务不再返回的考试继续保留，并写入存档', () async {
    final past = exam(code: 'P001', name: '已考完的课', time: pastTime);
    final future = exam(code: 'F002', name: '还没考的课');
    service.exams = [past, future];

    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams.map((e) => e.courseCode), ['P001', 'F002']);

    // 下一次同步教务只返回未来那场；已考完的不能被整表替换掉。
    service.exams = [future];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams.map((e) => e.courseCode), ['F002', 'P001']);

    // 存档里同样保留；重新恢复后仍在。
    final raw = storage.values[LocalExamsRepository.storageKey]! as String;
    expect(raw, contains('P001'));
    final restored = repo();
    await restored.restore();
    expect(
      restored.exams.map((e) => e.courseCode),
      containsAll(['P001', 'F002']),
    );
  });

  test('尚未考完却从教务结果消失的考试不保留', () async {
    final removed = exam(code: 'F002', name: '被取消的考试');
    final kept = exam(code: 'F003', name: '另一场考试');
    service.exams = [removed, kept];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);

    // 教务撤掉了 F002（取消/改场次），它还没考完，不应当作历史记录。
    service.exams = [kept];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams.map((e) => e.courseCode), ['F003']);
  });

  test('教务返回空列表时保留本地数据，不整表清空', () async {
    final past = exam(code: 'P001', name: '已考完的课', time: pastTime);
    final future = exam(code: 'F002', name: '还没考的课');
    service.exams = [past, future];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);

    service.exams = const [];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams.map((e) => e.courseCode), ['P001', 'F002']);
  });

  test('同一门课的考试时间/地点调整：采用最新记录，不残留旧时间', () async {
    final old = exam(code: 'A001', time: pastTime, room: 'A101');
    service.exams = [old];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);

    final moved = exam(code: 'A001', time: futureTime, room: 'B202');
    service.exams = [moved];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams, hasLength(1));
    expect(repository.exams.single.examTime, futureTime);
    expect(repository.exams.single.examRoom, 'B202');
  });

  test('换学期后旧学期的考试不串进当前学期', () async {
    final oldTerm = exam(
      code: 'OLD1',
      name: '上学期考试',
      time: '2026-06-10 09:00~11:00',
      semesterName: '2025-2026-2',
    );
    service.exams = [oldTerm];
    final repository = repo();
    await repository.restore();
    await repository.refresh(
      semesterName: '2025-2026-2',
      isGraduateAccount: false,
    );

    final current = exam(code: 'F002', name: '本学期考试');
    service.exams = [current];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    expect(repository.exams.map((e) => e.courseCode), ['F002']);
  });

  test('研究生账号也走同一拉取路径，不再把考试列表直接置空', () async {
    final future = exam(code: 'G001', name: '研究生考试');
    service.exams = [future];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: true);
    expect(repository.exams.map((e) => e.courseCode), ['G001']);
  });

  test('教务考试的本地修改与备注跨同步保留，恢复时只清覆盖值', () async {
    service.exams = [
      exam(code: 'A001', time: futureTime, room: 'A101', seat: '1'),
    ];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);

    final current = repository.exams.single;
    await repository.saveExamOverride(
      current.copyWith(overrideExamRoom: 'B202', note: '带计算器'),
    );
    expect(repository.exams.single.displayExamRoom, 'B202');
    expect(repository.exams.single.note, '带计算器');

    // 重开仓库：修改与备注仍在。
    final restored = repo();
    await restored.restore();
    expect(restored.exams.single.displayExamRoom, 'B202');
    expect(restored.exams.single.note, '带计算器');

    // 教务把教室改了：新值落进原始字段，用户覆盖值保留，差异能识别。
    service.exams = [
      exam(code: 'A001', time: futureTime, room: 'C303', seat: '1'),
    ];
    await restored.refresh(semesterName: semester, isGraduateAccount: false);
    final refreshed = restored.exams.single;
    expect(refreshed.examRoom, 'C303');
    expect(refreshed.displayExamRoom, 'B202');
    expect(refreshed.divergentFields, ['地点']);

    // 恢复教务值：只清覆盖，备注保留。
    await restored.restoreExamAutoValues(refreshed);
    expect(restored.exams.single.displayExamRoom, 'C303');
    expect(restored.exams.single.isEdited, isFalse);
    expect(restored.exams.single.note, '带计算器');
  });

  test('存档里的自建考试与保留的历史考试并存', () async {
    final past = exam(code: 'P001', time: pastTime);
    service.exams = [past];
    final repository = repo();
    await repository.restore();
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    await repository.saveCustomExam(
      ExamEntry(
        semester: '',
        courseCode: '',
        courseName: '补考',
        examTime: futureTime,
        examRoom: 'C101',
        seatNumber: '9',
        isCustom: true,
      ),
    );

    service.exams = [exam(code: 'F002')];
    await repository.refresh(semesterName: semester, isGraduateAccount: false);
    final codes = repository.exams
        .map((e) => e.isCustom ? 'custom' : e.courseCode)
        .toSet();
    expect(codes, {'F002', 'P001', 'custom'});
  });
}

class _FakeJwcService extends NjustJwcService {
  List<ExamEntry> exams = const [];

  @override
  Future<List<ExamEntry>> fetchExams({
    required String semesterName,
    bool jitter = false,
  }) async => exams;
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
