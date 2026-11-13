import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/bottom_safe_area.dart';

/// 桌面小组件与 iPhone 实时活动设置。
class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dependencies = AppScope.of(context);
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    return ListenableBuilder(
      listenable: dependencies.settings,
      builder: (context, _) {
        final liveActivityEnabled = dependencies.settings.liveActivityEnabled;
        return Scaffold(
          appBar: AppBar(
            title: const Text('桌面组件与实时活动'),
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
                        : 'iOS 桌面组件需要 WidgetKit 扩展，当前版本先提供锁屏实时活动。',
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
                title: 'iPhone 灵动岛与锁屏',
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isIos && liveActivityEnabled,
                    onChanged: isIos
                        ? (value) {
                            unawaited(
                              dependencies.settings.setLiveActivityEnabled(
                                value,
                              ),
                            );
                            unawaited(dependencies.liveActivity.sync());
                          }
                        : null,
                    title: const Text('显示课程实时活动'),
                    subtitle: const Text('上课前 1 小时到下课前，在灵动岛 / 锁屏显示课程、教室和倒计时'),
                  ),
                  Text(
                    isIos
                        ? '首次开启后，iOS 会按系统设置决定是否允许显示。'
                        : '该能力仅在 iPhone 且系统支持灵动岛 / 实时活动时生效。',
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
    await dependencies.liveActivity.sync();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('桌面组件已刷新')));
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
