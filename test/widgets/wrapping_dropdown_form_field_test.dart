import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/wrapping_dropdown_form_field.dart';

void main() {
  testWidgets('长单位名称在窄屏下拉框中可以折行且不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const longName = '计算机科学与工程学院智能科学与技术系联合培养办公室';
    String? selected = 'unit';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              child: StatefulBuilder(
                builder: (context, setState) =>
                    WrappingDropdownFormField<String>(
                      label: '被提问单位',
                      value: selected,
                      decoration: const InputDecoration(
                        labelText: '被提问单位',
                        border: OutlineInputBorder(),
                      ),
                      options: const [
                        (value: 'unit', label: longName),
                        (value: 'office', label: '教务处'),
                      ],
                      onChanged: (value) => setState(() => selected = value),
                    ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(longName), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('教务处').last);
    await tester.pumpAndSettle();
    expect(selected, 'office');
    expect(tester.takeException(), isNull);
  });
}
