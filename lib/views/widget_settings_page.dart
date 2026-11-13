import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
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
                    '提供「今日课程」「下一节」「本周课表」三种尺寸。'
                    '组件只读取本机上次同步的课表，不会在桌面后台登录教务。',
                    style: TextStyle(fontSize: 12.5, height: 1.55),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => unawaited(_refreshAll(context)),
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('立即刷新组件'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    defaultTargetPlatform == TargetPlatform.android
                        ? '添加方式：长按桌面空白处 → 小组件 → 梨课程。'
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
              _Panel(
                title: '课程实时通知',
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isAndroid && notificationEnabled,
                    onChanged: isAndroid
                        ? (value) =>
                              unawaited(_setNotificationEnabled(context, value))
                        : null,
                    title: const Text('显示课程实时通知'),
                    subtitle: const Text(
                      '上课前 25 分钟到下课前，在状态栏、锁屏和通知中心显示课程、教师、教室与剩余时间',
                    ),
                  ),
                  Text(
                    isAndroid
                        ? 'Android 没有统一的灵动岛接口；系统会把常驻通知显示为状态栏通知，部分厂商会在锁屏或顶部胶囊中突出显示。'
                        : '课程实时通知目前仅在 Android 提供。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ),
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
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.primaryDeep,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDeep.withValues(alpha: 0.24),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '周三 · 上课中',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFEDE9FF),
                ),
              ),
              Spacer(),
              Icon(Icons.auto_awesome_rounded, size: 16, color: Colors.white),
            ],
          ),
          SizedBox(height: 10),
          Text(
            '电力系统继电保护',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 22,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '14:00-15:35 · IV-101',
            style: TextStyle(fontSize: 12.5, color: Color(0xFFEDE9FF)),
          ),
          SizedBox(height: 10),
          LinearProgressIndicator(
            value: 0.42,
            minHeight: 4,
            borderRadius: BorderRadius.all(Radius.circular(4)),
            backgroundColor: Color(0x55FFFFFF),
            color: Colors.white,
          ),
        ],
      ),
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
