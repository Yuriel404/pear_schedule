import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/lost_found_publish_page.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  Size? size,
  double textScale = 1,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  final dependencies = AppDependencies(
    storage: _MemoryStorage(),
    agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
  );
  addTearDown(dependencies.dispose);
  await dependencies.settingsRepository.restore();
  await dependencies.agenda.ready;
  await tester.pumpWidget(
    AppScope(
      dependencies: dependencies,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const LostFoundPublishPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  // 设置恢复会排一个 2 秒的「今日小组件」同步定时器；测试结束前让它走完。
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('失物/招领改成自明的第一人称选择卡，不再有解释文字', (tester) async {
    await _pump(tester);

    expect(find.text('我丢了东西'), findsOneWidget);
    expect(find.text('我捡到了东西'), findsOneWidget);
    expect(find.text('发布失物'), findsOneWidget);
    expect(find.text('发布招领'), findsOneWidget);
    expect(find.textContaining('失物：您自己丢了东西'), findsNothing);
    expect(find.textContaining('招领：您捡到了别人的东西'), findsNothing);

    await tester.tap(find.text('我捡到了东西'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 320 + 200% 字号下两张类型卡不溢出', (tester) async {
    await _pump(tester, size: const Size(320, 720), textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text('发布失物'), findsOneWidget);
  });
}
