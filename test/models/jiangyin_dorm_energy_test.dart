import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/models/jiangyin_dorm_energy.dart';

void main() {
  group('学生宿舍房号', () {
    test('拼接时楼栋补到 2 位、宿舍号补到 3 位', () {
      expect(joinStudentRoomNo('10', '103'), '10103');
      expect(joinStudentRoomNo('6', '3'), '06003');
      expect(joinStudentRoomNo('6', '103'), '06103');
      expect(joinStudentRoomNo(' 10 ', ' 103 '), '10103');
    });

    test('一段有值就算够用，超长不算', () {
      expect(isStudentRoomComplete('10', '103'), isTrue);
      expect(isStudentRoomComplete('6', '3'), isTrue);
      expect(isStudentRoomComplete('', '103'), isFalse);
      expect(isStudentRoomComplete('10', ''), isFalse);
      expect(isStudentRoomComplete('123', '103'), isFalse);
      expect(isStudentRoomComplete('10', '1234'), isFalse);
    });

    test('粘贴时按数字拆分，容忍分隔符', () {
      for (final raw in ['10103', '10-103', '10 103', '10栋103室', ' 10103 ']) {
        final parts = splitStudentRoomNo(raw);
        expect(parts, isNotNull, reason: raw);
        expect(parts!.building, '10', reason: raw);
        expect(parts.dorm, '103', reason: raw);
      }
    });

    test('位数不对时不猜', () {
      expect(splitStudentRoomNo('1010'), isNull);
      expect(splitStudentRoomNo('101033'), isNull);
      expect(splitStudentRoomNo('abc'), isNull);
    });
  });

  group('教师公寓与青年公寓', () {
    test('教师公寓：楼栋名称 + 补零楼栋号 + 3 至 4 位宿舍号', () {
      expect(joinTeacherRoomNo('教师公寓', '1', '103'), '教师公寓01103');
      expect(joinTeacherRoomNo('教师公寓', '01', '103'), '教师公寓01103');
      expect(joinTeacherRoomNo(' 教师公寓 ', '1', '1034'), '教师公寓011034');
    });

    test('教师公寓完整性：名称非空、楼栋 1 至 2 位、宿舍号 3 至 4 位', () {
      expect(isTeacherRoomComplete('教师公寓', '1', '103'), isTrue);
      expect(isTeacherRoomComplete('教师公寓', '01', '1034'), isTrue);
      expect(isTeacherRoomComplete('', '1', '103'), isFalse);
      expect(isTeacherRoomComplete('教师公寓', '', '103'), isFalse);
      expect(isTeacherRoomComplete('教师公寓', '123', '103'), isFalse);
      expect(isTeacherRoomComplete('教师公寓', '1', '10'), isFalse);
      expect(isTeacherRoomComplete('教师公寓', '1', '10345'), isFalse);
    });

    test('青年公寓：楼栋名称 + 4 位宿舍号，字母统一大写', () {
      expect(joinYouthRoomNo('诚意楼', 'a102'), '诚意楼A102');
      expect(joinYouthRoomNo(' 诚意楼 ', 'A102'), '诚意楼A102');
      expect(isYouthRoomComplete('诚意楼', 'A102'), isTrue);
      expect(isYouthRoomComplete('诚意楼', '102'), isFalse);
      expect(isYouthRoomComplete('诚意楼', 'A1023'), isFalse);
      expect(isYouthRoomComplete('', 'A102'), isFalse);
    });
  });

  group('格式化', () {
    test('金额两位小数，负数用减号', () {
      expect(formatYuan(135.15), '135.15');
      expect(formatYuan(0), '0.00');
      expect(formatYuan(-172), '−172.00');
    });

    test('用电量去掉多余的 0', () {
      expect(formatKwh(0), '0');
      expect(formatKwh(4.53), '4.53');
      expect(formatKwh(23.3), '23.3');
      expect(formatKwh(6), '6');
    });
  });

  group('JiangyinRoom', () {
    test('解析房间列表第一项', () {
      final room = JiangyinRoom.fromHomeJson({
        'roomList': [
          {
            'roomNo': '10-103',
            'balance': 135.15,
            'yestodayPowerUse': 3.5,
            'statusName': '正常',
            'openOrClose': '合闸',
            'online': true,
            'meterSN': '825051501176',
            'ownerDtsId': '2025082718534717504731570982913',
          },
        ],
      }, '10103');
      expect(room, isNotNull);
      expect(room!.roomNo, '10-103');
      expect(room.account, '10103');
      expect(room.balance, 135.15);
      expect(room.yesterdayKwh, 3.5);
      expect(room.status, 0);
      expect(room.hasWarning, isFalse);
      expect(room.meterOnline, isTrue);
      expect(room.ownerDtsId, '2025082718534717504731570982913');
    });

    test('状态由原站给出：80.91 元也算余额不足', () {
      // 实测 01-101：余额 80.91 元，原站仍返回 status=1、statusName=余额不足。
      // 本应用不按金额重算，避免与原站口径打架。
      final room = JiangyinRoom.fromHomeJson({
        'roomList': [
          {
            'roomNo': '01-101',
            'balance': 80.91,
            'status': 1,
            'statusName': '余额不足',
            'openOrClose': '合闸',
          },
        ],
      }, '01101');
      expect(room!.balance, 80.91);
      expect(room.status, 1);
      expect(room.statusName, '余额不足');
      expect(room.switchState, '合闸');
      expect(room.hasWarning, isTrue);
    });

    test('空房间列表返回 null', () {
      expect(JiangyinRoom.fromHomeJson({'roomList': []}, '10103'), isNull);
      expect(JiangyinRoom.fromHomeJson(const {}, '10103'), isNull);
    });
  });

  group('江阴多房号', () {
    test('同楼不同房号拼成独立登录号，显示成 06舍601 这类短名', () {
      expect(joinStudentRoomNo('06', '601'), '06601');
      expect(joinStudentRoomNo('06', '602'), '06602');
      expect(joinStudentRoomNo('06', '603'), '06603');
      expect(DormEnergyCampus.jiangyinRoomLabel('06-601'), '06舍601');
      expect(DormEnergyCampus.jiangyinRoomLabel('06-603'), '06舍603');
    });

    test('同楼多间按房号并存，各自 key 为登录宿舍号', () {
      const lists = [
        DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '06舍601',
          balance: 285.05,
          key: '06601',
        ),
        DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '06舍602',
          balance: 65.28,
          key: '06602',
        ),
        DormEnergyMemo(
          campus: DormEnergyCampus.jiangyin,
          roomLabel: '06舍603',
          balance: 81.76,
          key: '06603',
        ),
      ];
      final restored = DormEnergyMemo.listFromJsonString(
        DormEnergyMemo.encodeList(lists),
      )!;
      expect(restored.length, 3);
      expect(restored.map((m) => m.storageIdentity).toSet().length, 3);
      expect(restored[0].storageIdentity, 'jiangyin:06601');
      expect(restored[2].roomLabel, '06舍603');
    });
  });

  group('JiangyinEnergySeries', () {
    test('解析用能点与合计', () {
      final series = JiangyinEnergySeries.fromJson({
        'roomNo': '10-103',
        'energyDate': '2026年11月',
        'totalPower': 108.74,
        'energyList': [
          {'time': '01', 'powerUse': 6.31},
          {'time': '02', 'powerUse': 4.21},
        ],
      });
      expect(series.title, '2026年11月');
      expect(series.total, 108.74);
      expect(series.points.length, 2);
      expect(series.points.first.label, '01');
      expect(series.points.first.kwh, 6.31);
      expect(series.isEmpty, isFalse);
    });

    test('纵轴上限上浮 10%，全零时不为 0', () {
      final series = JiangyinEnergySeries.fromJson({
        'energyList': [
          {'time': '01', 'powerUse': 10},
          {'time': '02', 'powerUse': 20},
        ],
      });
      expect(series.axisMax, closeTo(22, 0.001));

      final empty = JiangyinEnergySeries.fromJson(const {'energyList': []});
      expect(empty.axisMax, 1);
      expect(empty.isEmpty, isTrue);
    });
  });

  group('JiangyinSaleRecord', () {
    test('退补记录保留负号', () {
      final record = JiangyinSaleRecord.fromJson({
        'orderType': 1,
        'orderTime': '2026-08-17 12:46:08',
        'money': -172,
        'buyType': '电费退补',
        'remark': '',
      });
      expect(record, isNotNull);
      expect(record!.money, -172);
      expect(record.channel, '电费退补');
      expect(formatYuan(record.money), '−172.00');
    });

    test('没有时间的行跳过', () {
      expect(JiangyinSaleRecord.fromJson({'money': 100}), isNull);
    });
  });
}
