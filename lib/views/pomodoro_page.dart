import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/motion_spec.dart';
import '../models/pomodoro.dart';
import '../viewmodels/pomodoro_view_model.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';

/// 番茄钟：专注与短休息交替的倒计时。
///
/// 计时状态放在全局 [PomodoroViewModel] 里，离开页面后继续走；页面只负责
/// 展示与操作。完成提醒分两路：页面在前台时用页面内的提示条，页面不在时由
/// 装配层发系统通知（见 `AppDependencies`）。
class PomodoroPage extends StatefulWidget {
  const PomodoroPage({super.key, this.viewModel});

  /// 供测试注入；正式运行时从 [AppScope] 取全局实例。
  final PomodoroViewModel? viewModel;

  @override
  State<PomodoroPage> createState() => _PomodoroPageState();
}

class _PomodoroPageState extends State<PomodoroPage>
    with WidgetsBindingObserver {
  late final PomodoroViewModel _viewModel =
      widget.viewModel ?? AppScope.of(context).pomodoro;

  late int _seenCompletionSerial;

  @override
  void initState() {
    super.initState();
    _seenCompletionSerial = _viewModel.completionSerial;
    _viewModel.addListener(_handlePhaseCompleted);
    _viewModel.setPageVisible(true);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _viewModel.removeListener(_handlePhaseCompleted);
    _viewModel.setPageVisible(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台期间定时器会被系统暂停，回到前台按截止时刻补算一次。
    if (state == AppLifecycleState.resumed) _viewModel.sync();
  }

  void _handlePhaseCompleted() {
    if (_viewModel.completionSerial == _seenCompletionSerial) return;
    _seenCompletionSerial = _viewModel.completionSerial;
    final finished = _viewModel.lastFinishedPhase;
    if (finished == null || !mounted) return;

    final message = finished == PomodoroPhase.focus
        ? '专注结束，休息 ${_viewModel.breakMinutes} 分钟'
        : '休息结束，开始下一个专注';
    HapticFeedback.mediumImpact();
    AppToast.show(context, message, persist: false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, child) => Scaffold(
        appBar: AppBar(title: const Text('番茄钟')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            24 + bottomSafePadding(context),
          ),
          children: [
            _TimerCard(viewModel: _viewModel),
            const SizedBox(height: AppSpacing.lg),
            _SettingsCard(viewModel: _viewModel),
          ],
        ),
      ),
    );
  }
}

/// 倒计时卡片：阶段、表盘、控制按钮与今日完成数。
class _TimerCard extends StatelessWidget {
  const _TimerCard({required this.viewModel});

  final PomodoroViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final accentDeep = AppColors.accentDeep(context);

