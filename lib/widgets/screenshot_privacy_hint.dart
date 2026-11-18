import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 截屏时的隐私提醒。
///
/// 文案只说「可能包含」：App 读不到截图像素，只能按当前页面是否在展示学号、
/// 姓名、成绩来判断，所以不能写成「截图已包含」。
const String screenshotPrivacyHintText = '截图可能包含学号、姓名或成绩，请谨慎分享';

OverlayEntry? _entry;
Timer? _timer;

/// 在**顶部**弹一条提示，几秒后自动消失。
///
/// 刻意不用 SnackBar：Android 14 起，系统在应用注册了截屏回调后，会在**屏幕
/// 底部**自己弹一条「XX 获取了截图动作」的系统提示，两条挤在同一位置时我们的
/// 文案会被完全盖住。放到顶部既避开它，也不会随页面滚动。
void showScreenshotPrivacyHint(BuildContext context) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  // 连续截图只保留最新一条。
  _dismiss();
  final entry = OverlayEntry(
    builder: (context) => const _ScreenshotHintBanner(),
  );
  _entry = entry;
  overlay.insert(entry);
  _timer = Timer(const Duration(seconds: 4), _dismiss);
}

void _dismiss() {
  _timer?.cancel();
  _timer = null;
  _entry?.remove();
  _entry = null;
}

class _ScreenshotHintBanner extends StatelessWidget {
  const _ScreenshotHintBanner();

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 10;
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      // 提示只是告知，不该截走点击。
      child: IgnorePointer(
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: AppColors.accentDeep(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    screenshotPrivacyHintText,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
