import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/ehall2_personal_data.dart';

void main() {
  group('Ehall2PersonalDataItem.extractCardWid', () {
    test('从转义 JSON（getPageView 实际返回形态）中提取 cardWid', () {
      const body =
          r'{\"code\":\"layout\",\"cards\":[{\"cardId\":\"'
          r'CUS_CARD_NEW_SCHEDULE\",\"cardWid\":\"11112222333344455\"},'
          r'{\"cardId\":\"CUS_CARD_NEW_PERSONALDATA\",\"cardName\":\"新个人数据\",'
          r'\"cardWid\":\"19322966323935542\",\"enabled\":true}]}';
      expect(Ehall2PersonalDataItem.extractCardWid(body), '19322966323935542');
    });

    test('从未转义 JSON 中提取 cardWid', () {
      const body =
          '{"cardId":"CUS_CARD_NEW_PERSONALDATA",'
          '"cardWid":"19322966323935542","enabled":true}';
      expect(Ehall2PersonalDataItem.extractCardWid(body), '19322966323935542');
    });

    test('cardId 在后、cardWid 在前的顺序也能提取', () {
      const body =
          r'{\"cardWid\":\"19322966323935542\",'
          r'\"cardId\":\"CUS_CARD_NEW_PERSONALDATA\"}';
      expect(Ehall2PersonalDataItem.extractCardWid(body), '19322966323935542');
    });

    test('响应里没有该卡片时返回 null', () {
      expect(Ehall2PersonalDataItem.extractCardWid('{"code":"ok"}'), isNull);
      expect(Ehall2PersonalDataItem.extractCardWid(''), isNull);
    });

    test('全响应都没有 cardWid 时返回 null（兜底不误报）', () {
      const body =
          r'{\"cardId\":\"CUS_CARD_NEW_PERSONALDATA\",\"enabled\":true}';
      expect(Ehall2PersonalDataItem.extractCardWid(body), isNull);
    });
  });

  group('Ehall2PersonalDataItem.fromDetailJson', () {
    test('解析一卡通明细', () {
      final item = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '1',
        'title': '校园一卡通',
        'mainInfo': '余额16.00元',
        'subInfo': '2026-09-16 00:00:10',
      });
      expect(item.wid, '1');
      expect(item.displayTitle, '一卡通');
      expect(item.mainInfo, '余额16.00元');
    });

    test('展示名使用本地固定文案并覆盖服务端 title', () {
      final item = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '2',
        'title': '网络计费',
        'mainInfo': '余额10.52元',
        'subInfo': '网络认证计费余额',
      });
      expect(item.displayTitle, '校园网');
    });

    test('字段缺失时按空串处理，未知 wid 回退服务端 title', () {
      final item = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '9',
        'title': '神秘卡片',
      });
      expect(item.mainInfo, '');
      expect(item.subInfo, '');
      expect(item.displayTitle, '神秘卡片');
    });

    test('邮箱未绑定：列表数据 mainInfo 为空，展示「未绑定」与引导文案', () {
      // ehall2 实际返回：未绑定邮箱时列表里 mainInfo 为空、needRetrieve=0。
      final item = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '4',
        'title': '邮箱',
        'mainInfo': '',
        'subInfo': '',
        'needRetrieve': '0',
      });
      expect(item.displayMainInfo, '未绑定');
      expect(item.displaySubInfo, '绑定后可显示未读邮件提醒');
    });

    test('邮箱已绑定：展示服务端回填的未读数，needRetrieve=0 不再查明细', () {
      final item = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '4',
        'title': '邮箱',
        'mainInfo': '未读：2封',
        'needRetrieve': '0',
      });
      expect(item.displayMainInfo, '未读：2封');
      expect(item.needRetrieve, '0');
    });

    test('isMailBound：extraInfo 有绑定地址才算已绑定', () {
      final bound = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '4',
        'title': '邮箱',
        'mainInfo': '未读：13封',
        'subInfo': 'kangxiang@njust.edu.cn',
        'extraInfo': 'kangxiang@njust.edu.cn',
        'needRetrieve': '1',
      });
      expect(bound.isMailBound, isTrue);

      final unbound = Ehall2PersonalDataItem.fromDetailJson({
        'wid': '4',
        'title': '邮箱',
        'extraInfo': '',
      });
      expect(unbound.isMailBound, isFalse);
    });

    test('toJson 可完整往返缓存字段', () {
      const source = Ehall2PersonalDataItem(
        wid: '4',
        title: '邮箱',
        mainInfo: '未读：13封',
        subInfo: 'kangxiang@njust.edu.cn',
        needRetrieve: '1',
        extraInfo: 'kangxiang@njust.edu.cn',
      );

      final restored = Ehall2PersonalDataItem.fromDetailJson(source.toJson());

      expect(restored.wid, source.wid);
      expect(restored.title, source.title);
      expect(restored.mainInfo, source.mainInfo);
      expect(restored.subInfo, source.subInfo);
      expect(restored.needRetrieve, source.needRetrieve);
      expect(restored.extraInfo, source.extraInfo);
    });
  });
}
