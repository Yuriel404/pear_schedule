import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../models/remote_notice.dart';
import 'update_dialog.dart';

/// 拉起统一的「发现新版本」弹窗。
///
/// 启动自动提示、个人页右上角胶囊、「关于 → 检查更新」三个入口都走这里，因为它们
/// 读的是同一份远端指针，也必须共用同一把锁：两处各自 `showDialog` 会在同一时刻
/// 叠出两层一模一样的弹窗。锁的释放、展示后的「这一版已提示过」标记都收在这一个
/// 函数里，调用方只管"我拿到了一条更新"。
///
/// [trigger] 只用于诊断日志，写明是从哪个入口打开的，排查"弹窗是谁弹的"时有用。
Future<void> showAppUpdatePrompt(
  BuildContext context,
  RemoteUpdate update, {
  required String trigger,
}) async {
  final dependencies = AppScope.of(context);
  final notices = dependencies.notices;
  // 抢不到锁说明已经有一个在展示：保持当前界面不动，也不叠第二层。
  if (!notices.beginUpdatePrompt()) return;
  dependencies.diagnostics.addAction('打开更新弹窗', detail: trigger);
  notices.pendingUpdate ??= update;
  try {
    await showUpdateDialog(
      context,
      update: update,
      onInstall: notices.canInstall ? notices.installPendingUpdate : null,
      downloadProgress: notices.downloadProgress,
      onOpenLink: (url) => dependencies.links.open(url),
    );
    if (!context.mounted) return;
    await notices.markUpdateShown();
  } finally {
    notices.endUpdatePrompt();
  }
}
