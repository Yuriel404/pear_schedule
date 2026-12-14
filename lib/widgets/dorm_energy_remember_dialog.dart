import 'package:flutter/material.dart';

import '../models/dorm_energy_memo.dart';
import 'app_dialog.dart';

/// 查询成功后询问是否记住宿舍；返回 true 表示用户选择记住。
///
/// 不等到按返回键才问：查完立即问，用户不会在离开前忘记。选择「记住」后
/// 应用中心会直接进入对应校区的详情页，卡片副标题也会显示这间宿舍的余额。
Future<bool> askRememberDormEnergy(
  BuildContext context, {
  required DormEnergyMemo memo,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    icon: Icons.bookmark_add_outlined,
    title: '记住该宿舍？',
    content: Text('以后打开「宿舍电费」会直接显示 ${memo.roomLabel} 的余额与用电记录。'),
    actions: [
      AppDialogAction(
        label: '暂不',
        onPressed: () => Navigator.of(context).pop(false),
      ),
      AppDialogAction(
        label: '记住',
        variant: AppDialogActionVariant.primary,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return result == true;
}
