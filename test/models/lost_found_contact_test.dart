import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/lost_found_item.dart';

LostFoundDetail _detail({required String phone, String type = 'LXFS_WX'}) {
  return LostFoundDetail(
    wid: 'wid-1',
    title: '钟山校区捡到校园卡',
    description: '在二食堂捡到',
    publishedAt: '2026-11-19 10:00:00',
    categoryLabel: '一卡通',
    contactName: '康翔',
    contactPhone: phone,
    contactTypeLabel: type == 'LXFS_WX' ? '微信' : '手机',
    pickupPlace: '线下联系自取',
    categoryCode: 'WP_YKT',
    contactTypeCode: type,
  );
}

void main() {
  group('stripPhoneCountryPrefix', () {
    test('剥掉手机号上的 86- 前缀', () {
      expect(stripPhoneCountryPrefix('86-15066168658'), '15066168658');
    });

    test('剥掉 +86- 写法', () {
      expect(stripPhoneCountryPrefix('+86-13800000000'), '13800000000');
    });

    test('微信 / QQ 号原样保留', () {
      expect(stripPhoneCountryPrefix('kangxiang_96'), 'kangxiang_96');
      expect(stripPhoneCountryPrefix('1281234567'), '1281234567');
    });

    test('无连字符的 86 开头串不当国家码处理', () {
      // 8613800000000 也可能是个以 86 开头的 QQ 号，不做猜测。
      expect(stripPhoneCountryPrefix('8613800000000'), '8613800000000');
    });

    test('首尾空白一并去掉', () {
      expect(stripPhoneCountryPrefix(' 86-15066168658 '), '15066168658');
      expect(stripPhoneCountryPrefix(' 1281234567 '), '1281234567');
    });

    test('空串不变', () {
      expect(stripPhoneCountryPrefix(''), '');
    });

    test('只剥开头，前面出现 86- 不受影响', () {
      expect(stripPhoneCountryPrefix('wx86-abc'), 'wx86-abc');
    });

    test('86- 出现在结尾 / 中间一律不动', () {
      // 有人填的 QQ 号本身就可能带着「86-」字样，只有开头才算国家码。
      expect(stripPhoneCountryPrefix('1234586-'), '1234586-');
      expect(stripPhoneCountryPrefix('12386-45678'), '12386-45678');
    });
  });

  group('LostFoundDetail.displayContactPhone', () {
    test('手机号展示时去掉 86- 前缀', () {
      expect(
        _detail(phone: '86-15066168658', type: 'LXFS_SJ').displayContactPhone,
        '15066168658',
      );
    });

    test('微信联系方式即使被存成 86- 开头也只显示净号', () {
      expect(
        _detail(phone: '86-kangxiang_96').displayContactPhone,
        'kangxiang_96',
      );
    });

    test('详情解析出的原值仍保留前缀，供重新发布回传', () {
      final detail = LostFoundDetail.fromJson({
        'WID': 'wid-1',
        'BT': '钟山校区捡到校园卡',
        'WPMS': '在二食堂捡到',
        'FBSJ': '2026-11-19 10:00:00.5',
        'WPLX_DISPLAY': '一卡通',
        'LXRXM': '康翔',
        'LXFS': '86-15066168658',
        'LXFSLX_DISPLAY': '手机',
        'LQDD': '线下联系自取',
        'WPLX': 'WP_YKT',
        'LXFSLX': 'LXFS_SJ',
        'ZT': 'ON',
        'DJRGH': '922110800724',
      });
      expect(detail.contactPhone, '86-15066168658');
      expect(detail.displayContactPhone, '15066168658');
    });
  });
}
