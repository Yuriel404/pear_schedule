import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// 给读屏用户播报一条「没有对应可见焦点变化」的状态。
///
/// 只在系统开启无障碍导航时播报，避免普通用户被额外的 TalkBack 事件打扰；
/// 可见的 SnackBar / Toast 已经会被读屏拾取，这里用于切周、同步完成这类
/// 只改了内容、没有抢焦点的状态变化。
void announceForA11y(
  BuildContext context,
  String message, {
  Assertiveness assertiveness = Assertiveness.polite,
}) {
  if (!MediaQuery.accessibleNavigationOf(context)) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
      assertiveness: assertiveness,
    ),
  );
}
