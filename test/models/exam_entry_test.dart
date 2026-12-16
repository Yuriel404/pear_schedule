import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/exam_entry.dart';

ExamEntry exam(String time) => ExamEntry(
  semester: '2026-2027-1',
  courseCode: 'A001',
  courseName: '高等数学',
  examTime: time,
  examRoom: 'A101',
  seatNumber: '1',
);

void main() {
  group('考试是否已结束', () {
    test('结束时刻之前算未结束，到点之后算已考完', () {
      final entry = exam('2026-12-14 09:00~11:00');
      final beforeEnd = DateTime(2026, 12, 14, 10, 59);
      final atEnd = DateTime(2026, 12, 14, 11);

      expect(entry.isUpcoming(beforeEnd), isTrue);
      expect(entry.isPast(beforeEnd), isFalse);
      expect(entry.isUpcoming(atEnd), isFalse);
      expect(entry.isPast(atEnd), isTrue);
    });

    test('只有日期时按当天结束计算', () {
      final entry = exam('2026-12-14');
      expect(entry.isPast(DateTime(2026, 12, 14, 23, 59)), isFalse);
      expect(entry.isPast(DateTime(2026, 12, 15, 0, 0)), isTrue);
    });

    test('时间解析不出来时不当作已考完', () {
      final entry = exam('考试时间待定');
      expect(entry.isPast(DateTime(2030, 1, 1)), isFalse);
      expect(entry.isUpcoming(DateTime(2030, 1, 1)), isTrue);
    });
  });

  group('考试信息来源链接', () {
    test('通知原文与签到单地址能随考试存档往返', () {
      final entry = exam('2026-12-14 09:00~11:00').copyWith(
        noticeUrl: 'https://gs.njust.edu.cn/notice/1',
        sourceUrl: 'https://gs.njust.edu.cn/notice/1/checkin.xlsx',
      );
      final restored = ExamEntry.fromJson(entry.toJson());
      expect(restored.noticeUrl, 'https://gs.njust.edu.cn/notice/1');
      expect(
        restored.sourceUrl,
        'https://gs.njust.edu.cn/notice/1/checkin.xlsx',
      );
    });

    test('没有来源链接时不写多余字段，旧存档兼容', () {
      final json = exam('2026-12-14 09:00~11:00').toJson();
      expect(json.containsKey('noticeUrl'), isFalse);
      expect(json.containsKey('sourceUrl'), isFalse);
    });
  });
}
