import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/widgets/schedule_agenda_tray.dart';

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

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

void main() {
  testWidgets('课表托盘展示本周待办、日程、逾期与未安排，并可展开操作', (tester) async {
    tester.view.physicalSize = const Size(360, 800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.agenda.ready;
    final agenda = dependencies.agenda;
    final today = agenda.today;
    final weekStart = _addDays(today, -(today.weekday - 1));

    final weekTodo = agenda.draftTodo(date: today).copyWith(title: '本周作业');
    final doneTodo = agenda
        .draftTodo(date: today)
        .copyWith(title: '已完成作业', done: true);
    final weekEvent = agenda
        .draftEvent(date: _addDays(today, 1), startMinute: 10 * 60)
        .copyWith(title: '小组讨论');
    final overdue = agenda
        .draftTodo(date: _addDays(today, -1))
        .copyWith(title: '补交作业');
    final unscheduled = agenda.draftTodo().copyWith(
      title: '未安排复习',
      clearDate: true,
    );
    for (final entry in [weekTodo, doneTodo, weekEvent, overdue, unscheduled]) {
      await agenda.save(entry);
    }

    final opened = <String>[];
    final toggled = <String>[];
    var openedAgenda = 0;
    var addedTodo = 0;
    var deletedButton = 0;
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 640,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScheduleAgendaButton(
                    weekStart: weekStart,
                    onPressed: () {},
                    onDelete: () => deletedButton += 1,
                  ),
                  ScheduleAgendaTray(
                    weekStart: weekStart,
                    onOpenEntry: (entry) => opened.add(entry.id),
                    onToggleEntry: (entry) => toggled.add(entry.id),
                    onOpenAgenda: () => openedAgenda += 1,
                    onAddTodo: () => addedTodo += 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.text('待办 1/2'), findsOneWidget);
    final tray = find.byKey(const ValueKey('schedule-agenda-tray'));
    expect(
      find.descendant(of: tray, matching: find.text('本周待办 1/2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tray, matching: find.text('日程 1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tray, matching: find.text('逾期 1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tray, matching: find.text('未安排 1')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('schedule-agenda-delete')));
    await tester.pump();
    expect(deletedButton, 1);

    await tester.tap(find.byKey(const ValueKey('schedule-agenda-tray-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('本周作业'), findsOneWidget);
    expect(find.text('小组讨论'), findsOneWidget);
    expect(find.text('补交作业'), findsOneWidget);
    expect(find.text('未安排复习'), findsOneWidget);
    final doneText = tester.widget<Text>(find.text('已完成作业'));
    expect(doneText.style?.decoration, TextDecoration.lineThrough);

    await tester.tap(
      find.byKey(ValueKey('schedule-agenda-tray-toggle-${weekTodo.id}')),
    );
    await tester.pump();
    expect(toggled, [weekTodo.id]);

    final eventRow = find.byKey(
      ValueKey('schedule-agenda-tray-entry-${weekEvent.id}'),
    );
    await tester.ensureVisible(eventRow);
    await tester.pumpAndSettle();
    await tester.tap(eventRow);
    await tester.pump();
    expect(opened, [weekEvent.id]);

    await tester.ensureVisible(
      find.byKey(const ValueKey('schedule-agenda-tray-add')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-agenda-tray-add')));
    await tester.pump();
    expect(addedTodo, 1);

    await tester.tap(find.byKey(const ValueKey('schedule-agenda-tray-open')));
    await tester.pump();
    expect(openedAgenda, 1);
  });
}
