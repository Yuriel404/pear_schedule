import 'package:flutter/material.dart';

/// 截屏时的隐私提醒。
///
/// 文案只说「可能包含」：App 读不到截图像素，只能按当前页面是否在展示学号、
/// 姓名、成绩来判断，所以不能写成「截图已包含」。
const String screenshotPrivacyHintText = '截图可能包含学号、姓名或成绩，请谨慎分享';

/// 弹一条底部提示（几秒后自动消失，不打断操作）。
void showScreenshotPrivacyHint(BuildContext context) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text(screenshotPrivacyHintText),
        duration: Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
}
