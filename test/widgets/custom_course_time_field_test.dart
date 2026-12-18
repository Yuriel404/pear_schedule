import 'package:njust_schedule/data/agenda_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/course_block_data.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/custom_courses_page.dart';

/// 内存版存档，与其他组件测试里的同款。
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

void main() {
  testWidgets('默认按节次：两节，汇总行给出钟点区间', (tester) async {
    await _pumpEditor(tester, initialStartSection: 2);
    // 开始框按上课时刻，持续框按数到该节的下课时刻。
    expect(find.text('第 3 节  09:40'), findsOneWidget);
    expect(find.text('2 节  11:25'), findsOneWidget);
    expect(find.text('第 3-4 节，09:40-11:25，共 1 小时 45 分'), findsOneWidget);
  });

  testWidgets('第二个框切到「结束」后显示下课时刻', (tester) async {
    await _pumpEditor(tester, initialStartSection: 2);
    await tester.tap(find.text('结束'));
    await tester.pumpAndSettle();
    expect(find.text('结束时间'), findsOneWidget);
    expect(find.text('第 4 节  11:25'), findsOneWidget);
  });

  testWidgets('持续切到时刻单位后按小时与分钟显示，范围不变', (tester) async {
    await _pumpEditor(tester, initialStartSection: 2);
    await _switchUnit(tester, 1);
    expect(find.text('1 小时'), findsOneWidget);
    expect(find.text('45 分'), findsOneWidget);
    expect(find.text('第 3-4 节，09:40-11:25，共 1 小时 45 分'), findsOneWidget);
  });

  testWidgets('开始切到时刻单位后范围不变', (tester) async {
    await _pumpEditor(tester, initialStartSection: 2);
    await _switchUnit(tester, 0);
    expect(find.text('09:40'), findsOneWidget);
    expect(find.text('第 3-4 节，09:40-11:25，共 1 小时 45 分'), findsOneWidget);
  });

  testWidgets('两端都按节次时保存不写钟点锚点', (tester) async {
    final result = await _openAndSave(tester, initialStartSection: 2);
    expect(result, isNotNull);
    expect(result!.startSection, 2);
    expect(result.sectionCount, 2);
    expect(result.clockStartMinute, isNull);
    expect(result.clockEndMinute, isNull);
  });

  testWidgets('开始按时刻时保存写入锚点与推出来的节次', (tester) async {
    final result = await _openAndSave(
      tester,
      initialStartSection: 2,
      beforeSave: (tester) => _switchUnit(tester, 0),
    );
    expect(result, isNotNull);
    expect(result!.clockStartMinute, 9 * 60 + 40);
    expect(result.clockEndMinute, 11 * 60 + 25);
    // 节次仍要写：小组件、提醒、打印只认节次。
    expect(result.startSection, 2);
    expect(result.sectionCount, 2);
  });

  testWidgets('时刻单位下点单位按钮只换单位，不弹时间选择器', (tester) async {
    await _pumpEditor(tester, initialStartSection: 2);
    await _switchUnit(tester, 0);
    // 此时开始时间整块可点（点了弹时间选择器），单位按钮仍要能单独响应。
    await tester.tap(find.text('时刻').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('节次').last);
    await tester.pumpAndSettle();
    expect(find.text('第 3 节  09:40'), findsOneWidget);
    expect(find.text('选择开始时间'), findsNothing);
  });

  testWidgets('320 宽的两处单位切换都不溢出', (tester) async {
    await _pumpEditor(
      tester,
      initialStartSection: 2,
      size: const Size(320, 2000),
    );
    await _switchUnit(tester, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点编辑页空白释放输入焦点并收起键盘，切到另一个输入框不收起', (tester) async {
    await _pumpEditor(tester);
    final titleField = tester.widget<EditableText>(
      find.byType(EditableText).first,
    );
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(titleField.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    // 标题栏在输入框之外，点它相当于用户点页面空白。
    await tester.tap(find.text('添加课程'));
    await tester.pump();
    expect(titleField.focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    // 两个输入框同属文本输入区域：切到地点框后焦点应直接落在新框，
    // 不能被误判成「点了外部」而把键盘先关掉。
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.tap(find.byType(TextField).at(1));
    await tester.pump();
    final locationField = tester.widget<EditableText>(
      find.byType(EditableText).at(1),
    );
    expect(titleField.focusNode.hasFocus, isFalse);
    expect(locationField.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('地点与持续时间常驻主表单，备注默认完全隐藏，点添加备注才出现', (tester) async {
    await _pumpEditor(tester);
    expect(find.text('上课地点'), findsOneWidget);
    expect(find.text('持续时长'), findsOneWidget);
    expect(find.text('添加备注'), findsOneWidget);
    expect(find.text('备注（选填）'), findsNothing);
    expect(find.text('备注内容'), findsNothing);
    expect(find.text('适用周次'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('custom-course-notes-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('备注内容'), findsOneWidget);
    expect(find.text('适用周次'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('custom-course-notes-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('备注内容'), findsNothing);
  });

  testWidgets('持续 1/2/3/4 节可一键点选，并同步更新下课时间', (tester) async {
    await _pumpEditor(
      tester,
      initialStartSection: 2,
      size: const Size(400, 2400),
    );
    for (final count in [1, 2, 3, 4]) {
      expect(find.byKey(ValueKey('duration-preset-$count')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('duration-preset-3')));
    await tester.pump();
    expect(find.text('3 节  12:15'), findsOneWidget);
    expect(find.text('第 3-5 节，09:40-12:15，共 2 小时 35 分'), findsOneWidget);
  });

  testWidgets('周次可点选，底部始终显示具体日期；多周显示首课、次数与可展开列表', (tester) async {
    await _pumpEditor(
      tester,
      size: const Size(400, 2600),
      beforeOpen: (dependencies) async {
        await dependencies.settingsRepository.setSemesterStartDate(
          DateTime(2026, 9, 7),
        );
      },
    );
    expect(find.text('9月7日  星期一 08:00-09:35'), findsOneWidget);
    expect(find.text('1-16周'), findsOneWidget);
    expect(find.text('1-18周'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('week-chip-2')));
    await tester.pump();
    expect(find.text('9月7日  星期一 08:00-09:35'), findsOneWidget);
    final countLine = tester.widget<Text>(
      find.byKey(const ValueKey('course-preview-count')),
    );
    expect(countLine.data, contains('共 2 次'));
    expect(countLine.data, contains('末次 9月14日 星期一'));

    final toggle = find.byKey(const ValueKey('course-preview-toggle'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('9月14日  星期一 08:00-09:35'), findsOneWidget);
  });

  testWidgets('按日期模式复用已选周次，可移除具体日期并打开日历', (tester) async {
    await _pumpEditor(
      tester,
      size: const Size(400, 2600),
      beforeOpen: (dependencies) async {
        await dependencies.settingsRepository.setSemesterStartDate(
          DateTime(2026, 9, 7),
        );
      },
    );
    await tester.tap(find.text('按日期'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('date-chip-1')), findsOneWidget);
    expect(find.text('9月7日 星期一'), findsOneWidget);

    final remove = find.byTooltip('移除 9月7日');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('date-chip-1')), findsNothing);
    expect(find.text('还没有选择日期。点「添加日期」从日历中选，选过的日期可逐个删除。'), findsOneWidget);

    final addDate = find.byKey(const ValueKey('course-add-date'));
    await tester.ensureVisible(addDate);
    await tester.pumpAndSettle();
    await tester.tap(addDate);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('已有的地点做成最近使用，一键带入且不弹键盘', (tester) async {
    await _pumpEditor(
      tester,
      beforeOpen: (dependencies) async {
        await dependencies.customCourses.addCustomCourse(
          dependencies.customCourses.buildCourse(
            title: '旧课程',
            weeks: '1-16',
            note: '',
            location: '教2-101',
            teacher: '张老师',
            dayIndex: 0,
            startSection: 0,
            sectionCount: 2,
          ),
        );
      },
    );
    final chip = find.byKey(const ValueKey('suggestion-最近地点-教2-101'));
    expect(chip, findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(chip);
    await tester.pump();
    final location = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(location.controller!.text, '教2-101');
    expect(tester.testTextInput.isVisible, isFalse);
  });
}

Future<void> _pumpEditor(
  WidgetTester tester, {
  int? initialStartSection,
  Size size = const Size(400, 2200),
  void Function(CourseBlockData?)? onSaved,
  Future<void> Function(AppDependencies dependencies)? beforeOpen,
}) async {
  // 页高给足，避免时间区被 ListView 裁掉后点不到。
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final dependencies = AppDependencies(
    storage: _MemoryStorage(),
    // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
    agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
  );
  addTearDown(dependencies.dispose);
  await dependencies.settingsRepository.restore();
  await beforeOpen?.call(dependencies);

  await tester.pumpWidget(
    // AppScope 必须在 MaterialApp 之外：编辑器是新推的路由，它在 Navigator
    // 之上，放在 home 里面时推出来的页面读不到依赖。
    AppScope(
      dependencies: dependencies,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(context)
                      .push<CourseBlockData>(
                        MaterialPageRoute<CourseBlockData>(
                          builder: (_) => CustomCourseEditorPage(
                            initialStartSection: initialStartSection,
                          ),
                        ),
                      );
                  onSaved?.call(result);
                },
                child: const Text('打开编辑器'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开编辑器'));
  await tester.pumpAndSettle();
  // 设置一改，TodayWidgetSync 会排一个 2 秒的防抖任务；把它走完，
  // 否则测试框架会报 "A Timer is still pending"。
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

/// 点开第 [index] 个单位切换（0 为开始时间，1 为第二个框），选「时刻」。
Future<void> _switchUnit(WidgetTester tester, int index) async {
  await tester.tap(find.text('节次').at(index));
  await tester.pumpAndSettle();
  await tester.tap(find.text('时刻').last);
  await tester.pumpAndSettle();
}

/// 打开编辑器、填名称、保存，返回落库的课程。
Future<CourseBlockData?> _openAndSave(
  WidgetTester tester, {
  int? initialStartSection,
  Future<void> Function(WidgetTester tester)? beforeSave,
}) async {
  CourseBlockData? saved;
  await _pumpEditor(
    tester,
    initialStartSection: initialStartSection,
    onSaved: (course) => saved = course,
  );
  if (beforeSave != null) await beforeSave(tester);
  await tester.enterText(find.byType(TextField).first, '线性代数');
  await tester.tap(find.text('保存课程'));
  await tester.pumpAndSettle();
  return saved;
}
