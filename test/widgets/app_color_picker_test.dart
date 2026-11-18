import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/theme_preset_colors.dart';
import 'package:njust_schedule/widgets/app_color_picker.dart';

void main() {
  const initial = Color(0xFF9A8AE6);
  const initialHex = '#9A8AE6';

  Future<void> openPicker(
    WidgetTester tester, {
    Color color = initial,
    required Future<void> Function(Color? picked) onResult,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  final picked = await showAppColorPicker(
                    context,
                    initial: color,
                    title: '自定义主题色',
                  );
                  await onResult(picked);
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  test('预设色是合法不透明 ARGB，且互不重复', () {
    expect(themePresetColors.length, greaterThanOrEqualTo(8));
    final seen = <int>{};
    for (final preset in themePresetColors) {
      expect(preset.label.trim(), isNotEmpty);
      expect(preset.value, greaterThanOrEqualTo(0xFF000000));
      expect(preset.value, lessThanOrEqualTo(0xFFFFFFFF));
      expect(seen.add(preset.value), isTrue, reason: '${preset.label} 的色值重复');
    }
  });

  testWidgets('取消不返回颜色', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);
    expect(find.text('自定义主题色'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('app_color_picker_hex')))
          .controller
          ?.text,
      initialHex,
    );

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('未改动直接确认，返回初始颜色', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();
    expect(result, initial);
  });

  testWidgets('点击色相条改变颜色', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    final finder = find.byKey(const Key('app_color_picker_hue'));
    final size = tester.getSize(finder);
    final topLeft = tester.getTopLeft(finder);
    await tester.tapAt(topLeft + Offset(size.width * 0.5, size.height / 2));
    await tester.pumpAndSettle();

    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result, isNot(initial));
  });

  testWidgets('点击饱和度/明度面板改变颜色', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    final finder = find.byKey(const Key('app_color_picker_sv'));
    final size = tester.getSize(finder);
    final topLeft = tester.getTopLeft(finder);
    await tester.tapAt(topLeft + Offset(size.width * 0.15, size.height * 0.8));
    await tester.pumpAndSettle();

    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result, isNot(initial));
  });

  testWidgets('手动输入 HEX 直接生效', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    await tester.enterText(
      find.byKey(const Key('app_color_picker_hex')),
      '#00E5FF',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();

    expect(result, const Color(0xFF00E5FF));
  });

  testWidgets('输入三位缩写也能解析', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    await tester.enterText(
      find.byKey(const Key('app_color_picker_hex')),
      '#ABC',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();

    expect(result, const Color(0xFFAABBCC));
  });

  testWidgets('粘贴 8 位 ARGB 时丢掉 alpha', (tester) async {
    Color? result;
    await openPicker(tester, onResult: (picked) async => result = picked);

    await tester.enterText(
      find.byKey(const Key('app_color_picker_hex')),
      '#8012AB34',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用此颜色'));
    await tester.pumpAndSettle();

    // 只取后六位，结果是完全不透明的
    expect(result, const Color(0xFF12AB34));
  });

  testWidgets('拖色板后 HEX 输入框跟着更新', (tester) async {
    await openPicker(tester, onResult: (_) async {});
    final hexField = find.byKey(const Key('app_color_picker_hex'));
    final before = tester.widget<TextField>(hexField).controller?.text;

    final finder = find.byKey(const Key('app_color_picker_hue'));
    final size = tester.getSize(finder);
    final topLeft = tester.getTopLeft(finder);
    await tester.tapAt(topLeft + Offset(size.width * 0.5, size.height / 2));
    await tester.pumpAndSettle();

    final after = tester.widget<TextField>(hexField).controller?.text;
    expect(after, isNotNull);
    expect(after, isNot(before));
  });
}
