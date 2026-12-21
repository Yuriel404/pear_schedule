import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';

void main() {
  test('南京摘要按剩余电量展示，江阴按余额展示', () {
    const nanjing = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307-C',
      balance: 447.12,
    );
    const jiangyin = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '10舍103',
      balance: 80.91,
    );

    expect(nanjing.summary, '27舍1307-C 余额 447.12 度');
    expect(jiangyin.summary, '10舍103 余额 80.91 元');
  });

  test('接口没给数值时仍可记住房间，摘要显示 --', () {
    const memo = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307-C',
      balance: null,
    );
    expect(memo.summary, '27舍1307-C 余额 -- 度');
  });

  test('摘要 JSON 可往返，坏数据按未记住处理', () {
    const memo = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '10舍103',
      balance: 80.91,
    );
    final restored = DormEnergyMemo.fromJsonString(
      '{"campus":"jiangyin","room":"10舍103","balance":80.91}',
    );
    expect(restored?.campus, DormEnergyCampus.jiangyin);
    expect(restored?.summary, '10舍103 余额 80.91 元');
    expect(memo.toJson()['campus'], 'jiangyin');

    expect(DormEnergyMemo.fromJsonString('not json'), isNull);
    expect(DormEnergyMemo.fromJsonString('{"campus":"x","room":"1"}'), isNull);
    expect(DormEnergyMemo.fromJsonString('{"campus":"jiangyin"}'), isNull);
  });

  test('房间标签转换成一卡通/江阴的短名', () {
    expect(
      DormEnergyCampus.nanjingRoomLabel(
        buildingLabel: '27舍 孝陵卫校区',
        roomLabel: '1307-C房间',
      ),
      '27舍1307-C',
    );
    expect(DormEnergyCampus.jiangyinRoomLabel('10-103'), '10舍103');
    expect(DormEnergyCampus.jiangyinRoomLabel('教师公寓01103'), '教师公寓01103');
  });

  test('默认校区：只绑定一个校区时直达，两边都有或都没有时交给选择页', () {
    expect(
      resolveDefaultDormEnergyCampus(nanjingKnown: true, jiangyinBound: false),
      DormEnergyCampus.nanjing,
    );
    expect(
      resolveDefaultDormEnergyCampus(nanjingKnown: false, jiangyinBound: true),
      DormEnergyCampus.jiangyin,
    );
    expect(
      resolveDefaultDormEnergyCampus(nanjingKnown: true, jiangyinBound: true),
      isNull,
    );
    expect(
      resolveDefaultDormEnergyCampus(nanjingKnown: false, jiangyinBound: false),
      isNull,
    );
  });
}
