import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/pomodoro.dart';
import 'package:njust_schedule/repositories/pomodoro_repository.dart';
import 'package:njust_schedule/viewmodels/pomodoro_view_model.dart';
import 'package:njust_schedule/views/pomodoro_page.dart';

class _MemoryPomodoroRepository implements PomodoroRepository {
  _MemoryPomodoroRepository({
    PomodoroSettings settings = const PomodoroSettings(),
  }) : _settings = settings;

  PomodoroSettings _settings;
  int storedCount = 0;
  DateTime? storedDate;

  @override
  PomodoroSettings get settings => _settings;

  @override
  int get completedFocusCount => storedCount;

  @override
  DateTime? get completedFocusDate => storedDate;

  @override
  Future<void> saveSettings(PomodoroSettings settings) async {
    _settings = settings;
  }

  @override
  Future<void> saveCompletedFocus({
    required int count,
    required DateTime date,
  }) async {
    storedCount = count;
    storedDate = date;
  }
}

void main() {
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 12, 12, 9);
  });

  Future<PomodoroViewModel> pumpPage(WidgetTester tester) async {
    final viewModel = PomodoroViewModel(
      _MemoryPomodoroRepository(),
      now: () => now,
      autoTick: false,
    );
    addTearDown(viewModel.dispose);
    await tester.pumpWidget(
      MaterialApp(home: PomodoroPage(viewModel: viewModel)),
    );
    return viewModel;
  }

  testWidgets('默认展示专注阶段、25:00 与开始按钮', (tester) async {
    await pumpPage(tester);

    expect(find.text('番茄钟'), findsOneWidget);
    expect(find.text('专注'), findsOneWidget);
    expect(find.text('25:00'), findsOneWidget);
    expect(find.text('准备开始'), findsOneWidget);
    expect(find.text('开始专注'), findsOneWidget);
    expect(find.text('今日已完成 0 个专注'), findsOneWidget);
  });

  testWidgets('开始后按钮变为暂停，倒计时随时刻推进', (tester) async {
    final viewModel = await pumpPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('专注中'), findsOneWidget);

    now = now.add(const Duration(minutes: 1, seconds: 1));
    viewModel.sync();
    await tester.pump();
    expect(find.text('23:59'), findsOneWidget);
  });

  testWidgets('专注结束提示休息，并切到短休息阶段', (tester) async {
    final viewModel = await pumpPage(tester);

    await tester.tap(find.text('开始专注'));
    await tester.pump();

    now = now.add(const Duration(minutes: 25));
    viewModel.sync();
    await tester.pump();

    expect(find.text('专注结束，休息 5 分钟'), findsOneWidget);
    expect(find.text('短休息'), findsOneWidget);
    expect(find.text('05:00'), findsOneWidget);
    expect(find.text('今日已完成 1 个专注'), findsOneWidget);
    expect(find.text('开始休息'), findsOneWidget);

    // 让提示条自己收起，避免测试结束时留下未完成的定时器。
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('计时中时长滑杆禁用', (tester) async {
    await pumpPage(tester);

    Slider slider() => tester.widget<Slider>(find.byType(Slider).first);
    expect(slider().onChanged, isNotNull);

    await tester.tap(find.text('开始专注'));
    await tester.pump();

    expect(slider().onChanged, isNull);
    expect(find.text('计时中无法修改时长'), findsOneWidget);
  });

  testWidgets('设置改时长后倒计时同步更新', (tester) async {
    final viewModel = await pumpPage(tester);
    viewModel.setFocusMinutes(45);
    await tester.pump();
    expect(find.text('45:00'), findsOneWidget);
    expect(find.text('45 分钟'), findsOneWidget);
  });

  testWidgets('开始与阶段切换带有过渡动画', (tester) async {
    final viewModel = await pumpPage(tester);

    expect(find.byType(AnimatedSwitcher), findsWidgets);

    await tester.tap(find.text('开始专注'));
    await tester.pump();
    // 动画尚未结束时应处于过渡状态。
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('暂停'), findsOneWidget);

    now = now.add(const Duration(minutes: 25));
    viewModel.sync();
    await tester.pump();
    expect(find.text('短休息'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
