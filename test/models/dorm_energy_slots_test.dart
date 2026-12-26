import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/models/dorm_energy_slots.dart';

void main() {
  test('槽位 JSON 往返：只写有值的槽', () {
    const slots = DormEnergySlots(
      nanjing: DormEnergyCampusSlots(
        slot1: 'nanjing:0&南京理工大学|290&29舍 孝陵卫校区|008&第8层|8024&802客厅',
      ),
      jiangyin: DormEnergyCampusSlots(slot1: 'jiangyin:06601', slot2: 'jiangyin:06602'),
    );
    final restored = DormEnergySlots.fromJsonString(slots.encode());
    expect(restored.nanjing.slot1, slots.nanjing.slot1);
    expect(restored.nanjing.slot2, isNull);
    expect(restored.jiangyin.slot1, 'jiangyin:06601');
    expect(restored.jiangyin.slot2, 'jiangyin:06602');
    expect(DormEnergySlots.fromJsonString('not json').isEmpty, isTrue);
    expect(DormEnergySlots.fromJsonString('').isEmpty, isTrue);
  });

  test('withCampus 只改指定校区', () {
    const slots = DormEnergySlots(
      jiangyin: DormEnergyCampusSlots(slot1: 'jiangyin:06601'),
    );
    final next = slots.withCampus(
      DormEnergyCampus.nanjing,
      const DormEnergyCampusSlots(slot2: 'nanjing:key2'),
    );
    expect(next.nanjing.slot2, 'nanjing:key2');
    expect(next.jiangyin.slot1, 'jiangyin:06601');
  });

  test('copyWith 用回调支持清空槽位', () {
    const campus = DormEnergyCampusSlots(
      slot1: 'jiangyin:06601',
      slot2: 'jiangyin:06602',
    );
    final cleared = campus.copyWith(slot1: () => null);
    expect(cleared.slot1, isNull);
    expect(cleared.slot2, 'jiangyin:06602');
    final unchanged = campus.copyWith(slot2: () => 'jiangyin:06603');
    expect(unchanged.slot1, 'jiangyin:06601');
    expect(unchanged.slot2, 'jiangyin:06603');
  });
}
