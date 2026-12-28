import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';

ExamEntry baseExam() => const ExamEntry(
  semester: '2026-2027秋学期',
  courseCode: '',
  courseName: '高等工程数学I',
  examTime: '2026-12-13 08:25~10:25',
  examRoom: 'I-206',
  seatNumber: '31',
);

void main() {
  group('教务考试的本地覆盖', () {
    test('没有覆盖时展示值等于原值', () {
      final exam = baseExam();
      expect(exam.displayExamTime, exam.examTime);
      expect(exam.displayExamRoom, exam.examRoom);
      expect(exam.displaySeatNumber, exam.seatNumber);
      expect(exam.isEdited, isFalse);
      expect(exam.divergentFields, isEmpty);
    });

    test('覆盖后展示值跟随用户值，原值不动', () {
      final exam = baseExam().copyWith(overrideExamRoom: 'I-301');
      expect(exam.displayExamRoom, 'I-301');
      expect(exam.examRoom, 'I-206');
      expect(exam.isEdited, isTrue);
    });

    test('用户值与教务值相同不算差异', () {
      final exam = baseExam().copyWith(overrideExamRoom: 'I-206');
      expect(exam.displayExamRoom, 'I-206');
      expect(exam.divergentFields, isEmpty);
    });

    test('教务值变了之后差异被识别出来', () {
      final edited = baseExam().copyWith(overrideExamRoom: 'I-301');
      final refreshed = edited.copyWith(examRoom: 'I-402');
      expect(refreshed.divergentFields, ['地点']);
      expect(refreshed.displayExamRoom, 'I-301');
    });

    test('三个字段同时被改时都进差异列表', () {
      final edited = baseExam().copyWith(
        overrideExamTime: '2026-12-14 14:00~16:00',
        overrideExamRoom: 'I-301',
        overrideSeatNumber: '12',
      );
      final refreshed = edited.copyWith(
        examTime: '2026-12-15 09:00~11:00',
        examRoom: 'I-402',
        seatNumber: '88',
      );
      expect(refreshed.divergentFields, ['时间', '地点', '座位号']);
    });

    test('身份键用原值算，改了时间也认得自己', () {
      final edited = baseExam().copyWith(
        overrideExamTime: '2026-12-14 14:00~16:00',
      );
      expect(edited.identityKey, baseExam().identityKey);
    });

    test('同名但课程号不同的考试身份不同', () {
      const required = ExamEntry(
        semester: '2026-2027-1',
        courseCode: '01095101',
        courseName: '武器装备概论',
        examTime: '2026-12-13 08:25~10:25',
        examRoom: 'I-206',
        seatNumber: '31',
      );
      const elective = ExamEntry(
        semester: '2026-2027-1',
        courseCode: 'HX000019',
        courseName: '武器装备概论',
        examTime: '2026-12-13 08:25~10:25',
        examRoom: 'I-206',
        seatNumber: '31',
      );
      expect(required.identityKey, isNot(elective.identityKey));
    });

    test('没有课程号时身份键保持旧格式', () {
      expect(
        baseExam().identityKey,
        '2026-2027秋学期|高等工程数学I|2026-12-13 08:25~10:25',
      );
    });

    test('恢复教务值清掉三个覆盖，备注保留', () {
      final edited = baseExam().copyWith(
        overrideExamTime: '2026-12-14 14:00~16:00',
        overrideExamRoom: 'I-301',
        note: '带计算器',
      );
      final restored = edited.copyWith(clearOverrides: true);
      expect(restored.isEdited, isFalse);
      expect(restored.note, '带计算器');
      expect(restored.displayExamRoom, 'I-206');
      expect(restored.displayExamTime, '2026-12-13 08:25~10:25');
    });

    test('备注不算与教务不一致', () {
      final exam = baseExam().copyWith(note: '带计算器');
      expect(exam.isEdited, isFalse);
      expect(exam.hasNote, isTrue);
      expect(exam.hasLocalContent, isTrue);
      expect(exam.divergentFields, isEmpty);
    });

    test('JSON 往返保留覆盖值与备注', () {
      final edited = baseExam().copyWith(
        overrideExamTime: '2026-12-14 14:00~16:00',
        overrideSeatNumber: '12',
        note: '考场改到二楼',
      );
      final restored = ExamEntry.fromJson(edited.toJson());
      expect(restored.overrideExamTime, '2026-12-14 14:00~16:00');
      expect(restored.overrideSeatNumber, '12');
      expect(restored.note, '考场改到二楼');
      expect(restored.examRoom, 'I-206');
    });

    test('没有本地内容时不写多余字段，旧存档兼容', () {
      final json = baseExam().toJson();
      expect(json.containsKey('overrideExamTime'), isFalse);
      expect(json.containsKey('overrideExamRoom'), isFalse);
      expect(json.containsKey('overrideSeatNumber'), isFalse);
      expect(json.containsKey('note'), isFalse);
      final restored = ExamEntry.fromJson(json);
      expect(restored.overrideExamTime, isNull);
      expect(restored.note, '');
    });

    test('星期跟随用户改后的时间', () {
      final exam = baseExam().copyWith(
        overrideExamTime: '2026-12-14 14:00~16:00',
      );
      expect(exam.weekdayLabel, '周一');
      expect(baseExam().weekdayLabel, '周日');
    });
  });
}
