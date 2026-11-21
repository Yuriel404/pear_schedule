import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../repositories/settings_repository.dart';
import '../services/widget_pin_service.dart';
import '../widgets/bottom_safe_area.dart';

/// 桌面小组件与 Android 课程实时通知设置。
class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return ListenableBuilder(
      listenable: dependencies.settings,
      builder: (context, _) {
        final notificationEnabled =
            dependencies.settings.courseNotificationEnabled;
        final reminderLeadMinutes =
            dependencies.settings.courseReminderLeadMinutes;
        final nearEndNotificationEnabled =
            dependencies.settings.courseNearEndNotificationEnabled;
        return Scaffold(
          appBar: AppBar(
            title: const Text('桌面组件与实时通知'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              const _WidgetPreview(),
              const SizedBox(height: 12),
              _Panel(
                title: '桌面小组件',
                children: [
                  const Text(
                    '提供今日焦点、今日列表、下一节、本周课表四种组件。'
                    '组件只读取本机上次同步的课表，不会在桌面后台登录教务。',
                    style: TextStyle(fontSize: 12.5, height: 1.55),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: isAndroid
                          ? () => unawaited(_addWidgetToHome(context))
                          : null,
                      icon: const Icon(Icons.add_to_home_screen_rounded, size: 18),
                      label: const Text('添加到桌面'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_refreshAll(context)),
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('立即刷新组件'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    defaultTargetPlatform == TargetPlatform.android
                        ? '也可以长按桌面空白处手动添加，入口名称各厂商不同。'
                        : '桌面组件目前仅在 Android 提供。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _CountdownPanel(enabled: isAndroid),
              const SizedBox(height: 12),
              _Panel(
                title: '课程提醒',
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isAndroid && notificationEnabled,
                    onChanged: isAndroid
                        ? (value) =>
                              unawaited(_setNotificationEnabled(context, value))
                        : null,
                    title: const Text('启用课程提醒'),
                    subtitle: const Text('课前提醒默认提前 25 分钟。课程进行中不会持续发送通知。'),
                  ),
                  if (isAndroid && notificationEnabled) ...[
                    Row(
                      children: [
                        const Expanded(child: Text('课前提醒提前量')),
                        DropdownButton<int>(
                          value: reminderLeadMinutes,
                          underline: const SizedBox.shrink(),
                          items: const [10, 15, 20, 25, 30, 40, 50, 60]
                              .map(
                                (minutes) => DropdownMenuItem(
                                  value: minutes,
                                  child: Text('$minutes 分钟'),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: (value) {
                            if (value != null) {
                              unawaited(_setReminderLead(context, value));
                            }
                          },
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: nearEndNotificationEnabled,
                      onChanged: (value) =>
                          unawaited(_setNearEndNotification(context, value)),
                      title: const Text('下课前提醒'),
                      subtitle: const Text('默认关闭。下一节与本课程间隔不超过 15 分钟时仍会提醒。'),
                    ),
                  ],
                  Text(
                    isAndroid
                        ? '提醒只会在课前窗口和下课前窗口出现，课程开始后会立即撤下。'
                        : '课程提醒目前仅在 Android 提供。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
              if (kDebugMode && isAndroid) ...[
                const SizedBox(height: 12),
                const _DeveloperLiveUpdatePanel(),
              ],
              const SizedBox(height: 12),
              Text(
                '组件刷新依赖系统调度。部分厂商会延迟后台广播；重新打开 App '
                '或点上方「立即刷新组件」可恢复正常。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _refreshAll(BuildContext context) async {
    final dependencies = AppScope.of(context);
    await dependencies.todayWidget.sync();
    await dependencies.courseNotification.sync();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('桌面组件已刷新')));
  }

  /// 「添加到桌面」：系统 pin 请求，确认框由启动器弹。
  ///
  /// 不支持 pin 的桌面（部分 MIUI / 定制 ROM）直接给一句手动路径，不假装成功。
  Future<void> _addWidgetToHome(BuildContext context) async {
    const service = WidgetPinService();
    final status = await service.status();
    if (!context.mounted) return;
    if (status == null) {
      _toast(context, '桌面组件目前仅在 Android 提供');
      return;
    }
    if (!status.supported) {
      _toast(context, manualAddHint(status.manufacturer));
      return;
    }
    final kind = await showModalBottomSheet<WidgetProviderKind>(
      context: context,
      showDragHandle: true,
      builder: (_) => _WidgetPickerSheet(installed: status.installed),
    );
    if (kind == null || !context.mounted) return;
    final outcome = await service.requestPin(kind);
    if (!context.mounted) return;
    _toast(
      context,
      switch (outcome) {
        WidgetPinOutcome.requested => '请在桌面弹窗中确认添加',
        WidgetPinOutcome.unsupported ||
        WidgetPinOutcome.failed => manualAddHint(status.manufacturer),
        WidgetPinOutcome.unknownProvider => '这个组件暂不可用',
      },
    );
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setNotificationEnabled(
    BuildContext context,
    bool enabled,
  ) async {
    final dependencies = AppScope.of(context);
    if (enabled) {
      final status = await Permission.notification.request();
      if (!status.isGranted) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('需要通知权限才能显示课程实时通知')));
        return;
      }
    }
    await dependencies.settings.setCourseNotificationEnabled(enabled);
    await dependencies.courseNotification.sync();
  }

  Future<void> _setReminderLead(BuildContext context, int minutes) async {
    final dependencies = AppScope.of(context);
    await dependencies.settings.setCourseReminderLeadMinutes(minutes);
    await dependencies.courseNotification.sync();
  }

  Future<void> _setNearEndNotification(
    BuildContext context,
    bool enabled,
  ) async {
    final dependencies = AppScope.of(context);
    await dependencies.settings.setCourseNearEndNotificationEnabled(enabled);
    await dependencies.courseNotification.sync();
  }
}

class _DeveloperLiveUpdatePanel extends StatefulWidget {
  const _DeveloperLiveUpdatePanel();

  @override
  State<_DeveloperLiveUpdatePanel> createState() =>
      _DeveloperLiveUpdatePanelState();
}

class _DeveloperLiveUpdatePanelState extends State<_DeveloperLiveUpdatePanel> {
  Map<String, Object?> _status = const {};
  bool _busy = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    unawaited(_loadStatus());
  }

  Future<void> _loadStatus() async {
    final status = await AppScope.of(context).courseNotification.status();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _showPreview() async {
    final permission = await Permission.notification.request();
    if (!permission.isGranted || !mounted) return;
    setState(() => _busy = true);
    final shown = await AppScope.of(
      context,
    ).courseNotification.showDeveloperPreview();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await _loadStatus();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(shown ? '已发布测试 Live Update' : '系统未接受测试 Live Update'),
        ),
      );
  }

  Future<void> _openSettings() async {
    final opened = await AppScope.of(
      context,
    ).courseNotification.openPromotedSettings();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('无法打开实时动态设置')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sdk = _status['sdk_int']?.toString() ?? '未知';
    final permission = _status['notification_permission'] == true;
    final canPost = _status['can_post_promoted'] == true;
    final promotable = _status['promotable'] == true;
    final requestApi = _status['request_api'] == true;
    final promoted = _status['promoted'] == true;
    return _Panel(
      title: '开发者模式',
      children: [
        Text(
          '仅调试包可见。测试通知不依赖真实课表，也不受上课时间窗口限制。',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Android API $sdk\n'
          '通知权限 ${permission ? '已开启' : '未开启'}\n'
          '系统允许 ${canPost ? '是' : '否'}\n'
          '提升 API ${requestApi ? '可用' : '不可用'}\n'
          '可提升 ${promotable ? '是' : '否'}\n'
          '已提升 ${promoted ? '是' : '否'}',
          style: const TextStyle(fontSize: 11.5, height: 1.6),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy ? null : () => unawaited(_showPreview()),
            icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
            label: const Text('显示测试 Live Update'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_openSettings()),
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text('打开实时动态设置'),
          ),
        ),
      ],
    );
  }
}

/// 添加组件时选择形态。已添加过的形态标一下，避免用户重复加。
class _WidgetPickerSheet extends StatelessWidget {
  const _WidgetPickerSheet({required this.installed});

  final Set<WidgetProviderKind> installed;

  static IconData _iconOf(WidgetProviderKind kind) => switch (kind) {
    WidgetProviderKind.today => Icons.space_dashboard_rounded,
    WidgetProviderKind.todayList => Icons.view_list_rounded,
    WidgetProviderKind.next => Icons.menu_book_rounded,
    WidgetProviderKind.week => Icons.calendar_view_week_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              '选择组件',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          for (final kind in WidgetProviderKind.values)
            ListTile(
              leading: Icon(_iconOf(kind), color: AppColors.accentDeep(context)),
              title: Text(kind.label),
              subtitle: Text(kind.description),
              trailing: installed.contains(kind)
                  ? Text(
                      '已添加',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    )
                  : null,
              onTap: () => Navigator.of(context).pop(kind),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.accentDeep(context),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.accentDeep(context).withValues(alpha: 0.24),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '即将上课',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFFEDE9FF),
            ),
          ),
          SizedBox(height: 6),
          Text(
            '大学物理',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 21,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 12),
          Text(
            '08:00-09:40  第1-2节',
            style: TextStyle(fontSize: 11, color: Color(0xFFEDE9FF)),
          ),
          SizedBox(height: 2),
          Text(
            '四教 202',
            style: TextStyle(fontSize: 11, color: Color(0xFFEDE9FF)),
          ),
        ],
      ),
    );
  }
}

class _CountdownPanel extends StatefulWidget {
  const _CountdownPanel({required this.enabled});

  final bool enabled;

  @override
  State<_CountdownPanel> createState() => _CountdownPanelState();
}

class _CountdownPanelState extends State<_CountdownPanel> {
  late final TextEditingController _formatController;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _formatController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _formatController.text =
        AppScope.of(context).settings.widgetCountdownFormat;
  }

  @override
  void dispose() {
    _formatController.dispose();
    super.dispose();
  }

  Future<void> _applyStyle(WidgetCountdownStyle style) async {
    final dependencies = AppScope.of(context);
    await dependencies.settings.setWidgetCountdownStyle(style);
    await dependencies.todayWidget.sync();
  }

  Future<void> _applyFormat() async {
    final dependencies = AppScope.of(context);
    await dependencies.settings.setWidgetCountdownFormat(
      _formatController.text,
    );
    // 设置层会把不含 %s 的输入补成合法模板，回填一次让输入框和实际生效值一致。
    final normalized = dependencies.settings.widgetCountdownFormat;
    if (_formatController.text != normalized) {
      _formatController.text = normalized;
    }
    await dependencies.todayWidget.sync();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('格式已保存')));
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final style = settings.widgetCountdownStyle;
    final secondaryStyle = TextStyle(
      fontSize: 11.5,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
    return _Panel(
      title: '倒计时显示',
      children: [
        Text(
          '小组件只在课程开始、下课、课前窗口这些边界刷新，'
          '写死的分钟数在两次刷新之间会越偏越多，所以默认只显示'
          '「即将上课」「即将下课」这类状态标签。'
          '需要准确秒数时可切换到秒级倒计时：它由桌面自己走秒，'
          '休眠和后台清理都不影响，也不会额外唤醒 App。',
          style: secondaryStyle,
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Expanded(child: Text('显示方式')),
            DropdownButton<WidgetCountdownStyle>(
              value: style,
              underline: const SizedBox.shrink(),
              items: WidgetCountdownStyle.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(growable: false),
              onChanged: widget.enabled
                  ? (value) {
                      if (value != null) unawaited(_applyStyle(value));
                    }
                  : null,
            ),
          ],
        ),
        if (style == WidgetCountdownStyle.custom) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _formatController,
            enabled: widget.enabled,
            decoration: const InputDecoration(
              labelText: '自定义格式',
              hintText: WidgetCountdownStyle.defaultCustomFormat,
              helperText: '必须包含 %s，会被替换成 MM:SS 形式的剩余时间',
              isDense: true,
            ),
            onSubmitted: (_) => unawaited(_applyFormat()),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: widget.enabled ? () => unawaited(_applyFormat()) : null,
              child: const Text('保存格式'),
            ),
          ),
        ],
        if (!widget.enabled) ...[
          const SizedBox(height: 4),
          Text('倒计时样式目前仅在 Android 小组件生效。', style: secondaryStyle),
        ],
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < children.length; index += 1) ...[
            if (index > 0) const SizedBox(height: 8),
            children[index],
          ],
        ],
      ),
    );
  }
}
