import 'app_text.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons, Colors;

import 'package:flutter_miuix/miuix.dart';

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
    final theme = MiuixTheme.of(context);
    return Positioned.fill(
      child: IgnorePointer(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: MiuixSnackbarDefaults.outerPadding,
              child: MiuixSurface(
                child: MiuixCard(
                  insideMargin: MiuixSnackbarDefaults.insideMargin,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.shield_outlined, color: theme.colors.primary),
                      SizedBox(width: MiuixSnackbarDefaults.insideMargin.left),
                      Expanded(
                        child: AppText(
                          screenshotPrivacyHintText,
                          style: theme.textStyles.body2.copyWith(
                            color: theme.colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                color: Colors.transparent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
