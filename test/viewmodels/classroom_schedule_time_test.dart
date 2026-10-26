import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/viewmodels/classroom_schedule_view_model.dart';

/// 「现在」视角依赖的大节时间判断。
///
/// 课间、夜间不能被算成「正在上课」，否则用户会在空教室里看到“上课中”。
void main() {
  group('当前节次组', () {
    test('第 1-3 节区间内命中第 0 组', () {
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 8, 30)), 0);
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 10, 25)), 0);
    });

    test('第 1 节与第 2 节之间的课间不算上课', () {
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 8, 47)), isNull);
    });

    test('第 4-5 节区间命中第 1 组，午休命中「中午」', () {
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 11, 0)), 1);
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 12, 40)), 5);
    });

    test('下午与晚上分别命中第 2、3、4 组', () {
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 14, 30)), 2);
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 16, 0)), 3);
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 19, 30)), 4);
    });

    test('清晨与深夜不在任何教学时段', () {
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 7, 30)), isNull);
      expect(classroomSectionSlotAt(DateTime(2026, 10, 26, 22, 0)), isNull);
    });
  });
}
