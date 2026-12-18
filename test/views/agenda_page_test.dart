import 'package:njust_schedule/data/agenda_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/agenda_entry.dart';
import 'package:njust_schedule/models/agenda_view_mode.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/agenda_page.dart';

/// 与 `test/widgets/apps_page_layout_test.dart` 同款的内存存档。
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

String _dayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

void main() {
  Future<AppDependencies> pumpPage(
    WidgetTester tester, {
    Future<void> Function(AppDependencies dependencies)? beforePump,
    Size size = const Size(360, 800),
    double textScale = 1.0,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.agenda.ready;
    await beforePump?.call(dependencies);
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: brightness),
          builder: (context, child) {
            if (textScale == 1.0) return child!;
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: const AgendaPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('空日程页可以渲染，显示日期条与新建按钮', (tester) async {
    await pumpPage(tester);

    expect(find.text('日程'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    // 没有未安排待办时，顶部横条不出现。
    expect(find.text('未安排'), findsNothing);
    // 时间轴首末刻度存在。
    expect(find.text('08:00'), findsOneWidget);
  });

  testWidgets('只保留一个加号入口，打开统一的快速创建面板', (tester) async {
    await pumpPage(tester);
    expect(find.byKey(const ValueKey('agenda-quick-add-button')), findsNothing);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('快速创建'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('agenda-quick-add-manual')),
      findsOneWidget,
    );
    expect(find.text('新建待办'), findsNothing);
  });

  testWidgets('快速创建面板里的手动填写进入完整编辑器', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-manual')),
    );
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-manual')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('保存'), findsOneWidget);
    expect(find.text('开始'), findsOneWidget);
  });

  testWidgets('时间轴内容可以左右滑动按天切换', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;

    await tester.fling(
      find.byKey(const ValueKey('agenda-day-pager')),
      const Offset(-260, 0),
      1200,
    );
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, _addDays(today, 1));

    await tester.fling(
      find.byKey(const ValueKey('agenda-day-pager')),
      const Offset(260, 0),
      1200,
    );
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, today);
  });

  testWidgets('周条左右滑动时保留星期几，并驱动时间轴一起切日', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;

    await tester.fling(
      find.byKey(const ValueKey('agenda-week-pager')),
      const Offset(-260, 0),
      1200,
    );
    await tester.pumpAndSettle();

    expect(dependencies.agenda.selectedDate, _addDays(today, 7));
    expect(
      find.byKey(ValueKey('agenda-day-view-${_dayKey(_addDays(today, 7))}')),
      findsOneWidget,
    );
  });

  testWidgets('点周条某天、前后一天和回到今天都更新同一个日期源', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;
    final peer = _addDays(today, today.weekday == DateTime.sunday ? -1 : 1);

    expect(find.byKey(const ValueKey('agenda-today')), findsNothing);
    await tester.tap(find.byKey(ValueKey('agenda-day-${_dayKey(peer)}')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, peer);

    await tester.tap(find.byKey(const ValueKey('agenda-next-day')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, _addDays(peer, 1));

    await tester.tap(find.byKey(const ValueKey('agenda-today')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, today);
    expect(find.byKey(const ValueKey('agenda-today')), findsNothing);
  });

  testWidgets('桌面快捷键支持左右换日、T 回今天、N 新建', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, _addDays(today, 1));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, today);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, _addDays(today, -1));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, today);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(find.text('快速创建'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      findsOneWidget,
    );
  });

  testWidgets('清单为空时给出可操作的空状态', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('agenda-mode-grouped')));
    await tester.pumpAndSettle();

    expect(find.text('还没有日程或待办'), findsOneWidget);
    await tester.tap(find.text('新建第一条'));
    await tester.pumpAndSettle();
    expect(find.text('快速创建'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      findsOneWidget,
    );
  });

  testWidgets('窄屏配合放大字体和当天摘要时头部仍能完整布局', (tester) async {
    await pumpPage(
      tester,
      size: const Size(320, 700),
      textScale: 2.0,
      beforePump: (dependencies) async {
        final agenda = dependencies.agenda;
        await agenda.save(
          agenda
              .draftEvent(date: agenda.today, startMinute: 9 * 60)
              .copyWith(title: '组会', endMinute: 10 * 60),
        );
        await agenda.save(
          agenda.draftTodo(date: agenda.today).copyWith(title: '交作业'),
        );
      },
    );

    expect(find.text('日程'), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-day-pager')), findsOneWidget);
    expect(find.textContaining('1 项日程'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-mode-grouped')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-mode-grouped')));
    await tester.pumpAndSettle();
    expect(find.text('含已完成'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色模式下头部与时间轴正常渲染', (tester) async {
    await pumpPage(tester, brightness: Brightness.dark);

    expect(find.text('日程'), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-week-pager')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-day-pager')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日程页只保留日/月/清单，周入口回到原课表', (tester) async {
    final dependencies = await pumpPage(tester);
    expect(find.byKey(const ValueKey('agenda-mode-three-day')), findsNothing);
    expect(find.byKey(const ValueKey('agenda-mode-week')), findsNothing);
    expect(find.byKey(const ValueKey('agenda-open-week')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agenda-mode-month')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.viewMode, AgendaViewMode.month);
    expect(find.byKey(const ValueKey('agenda-month-pager')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-density-menu')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agenda-mode-timeline')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.viewMode, AgendaViewMode.timeline);
    expect(find.byKey(const ValueKey('agenda-day-pager')), findsOneWidget);

    final beforeRequest = dependencies.schedule.weekViewRequest.value;
    await tester.tap(find.byKey(const ValueKey('agenda-open-week')));
    await tester.pumpAndSettle();
    expect(dependencies.root.currentIndex, 1);
    expect(dependencies.schedule.weekViewRequest.value, beforeRequest + 1);
  });

  testWidgets('月视图箭头按月跳转并处理月末，回到今天后恢复当前月', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;

    await tester.tap(find.byKey(const ValueKey('agenda-mode-month')));
    await tester.pumpAndSettle();
    final lastDayOfNextMonth = DateTime(today.year, today.month + 2, 0).day;
    final expectedNext = DateTime(
      today.year,
      today.month + 1,
      today.day <= lastDayOfNextMonth ? today.day : lastDayOfNextMonth,
    );
    await tester.tap(find.byKey(const ValueKey('agenda-next-day')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, expectedNext);

    await tester.tap(find.byKey(const ValueKey('agenda-today')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, today);
  });

  testWidgets('月视图密度菜单可切换到紧凑，点日期与打开时间轴联动', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;

    await tester.tap(find.byKey(const ValueKey('agenda-mode-month')));
    await tester.pumpAndSettle();
    expect(
      dependencies.agenda.calendarDensity,
      AgendaCalendarDensity.comfortable,
    );

    await tester.tap(find.byKey(const ValueKey('agenda-density-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-density-compact')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.calendarDensity, AgendaCalendarDensity.compact);

    final peer = _addDays(today, 1);
    await tester.tap(find.byKey(ValueKey('agenda-month-day-${_dayKey(peer)}')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, peer);

    await tester.tap(find.byKey(const ValueKey('agenda-month-open-day')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.viewMode, AgendaViewMode.timeline);
    expect(dependencies.agenda.selectedDate, peer);
  });

  testWidgets('加号快速创建解析自然语言并直接保存日程', (tester) async {
    final dependencies = await pumpPage(tester);
    final before = DateTime.now();
    final expectedDate = DateTime(before.year, before.month, before.day + 1);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('快速创建'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      '明天下午3点 开会 @图书馆302',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('agenda-quick-preview')), findsOneWidget);
    expect(find.text('开会'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-submit')));
    await tester.pumpAndSettle();

    final saved = dependencies.agenda.entries.single;
    expect(saved.title, '开会');
    expect(saved.location, '图书馆302');
    expect(saved.date, expectedDate);
    expect(saved.startMinute, 15 * 60);
    expect(saved.endMinute, 16 * 60);
    expect(saved.kind, AgendaEntryKind.event);
  });

  testWidgets('快速创建里写「待办」前缀会生成无时刻待办', (tester) async {
    final dependencies = await pumpPage(tester);
    final before = DateTime.now();
    final expectedDate = DateTime(before.year, before.month, before.day + 1);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      '待办 明天 交报告',
    );
    await tester.pump();
    expect(find.text('创建待办'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-submit')));
    await tester.pumpAndSettle();

    final saved = dependencies.agenda.entries.single;
    expect(saved.kind, AgendaEntryKind.todo);
    expect(saved.title, '交报告');
    expect(saved.date, expectedDate);
    expect(saved.startMinute, isNull);
    expect(saved.endMinute, isNull);
  });

  testWidgets('加号快速创建未写日期时落在当前浏览日', (tester) async {
    final dependencies = await pumpPage(tester);
    final today = dependencies.agenda.today;
    final browsing = _addDays(today, 1);

    await tester.tap(find.byKey(const ValueKey('agenda-next-day')));
    await tester.pumpAndSettle();
    expect(dependencies.agenda.selectedDate, browsing);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda-quick-add-input')),
      '整理笔记',
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('agenda-quick-add-submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-quick-add-submit')));
    await tester.pumpAndSettle();

    final saved = dependencies.agenda.entries.single;
    expect(saved.title, '整理笔记');
    expect(saved.date, browsing);
    expect(saved.allDay, isTrue);
  });

  testWidgets('日视图把无时刻待办放进独立待办区，并置顶逾期待办', (tester) async {
    await pumpPage(
      tester,
      beforePump: (dependencies) async {
        final agenda = dependencies.agenda;
        final today = agenda.today;
        await agenda.save(
          agenda.draftEvent(date: today).copyWith(title: '全天会议', allDay: true),
        );
        await agenda.save(
          agenda.draftTodo(date: today).copyWith(title: '交实验报告'),
        );
        await agenda.save(
          agenda.draftTodo(date: today).copyWith(title: '已完成的预习', done: true),
        );
        await agenda.save(
          agenda.draftTodo(date: _addDays(today, -1)).copyWith(title: '补交上周作业'),
        );
      },
    );

    final section = find.byKey(const ValueKey('day-agenda-todo-section'));
    expect(section, findsOneWidget);
    expect(
      find.descendant(of: section, matching: find.text('交实验报告')),
      findsOneWidget,
    );
    expect(find.text('已逾期 · 1'), findsOneWidget);
    expect(
      find.descendant(of: section, matching: find.text('补交上周作业')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text('已完成的预习')),
      findsOneWidget,
    );
    final doneText = tester.widget<Text>(find.text('已完成的预习'));
    expect(doneText.style?.decoration, TextDecoration.lineThrough);
    expect(
      find.descendant(
        of: section,
        matching: find.byKey(const ValueKey('day-agenda-todo-count')),
      ),
      findsOneWidget,
    );
    expect(find.text('1/2'), findsOneWidget);
    expect(find.textContaining('待办 1/2'), findsOneWidget);
    expect(find.text('全天会议'), findsOneWidget);
  });

  testWidgets('清单视图可按待办/日程类型和关联课程筛选', (tester) async {
    await pumpPage(
      tester,
      beforePump: (dependencies) async {
        final agenda = dependencies.agenda;
        final today = agenda.today;
        await agenda.save(
          agenda
              .draftEvent(date: today, startMinute: 10 * 60)
              .copyWith(title: '项目讨论'),
        );
        await agenda.save(
          agenda.draftTodo(date: today).copyWith(title: '个人待办'),
        );
        await agenda.save(
          agenda
              .draftTodo(date: today, courseKey: 'code:cs', courseTitle: '数据结构')
              .copyWith(title: '课下作业'),
        );
      },
    );

    await tester.tap(find.byKey(const ValueKey('agenda-mode-grouped')));
    await tester.pumpAndSettle();
    expect(find.text('个人待办'), findsOneWidget);
    expect(find.text('项目讨论'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agenda-list-filter-todo')));
    await tester.pumpAndSettle();
    expect(find.text('个人待办'), findsOneWidget);
    expect(find.text('课下作业'), findsOneWidget);
    expect(find.text('项目讨论'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('agenda-list-filter-event')));
    await tester.pumpAndSettle();
    expect(find.text('项目讨论'), findsOneWidget);
    expect(find.text('个人待办'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('agenda-list-filter-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-list-course-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据结构'));
    await tester.pumpAndSettle();
    expect(find.text('课下作业'), findsOneWidget);
    expect(find.text('个人待办'), findsNothing);
    expect(find.text('项目讨论'), findsNothing);
  });
}
