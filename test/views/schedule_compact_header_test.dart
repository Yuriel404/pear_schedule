import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/schedule_page.dart';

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

Future<void> _pumpSchedule(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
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
      child: const MaterialApp(home: Scaffold(body: SchedulePage())),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('窄屏顶部信息条压到一行，不再占近一屏', (tester) async {
    await _pumpSchedule(tester, const Size(360, 800));

    final hero = find.byKey(const ValueKey('schedule-compact-hero'));
    expect(hero, findsOneWidget);
    expect(tester.getSize(hero).height, lessThanOrEqualTo(64));
  });

  testWidgets('未设置开学日期时，提示条与顶部信息条同宽', (tester) async {
    await _pumpSchedule(tester, const Size(360, 800));

    final hero = find.byKey(const ValueKey('schedule-compact-hero'));
    final button = find.widgetWithText(OutlinedButton, '设置开学日期');
    expect(hero, findsOneWidget);
    expect(button, findsOneWidget);

    final heroRect = tester.getRect(hero);
    final buttonRect = tester.getRect(button);
    expect(buttonRect.left, closeTo(heroRect.left, 0.6));
    expect(buttonRect.right, closeTo(heroRect.right, 0.6));
  });
}
