import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/image_preview_dialog.dart';
import 'package:photo_view/photo_view.dart';

void main() {
  // 1×1 透明 PNG：只验证预览壳与手势组件，不依赖任何网络。
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAFgwJ/lK3r9wAAAABJRU5ErkJggg==',
  );

  testWidgets('图片预览提供缩放拖动组件与保存、关闭入口', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showImagePreview(context, bytes: bytes, title: '测试图片'),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('测试图片'), findsOneWidget);
    expect(find.byType(PhotoView), findsOneWidget);
    expect(find.byTooltip('保存到相册'), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PhotoView), findsNothing);
  });
}
