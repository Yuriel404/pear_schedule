import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/widgets/dorm_energy_remember_dialog.dart';

void main() {
  testWidgets('离开时询问是否添加到个人页面，添加返回 true', (tester) async {
    var result = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result = await askRememberDormEnergy(
                    context,
                    memo: const DormEnergyMemo(
                      campus: DormEnergyCampus.jiangyin,
                      roomLabel: '10舍103',
                      balance: 80.91,
                    ),
                  );
                },
                child: const Text('离开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('离开'));
    await tester.pumpAndSettle();
    expect(find.text('添加到个人页面？'), findsOneWidget);
    expect(find.textContaining('10舍103'), findsOneWidget);

    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('选择暂不返回 false', (tester) async {
    var result = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result = await askRememberDormEnergy(
                    context,
                    memo: const DormEnergyMemo(
                      campus: DormEnergyCampus.nanjing,
                      roomLabel: '27舍1307-C',
                      balance: 447.12,
                    ),
                  );
                },
                child: const Text('离开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('离开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂不'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
