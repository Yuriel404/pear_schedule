import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/clock_skew_notice.dart';

void main() {
  group('设备时间异常提示文案', () {
    test('说清差多少、影响什么、怎么修', () {
      final text = clockSkewNoticeText(const Duration(minutes: 12));
      expect(text, contains('设备时间比服务器慢 12 分钟'));
      expect(text, contains('公告的定时显示可能不准'));
      expect(text, contains('自动设置时间'));
      expect(text, contains('时区'));
    });

    test('设备快时方向相反', () {
      expect(
        clockSkewNoticeText(const Duration(hours: -2)),
        contains('设备时间比服务器快 2 小时'),
      );
    });

    test('文案里不出现实现词（用户只需要知道去哪儿改）', () {
      final text = clockSkewNoticeText(const Duration(minutes: 30));
      for (final word in ['CDN', 'Date', '校准', '服务器时间']) {
        expect(text, isNot(contains(word)), reason: word);
      }
    });
  });

  group('设置页警告卡', () {
    testWidgets('把偏差与处理建议都渲染出来', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ClockSkewWarningCard(offset: Duration(minutes: 42)),
          ),
        ),
      );

      expect(find.text('设备时间异常'), findsOneWidget);
      expect(
        find.textContaining('设备时间比服务器慢 42 分钟'),
        findsOneWidget,
      );
      expect(find.textContaining('自动设置时间'), findsOneWidget);
    });
  });
}
