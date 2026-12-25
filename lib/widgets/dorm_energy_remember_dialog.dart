import 'package:flutter/material.dart';

import '../models/dorm_energy_memo.dart';
import 'app_dialog.dart';

/// 进入宿舍页面后询问是否添加到个人页面；返回 true 表示用户选择添加。
///
/// 选择「添加」后个人页会显示这间宿舍的电费摘要，并定期更新。
Future<bool> askRememberDormEnergy(
  BuildContext context, {
  required DormEnergyMemo memo,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    icon: Icons.bookmark_add_outlined,
    title: '添加到个人页面？',
    content: Text('在个人页显示 ${memo.roomLabel} 的余额，并定期更新。'),
    actions: [
      AppDialogAction(
        label: '暂不',
        onPressed: () => Navigator.of(context).pop(false),
      ),
      AppDialogAction(
        label: '添加',
        variant: AppDialogActionVariant.primary,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return result == true;
}
