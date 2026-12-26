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

  test('列表 JSON 往返：多间宿舍且 key 保留，旧版单条对象也能读', () {
    const list = [
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307-C',
        balance: 447.12,
        key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307客厅',
        balance: 40.54,
        key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅',
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: '10舍103',
        balance: 80.91,
        key: '10103',
      ),
    ];
    final restored = DormEnergyMemo.listFromJsonString(
      DormEnergyMemo.encodeList(list),
    )!;
    expect(restored.length, 3);
    expect(restored[0].balance, 447.12);
    expect(restored[1].roomLabel, '27舍1307客厅');
    expect(restored[2].inlineSummary, '10舍103 80.91 元');

    final legacy = DormEnergyMemo.listFromJsonString(
      '{"campus":"jiangyin","room":"10舍103","balance":80.91}',
    )!;
    expect(legacy.single.roomLabel, '10舍103');
    expect(DormEnergyMemo.listFromJsonString('not json'), isNull);
    expect(DormEnergyMemo.listFromJsonString('[]'), isNull);
  });

  test('upsert 按 storageIdentity 合并：同房间更新余额，不同房间追加', () {
    const c = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307-C',
      balance: 447.12,
      key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
    );
    const living = DormEnergyMemo(
      campus: DormEnergyCampus.nanjing,
      roomLabel: '27舍1307客厅',
      balance: 40.54,
      key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅',
    );
    final two = DormEnergyMemo.upsert(const [c], living);
    expect(two.length, 2);
    final refreshed = DormEnergyMemo.upsert(two, c.copyWith(balance: 500));
    expect(refreshed.length, 2);
    expect(refreshed.first.balance, 500);
    expect(refreshed[1].roomLabel, '27舍1307客厅');
  });

  test('列表读取与 dedupe 按房间名合并旧无 key 条目', () {
    const raw =
        '[{"campus":"nanjing","room":"29舍802客厅","balance":113.14},'
        '{"campus":"nanjing","room":"29舍802客厅","balance":112.71,"key":"0&南京理工大学|290&29舍 孝陵卫校区|008&第8层|8024&802客厅"},'
        '{"campus":"nanjing","room":"29舍802-C","balance":82.9,"key":"0&南京理工大学|290&29舍 孝陵卫校区|008&第8层|8023&802-C房间"}]';
    final list = DormEnergyMemo.listFromJsonString(raw)!;
    expect(list.length, 2);
    expect(list[0].key, contains('8024'));
    expect(list[0].balance, 112.71);

    final merged = DormEnergyMemo.dedupe(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '29舍802客厅',
        balance: 113.14,
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '29舍802客厅',
        balance: 112.71,
        key: '0&南京理工大学|290&29舍 孝陵卫校区|008&第8层|8024&802客厅',
      ),
    ]);
    expect(merged.length, 1);
    expect(merged.single.key, contains('8024'));
  });

  test('effectiveForPersonal：没选过时默认前两间，选过按选择（可为空）', () {
    const a = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍601',
      balance: 285.0,
      key: '06601',
    );
    const b = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍602',
      balance: 65.28,
      key: '06602',
    );
    const c = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍603',
      balance: 81.76,
      key: '06603',
    );
    expect(
      DormEnergyMemo.effectiveForPersonal(const [a, b, c], const [])
          .map((m) => m.roomLabel),
      ['06舍601', '06舍602'],
    );
    expect(
      DormEnergyMemo.effectiveForPersonal(
        const [a, b, c],
        const ['jiangyin:06603'],
      ).map((m) => m.roomLabel),
      ['06舍603'],
    );
    // 选过但都已被删掉：回退到前两间，个人页不空白。
    expect(
      DormEnergyMemo.effectiveForPersonal(
        const [a, b],
        const ['jiangyin:gone'],
      ).map((m) => m.roomLabel),
      ['06舍601', '06舍602'],
    );
  });
  test('南京四级 key 可还原成 DormRoom', () {
    final room = DormEnergyMemo.nanjingRoomFromKey(
      '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
    )!;
    expect(room.roomLabel, '1307-C房间');
    expect(DormEnergyMemo.nanjingRoomFromKey('bad'), isNull);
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

  test('selectedForPersonal 按 picks 顺序最多取两间，找不到与重复跳过', () {
    const a = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍601',
      balance: 285.0,
      key: '06601',
    );
    const b = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍602',
      balance: 65.28,
      key: '06602',
    );
    const c = DormEnergyMemo(
      campus: DormEnergyCampus.jiangyin,
      roomLabel: '06舍603',
      balance: 81.76,
      key: '06603',
    );
    final picked = DormEnergyMemo.selectedForPersonal(
      const [a, b, c],
      const ['jiangyin:06603', 'jiangyin:06601', 'jiangyin:06602'],
    );
    expect(picked.map((m) => m.roomLabel), ['06舍603', '06舍601']);

    expect(
      DormEnergyMemo.selectedForPersonal(const [a, b], const []),
      isEmpty,
    );
    expect(
      DormEnergyMemo.selectedForPersonal(
        const [a, b],
        const ['jiangyin:06601', 'jiangyin:06601', 'jiangyin:unknown'],
      ).map((m) => m.roomLabel),
      ['06舍601'],
    );
  });
}
