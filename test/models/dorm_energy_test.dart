import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/dorm_energy.dart';

void main() {
  group('DormNode', () {
    test('从 value 里取展示名', () {
      const node = DormNode(name: '27舍 孝陵卫校区', value: '270&27舍 孝陵卫校区');
      expect(node.label, '27舍 孝陵卫校区');
    });

    test('没有 & 时原样返回', () {
      const node = DormNode(name: '第13层', value: '第13层');
      expect(node.label, '第13层');
    });

    test('value 为空时视为无效节点', () {
      expect(DormNode.fromJson({'name': 'x', 'value': ''}), isNull);
      expect(DormNode.fromJson(null), isNull);
    });

    test('name 缺失时用 value 兜底', () {
      final node = DormNode.fromJson({'value': '270&27舍'});
      expect(node, isNotNull);
      expect(node!.name, '270&27舍');
      expect(node.label, '27舍');
    });
  });

  group('DormRoom.scene', () {
    const scene =
        'campus:0&南京理工大学#南京理工大学;'
        'building:270&27舍 孝陵卫校区#27舍 孝陵卫校区;'
        'floor:013&第13层#第13层;'
        'room:3173&1307-C房间#1307-C房间';

    test('解析服务端 sceneinfo', () {
      final room = DormRoom.fromScene(scene);
      expect(room, isNotNull);
      expect(room!.campus, '0&南京理工大学');
      expect(room.building, '270&27舍 孝陵卫校区');
      expect(room.floor, '013&第13层');
      expect(room.room, '3173&1307-C房间');
      expect(room.isValid, isTrue);
    });

    test('展示名去掉编码前缀', () {
      final room = DormRoom.fromScene(scene)!;
      expect(room.title, '1307-C房间');
      expect(room.address, '孝陵卫校区 27舍 第13层');
      expect(room.location, '孝陵卫校区 27舍 第13层 1307-C房间');
      expect(room.roomLabel, '1307-C房间');
    });

    test('套间后缀', () {
      expect(DormRoom.fromScene(scene)!.suiteSuffix, 'C房间');
    });

    test('提不出套间后缀时为空串', () {
      const plain = DormRoom(
        campus: '0&南京理工大学',
        building: '010&1舍',
        floor: '001&第1层',
        room: '0101&101',
      );
      expect(plain.suiteSuffix, isEmpty);
    });

    test('缺失任意一级都判无效', () {
      expect(DormRoom.fromScene(''), isNull);
      expect(DormRoom.fromScene(null), isNull);
      expect(
        DormRoom.fromScene('campus:0&南京#南京;building:270&27舍#27舍'),
        isNull,
      );
    });

    test('scene 往返', () {
      final room = DormRoom.fromScene(scene)!;
      final rebuilt = DormRoom.fromScene(room.toScene());
      expect(rebuilt, isNotNull);
      expect(rebuilt!.campus, room.campus);
      expect(rebuilt.building, room.building);
      expect(rebuilt.floor, room.floor);
      expect(rebuilt.room, room.room);
    });

    test('生成 scene 的格式与前端一致', () {
      const room = DormRoom(
        campus: '0&南京理工大学',
        building: '270&27舍 孝陵卫校区',
        floor: '013&第13层',
        room: '3173&1307-C房间',
      );
      expect(room.toScene(), scene);
    });
  });

  group('DormReading', () {
    const room = DormRoom(
      campus: '0&南京理工大学',
      building: '270&27舍 孝陵卫校区',
      floor: '013&第13层',
      room: '3173&1307-C房间',
    );

    test('解析正常读数', () {
      final reading = DormReading.fromIecResponse({
        'code': 200,
        'map': {
          'showData': {'信息': '当前房间剩余电量为447.12度,抄表时间2026-11-24 14:10:44'},
        },
      }, room);
      expect(reading.balanceKwh, 447.12);
      expect(reading.readAt, '2026-11-24 14:10:44');
      expect(reading.rawText, contains('447.12'));
    });

    test('负余额也能解析', () {
      final reading = DormReading.fromIecResponse({
        'map': {
          'showData': {'信息': '当前房间剩余电量为-3.5度,抄表时间2026-11-24 14:10:44'},
        },
      }, room);
      expect(reading.balanceKwh, -3.5);
    });

    test('文案异常时不抛异常，只留原文', () {
      final reading = DormReading.fromIecResponse({
        'map': {
          'showData': {'信息': '该房间未绑定电表'},
        },
      }, room);
      expect(reading.balanceKwh, isNull);
      expect(reading.readAt, isEmpty);
      expect(reading.rawText, '该房间未绑定电表');
    });

    test('缺少 map 时不抛异常', () {
      final reading = DormReading.fromIecResponse({'code': 200}, room);
      expect(reading.balanceKwh, isNull);
      expect(reading.rawText, isEmpty);
    });
  });
}
