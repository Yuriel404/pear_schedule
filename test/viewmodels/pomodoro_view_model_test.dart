import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/pomodoro.dart';
import 'package:njust_schedule/repositories/pomodoro_repository.dart';
import 'package:njust_schedule/viewmodels/pomodoro_view_model.dart';

class _MemoryPomodoroRepository implements PomodoroRepository {
  _MemoryPomodoroRepository({
    PomodoroSettings settings = const PomodoroSettings(),
    this.storedCount = 0,
    this.storedDate,
  }) : _settings = settings;

  PomodoroSettings _settings;
  int storedCount;
  DateTime? storedDate;
  int settingsSaves = 0;

  @override
  PomodoroSettings get settings => _settings;

  @override
  int get completedFocusCount => storedCount;

  @override
  DateTime? get completedFocusDate => storedDate;

  @override
  Future<void> saveSettings(PomodoroSettings settings) async {
    _settings = settings;
    settingsSaves += 1;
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

  PomodoroViewModel buildViewModel(
    _MemoryPomodoroRepository repository, {
    void Function(PomodoroPhase)? onCompleted,
  }) {
    return PomodoroViewModel(
      repository,
      now: () => now,
      autoTick: false,
      onPhaseCompleted: onCompleted,
    );
  }

  group('初始状态', () {
    test('默认 25 分钟专注、5 分钟短休息', () {
      final repository = _MemoryPomodoroRepository();
      final viewModel = buildViewModel(repository);
      addTearDown(viewModel.dispose);

      expect(viewModel.phase, PomodoroPhase.focus);
      expect(viewModel.status, PomodoroStatus.idle);
      expect(viewModel.clockText, '25:00');
      expect(viewModel.progress, 0);
      expect(viewModel.completedFocusCount, 0);
    });

    test('读取存档里的时长与自动开始开关', () {
      final repository = _MemoryPomodoroRepository(
        settings: const PomodoroSettings(
          focusMinutes: 40,
          breakMinutes: 10,
          autoStartNext: true,
        ),
      );
      final viewModel = buildViewModel(repository);
      addTearDown(viewModel.dispose);

      expect(viewModel.focusMinutes, 40);
      expect(viewModel.breakMinutes, 10);
      expect(viewModel.autoStartNext, isTrue);
      expect(viewModel.clockText, '40:00');
    });

    test('存档里的完成数只在当天有效', () {
      final yesterday = DateTime(2026, 12, 11);
      final staleRepository = _MemoryPomodoroRepository(
        storedCount: 3,
        storedDate: yesterday,
      );
      final stale = buildViewModel(staleRepository);
      addTearDown(stale.dispose);
      expect(stale.completedFocusCount, 0);

      final todayRepository = _MemoryPomodoroRepository(
        storedCount: 3,
        storedDate: DateTime(2026, 12, 12),
      );
      final today = buildViewModel(todayRepository);
      addTearDown(today.dispose);
      expect(today.completedFocusCount, 3);
    });
  });

  group('倒计时', () {
    test('开始后按截止时刻推进', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.start();
      expect(viewModel.status, PomodoroStatus.running);

      now = now.add(const Duration(seconds: 1));
      viewModel.sync();
      expect(viewModel.clockText, '24:59');

      now = now.add(const Duration(minutes: 1));
      viewModel.sync();
      expect(viewModel.clockText, '23:59');
    });

    test('暂停后剩余时间不变，继续后接着走', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.start();
      now = now.add(const Duration(minutes: 5, seconds: 10));
      viewModel.sync();
      viewModel.pause();
      expect(viewModel.status, PomodoroStatus.paused);
      expect(viewModel.clockText, '19:50');

      now = now.add(const Duration(minutes: 30));
      viewModel.sync();
      expect(viewModel.clockText, '19:50');

      viewModel.start();
      expect(viewModel.status, PomodoroStatus.running);
      now = now.add(const Duration(seconds: 50));
      viewModel.sync();
      expect(viewModel.clockText, '19:00');
    });

    test('重置回到专注阶段起点', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.start();
      now = now.add(const Duration(minutes: 8));
      viewModel.sync();
      viewModel.pause();

      viewModel.reset();
      expect(viewModel.phase, PomodoroPhase.focus);
      expect(viewModel.status, PomodoroStatus.idle);
      expect(viewModel.clockText, '25:00');
      expect(viewModel.progress, 0);
    });
  });

  group('阶段切换', () {
    test('专注结束进入短休息，并记录今日完成数', () async {
      final repository = _MemoryPomodoroRepository();
      final completed = <PomodoroPhase>[];
      final viewModel = buildViewModel(repository, onCompleted: completed.add);
      addTearDown(viewModel.dispose);

      viewModel.start();
      now = now.add(const Duration(minutes: 25));
      viewModel.sync();
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.phase, PomodoroPhase.breakTime);
      expect(viewModel.status, PomodoroStatus.idle);
      expect(viewModel.clockText, '05:00');
      expect(viewModel.completedFocusCount, 1);
      expect(viewModel.completionSerial, 1);
      expect(viewModel.lastFinishedPhase, PomodoroPhase.focus);
      expect(completed, [PomodoroPhase.focus]);
      expect(repository.storedCount, 1);
      final storedDate = repository.storedDate;
      expect(storedDate, isNotNull);
      expect(
        (storedDate!.year, storedDate.month, storedDate.day),
        (2026, 12, 12),
      );
    });

    test('休息结束回到专注，不增加完成数', () async {
      final repository = _MemoryPomodoroRepository();
      final viewModel = buildViewModel(repository);
      addTearDown(viewModel.dispose);

      viewModel.start();
      now = now.add(const Duration(minutes: 25));
      viewModel.sync();

      viewModel.start();
      now = now.add(const Duration(minutes: 5));
      viewModel.sync();
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.phase, PomodoroPhase.focus);
      expect(viewModel.status, PomodoroStatus.idle);
      expect(viewModel.clockText, '25:00');
      expect(viewModel.completedFocusCount, 1);
      expect(viewModel.completionSerial, 2);
      expect(viewModel.lastFinishedPhase, PomodoroPhase.breakTime);
    });

    test('开启自动开始后直接进入下一阶段', () {
      final repository = _MemoryPomodoroRepository(
        settings: const PomodoroSettings(autoStartNext: true),
      );
      final viewModel = buildViewModel(repository);
      addTearDown(viewModel.dispose);

      viewModel.start();
      now = now.add(const Duration(minutes: 25));
      viewModel.sync();

      expect(viewModel.phase, PomodoroPhase.breakTime);
      expect(viewModel.status, PomodoroStatus.running);
      expect(viewModel.clockText, '05:00');

      now = now.add(const Duration(minutes: 5));
      viewModel.sync();
      expect(viewModel.phase, PomodoroPhase.focus);
      expect(viewModel.status, PomodoroStatus.running);
      expect(viewModel.completedFocusCount, 1);
    });

    test('长时间离开只结算一个阶段', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.start();
      // 离开三个小时后回到前台：只应结算这次专注，休息阶段停在全长。
      now = now.add(const Duration(hours: 3));
      viewModel.sync();

      expect(viewModel.phase, PomodoroPhase.breakTime);
      expect(viewModel.status, PomodoroStatus.idle);
      expect(viewModel.clockText, '05:00');
      expect(viewModel.completedFocusCount, 1);
      expect(viewModel.completionSerial, 1);
    });
  });

  group('时长设置', () {
    test('空闲时可改，并写入存档', () async {
      final repository = _MemoryPomodoroRepository();
      final viewModel = buildViewModel(repository);
      addTearDown(viewModel.dispose);

      viewModel.setFocusMinutes(35);
      viewModel.setBreakMinutes(8);
      viewModel.setAutoStartNext(true);
      await Future<void>.delayed(Duration.zero);

      expect(viewModel.clockText, '35:00');
      expect(viewModel.breakMinutes, 8);
      expect(repository.settings.focusMinutes, 35);
      expect(repository.settings.breakMinutes, 8);
      expect(repository.settings.autoStartNext, isTrue);
      expect(repository.settingsSaves, 3);
    });

    test('计时中不能改时长', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.start();
      viewModel.setFocusMinutes(50);
      expect(viewModel.focusMinutes, 25);
      expect(viewModel.clockText, '25:00');

      viewModel.pause();
      viewModel.setBreakMinutes(20);
      expect(viewModel.breakMinutes, 5);
    });

    test('超出范围的时长被夹到边界', () {
      final viewModel = buildViewModel(_MemoryPomodoroRepository());
      addTearDown(viewModel.dispose);

      viewModel.setFocusMinutes(1);
      expect(viewModel.focusMinutes, PomodoroLimits.minFocusMinutes);
      viewModel.setFocusMinutes(999);
      expect(viewModel.focusMinutes, PomodoroLimits.maxFocusMinutes);

      viewModel.setBreakMinutes(0);
      expect(viewModel.breakMinutes, PomodoroLimits.minBreakMinutes);
      viewModel.setBreakMinutes(999);
      expect(viewModel.breakMinutes, PomodoroLimits.maxBreakMinutes);
    });
  });

  group('倒计时文本', () {
    test('按秒向上取整，个位补零', () {
      expect(formatPomodoroClock(const Duration(minutes: 25)), '25:00');
      expect(
        formatPomodoroClock(const Duration(minutes: 5, seconds: 9)),
        '05:09',
      );
      expect(
        formatPomodoroClock(const Duration(minutes: 24, seconds: 59)),
        '24:59',
      );
      expect(formatPomodoroClock(Duration.zero), '00:00');
      expect(formatPomodoroClock(const Duration(seconds: -1)), '00:00');
      expect(formatPomodoroClock(const Duration(milliseconds: 59500)), '01:00');
    });
  });
}