    return AppSectionCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.cardPadding,
        AppSpacing.xl,
        AppSpacing.cardPadding,
        AppSpacing.lg,
      ),
      crossAxisAlignment: CrossAxisAlignment.center,
      child: Column(
        children: [
          _PhasePill(phase: viewModel.phase),
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            width: 216,
            height: 216,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: viewModel.progress),
                    duration: MotionSpec.durationOf(context, MotionSpec.state),
                    curve: MotionSpec.curveOf(context, Curves.linear),
                    builder: (context, value, child) {
                      return CircularProgressIndicator(
                        value: value,
                        strokeWidth: 9,
                        strokeCap: StrokeCap.round,
                        backgroundColor: AppColors.accentTint(context),
                        valueColor: AlwaysStoppedAnimation(accentDeep),
                      );
                    },
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 170,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedSwitcher(
                          duration: MotionSpec.durationOf(
                            context,
                            MotionSpec.micro,
                          ),
                          switchInCurve: MotionSpec.decelerate,
                          switchOutCurve: MotionSpec.accelerate,
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.96, end: 1)
                                    .animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: Text(
                            viewModel.clockText,
                            key: ValueKey(viewModel.clockText),
                            style: TextStyle(
                              fontSize: 44,
                              height: 1.1,
                              letterSpacing: 1,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    AnimatedSwitcher(
                      duration: MotionSpec.durationOf(
                        context,
                        MotionSpec.micro,
                      ),
                      switchInCurve: MotionSpec.decelerate,
                      switchOutCurve: MotionSpec.accelerate,
                      child: Text(
                        _statusText(viewModel),
                        key: ValueKey(_statusText(viewModel)),
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accentButtonSurface(context),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: viewModel.status == PomodoroStatus.running
                      ? viewModel.pause
                      : viewModel.start,
                  icon: AnimatedSwitcher(
                    duration: MotionSpec.durationOf(
                      context,
                      MotionSpec.state,
                    ),
                    switchInCurve: MotionSpec.decelerate,
                    switchOutCurve: MotionSpec.accelerate,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.8, end: 1)
                              .animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: Icon(
                      viewModel.status == PomodoroStatus.running
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      key: ValueKey(viewModel.status == PomodoroStatus.running),
                      size: 20,
                    ),
                  ),
                  label: AnimatedSwitcher(
                    duration: MotionSpec.durationOf(
                      context,
                      MotionSpec.state,
                    ),
                    switchInCurve: MotionSpec.decelerate,
                    switchOutCurve: MotionSpec.accelerate,
                    child: Text(
                      _primaryButtonLabel(viewModel),
                      key: ValueKey(_primaryButtonLabel(viewModel)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm + AppSpacing.xxs),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accentDeep,
                    side: BorderSide(color: AppColors.divider(context)),
                  ),
                  onPressed: viewModel.reset,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  label: const Text('重置'),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 16,
                color: AppColors.textSecondary(context),
              ),
              const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
              Text(
                '今日已完成 ${viewModel.completedFocusCount} 个专注',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusText(PomodoroViewModel viewModel) {
    if (viewModel.status == PomodoroStatus.paused) return '已暂停';
    if (viewModel.status == PomodoroStatus.running) {
      return viewModel.phase == PomodoroPhase.focus ? '专注中' : '休息中';
    }
    return viewModel.phase == PomodoroPhase.focus ? '准备开始' : '准备休息';
  }

  String _primaryButtonLabel(PomodoroViewModel viewModel) {
    if (viewModel.status == PomodoroStatus.running) return '暂停';
    if (viewModel.status == PomodoroStatus.paused) return '继续';
    return viewModel.phase == PomodoroPhase.focus ? '开始专注' : '开始休息';
  }
}

class _PhasePill extends StatelessWidget {
  const _PhasePill({required this.phase});

  final PomodoroPhase phase;

  @override
  Widget build(BuildContext context) {
    final foreground = AppColors.accentDeep(context);
    return AnimatedContainer(
      duration: MotionSpec.durationOf(context, MotionSpec.state),
      curve: MotionSpec.decelerate,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: AnimatedSwitcher(
        duration: MotionSpec.durationOf(context, MotionSpec.state),
        switchInCurve: MotionSpec.decelerate,
        switchOutCurve: MotionSpec.accelerate,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1).animate(animation),
              child: child,
            ),
          );
        },
        child: Row(
          key: ValueKey(phase),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              phase == PomodoroPhase.focus
                  ? Icons.center_focus_strong_rounded
                  : Icons.local_cafe_rounded,
              size: 15,
              color: foreground,
            ),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text(
              phase.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 时长与自动化设置。
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.viewModel});

  final PomodoroViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return AppSectionCard(
      title: '时长设置',
      description: viewModel.canEditDurations ? null : '计时中无法修改时长',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DurationRow(
            label: '专注时长',
            minutes: viewModel.focusMinutes,
            min: PomodoroLimits.minFocusMinutes,
            max: PomodoroLimits.maxFocusMinutes,
            divisions: PomodoroLimits.focusDivisions,
            enabled: viewModel.canEditDurations,
            onChanged: (value) => viewModel.setFocusMinutes(value.round()),
          ),
          const Divider(height: AppSpacing.xxl + AppSpacing.sm),
          _DurationRow(
            label: '休息时长',
            minutes: viewModel.breakMinutes,
            min: PomodoroLimits.minBreakMinutes,
            max: PomodoroLimits.maxBreakMinutes,
            divisions: PomodoroLimits.breakDivisions,
            enabled: viewModel.canEditDurations,
            onChanged: (value) => viewModel.setBreakMinutes(value.round()),
          ),
          const Divider(height: AppSpacing.xxl + AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  '自动开始下一阶段',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              Switch(
                value: viewModel.autoStartNext,
                onChanged: viewModel.setAutoStartNext,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DurationRow extends StatelessWidget {
  const _DurationRow({
    required this.label,
    required this.minutes,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int minutes;
  final int min;
  final int max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final valueText = '$minutes 分钟';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
          ],
        ),
        Slider(
          value: minutes.toDouble().clamp(min.toDouble(), max.toDouble()),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions,
          label: valueText,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}
