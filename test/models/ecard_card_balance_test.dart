import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/ecard_card_balance.dart';

void main() {
  group('EcardCardBalance.fromResponse', () {
    test('卡账户余额取 db_balance + unsettle_amount，电子账户取 elec_accamt', () {
      final balance = EcardCardBalance.fromResponse({
        'code': 200,
        'data': {
          'retcode': '0',
          'card': [
            {
              'acc_status': 0,
              'db_balance': 0,
              'unsettle_amount': 0,
              'elec_accamt': 890,
              'cert': '320000000000000000',
              'phone': '13800000000',
            },
          ],
        },
      });

      expect(balance, isNotNull);
      expect(balance!.cardAccountCents, 0);
      expect(balance.electronicAccountCents, 890);
      expect(balance.totalCents, 890);
      expect(balance.totalText, '8.90');
      expect(balance.displayText, '余额8.90元');
    });

    test('未结算金额计入卡账户余额', () {
      final balance = EcardCardBalance.fromResponse({
        'data': {
          'card': [
            {
              'acc_status': 0,
              'db_balance': 120,
              'unsettle_amount': 30,
              'elec_accamt': 400,
            },
          ],
        },
      });

      expect(balance, isNotNull);
      expect(balance!.cardAccountCents, 150);
      expect(balance.electronicAccountCents, 400);
      expect(balance.displayText, '余额5.50元');
    });

    test('跳过非可用卡，取第一张 acc_status 为 0 的卡', () {
      final balance = EcardCardBalance.fromResponse({
        'data': {
          'card': [
            {
              'acc_status': 1,
              'db_balance': 9999,
              'unsettle_amount': 9999,
              'elec_accamt': 9999,
            },
            {
              'acc_status': 0,
              'db_balance': 200,
              'unsettle_amount': 0,
              'elec_accamt': 0,
            },
          ],
        },
      });

      expect(balance, isNotNull);
      expect(balance!.displayText, '余额2.00元');
    });

    test('字段为数字字符串时也能解析，缺失字段按 0 处理', () {
      final balance = EcardCardBalance.fromResponse({
        'data': {
          'card': [
            {'acc_status': '0', 'db_balance': '105', 'elec_accamt': '5'},
          ],
        },
      });

      expect(balance, isNotNull);
      expect(balance!.displayText, '余额1.10元');
    });

    test('没有可用卡或结构缺失时返回 null', () {
      expect(EcardCardBalance.fromResponse({'code': 200}), isNull);
      expect(
        EcardCardBalance.fromResponse({
          'data': {
            'card': [
              {'acc_status': 2, 'db_balance': 100},
            ],
          },
        }),
        isNull,
      );
      expect(
        EcardCardBalance.fromResponse({
          'data': {'card': 'not-a-list'},
        }),
        isNull,
      );
    });
  });
}
