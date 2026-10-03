import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/schedule_row_height_mode.dart';

void main() {
  group('ScheduleRowHeightMode.fromStorage', () {
    test('三种模式都能从存档值还原', () {
      expect(
        ScheduleRowHeightMode.fromStorage('adaptive'),
        ScheduleRowHeightMode.adaptive,
      );
      expect(
        ScheduleRowHeightMode.fromStorage('custom'),
        ScheduleRowHeightMode.custom,
      );
      expect(
        ScheduleRowHeightMode.fromStorage('even'),
        ScheduleRowHeightMode.even,
      );
    });

    test('未知 / 空值回落到自适应（老存档升级时不会变成奇怪的模式）', () {
      expect(
        ScheduleRowHeightMode.fromStorage(null),
        ScheduleRowHeightMode.adaptive,
      );
      expect(
        ScheduleRowHeightMode.fromStorage(''),
        ScheduleRowHeightMode.adaptive,
      );
      expect(
        ScheduleRowHeightMode.fromStorage('uniform'),
        ScheduleRowHeightMode.adaptive,
      );
    });

    test('存档值与枚举名一一对应（写入后能读回同一个模式）', () {
      for (final mode in ScheduleRowHeightMode.values) {
        expect(ScheduleRowHeightMode.fromStorage(mode.storageValue), mode);
      }
    });
  });

  group('文案', () {
    test('每个模式都有标签与说明', () {
      for (final mode in ScheduleRowHeightMode.values) {
        expect(mode.label, isNotEmpty);
        expect(mode.description, isNotEmpty);
      }
    });

    test('均分的说明点明「任何情况都不拉长」', () {
      expect(ScheduleRowHeightMode.even.label, '均分');
      expect(ScheduleRowHeightMode.even.description, contains('不拉长'));
    });
  });
}
