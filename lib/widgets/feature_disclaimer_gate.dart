import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../views/consent_document_page.dart';

/// 功能级免责声明的统一门控：查存档 → 展示阅读页 → 记录同意。
///
/// 考试信息、成绩查询、宿舍电费、师生服务平台四处原本各写一份相同的「读键 /
/// 弹页 / 写键」样板，差异只在文案、以及是否拦下用户。这里把样板收成一处，
/// 各调用点只传自己的键与文案。
///
/// 返回值是「本次是否可以使用该功能」：存档里已同意过，或用户在阅读页点了
/// 同意，都为 `true`；点不同意、直接返回、关闭，都为 `false`。**要不要因此
/// 拦住用户由调用方决定**——考试与成绩是告知性质，忽略返回值即可。
///
/// ## 为什么「放行」不取决于写盘结果
///
/// 曾经出现过「用户点了同意，应用仍反复提示未同意、无法使用」的故障（修复见
/// 提交 `ef31482`）：当时同意与否由「写盘 + 回读」的最终结果决定，写盘成功
/// 而回读失败，界面就停在未同意页面上，存档里却已有同意标记、弹窗不再出现，
/// 用户怎么点都出不来。
///
/// 这里的顺序是**先定结论、再落盘**：用户点同意即本次放行，写盘只决定「下次
/// 还要不要问」。写盘失败最多让用户下次再看到一次声明，不会把人挡在功能门外。
/// 改动这个函数时请不要把返回值改成再读一次存档的结果。
Future<bool> ensureFeatureDisclaimer(
  BuildContext context, {
  required String storageKey,
  required String title,
  required String content,
  String? subtitle,
  String appBarTitle = '免责声明',
  String acceptLabel = '同意并继续',
  String declineLabel = '不同意并退出',
  bool allowDontRemind = false,
  String dontRemindTitle = '不再提醒',
  String? dontRemindDescription,
}) async {
  if (await _accepted(storageKey)) return true;
  // 页面已经销毁就没法再展示声明。这里只能按「未同意」返回，调用方不得因此
  // 把用户关在提示页上——那时页面本身也已经不在了。
  if (!context.mounted) return false;
  final result = await showConsentDocumentPage(
    context,
    title: title,
    subtitle: subtitle,
    appBarTitle: appBarTitle,
    content: content,
    acceptLabel: acceptLabel,
    declineLabel: declineLabel,
    allowDontRemind: allowDontRemind,
    dontRemindTitle: dontRemindTitle,
    dontRemindDescription: dontRemindDescription,
  );
  if (result == null || !result.accepted) return false;

  // 没有「不再提醒」选项时，同意本身就是长期同意（宿舍电费页就是这样）。
  final remember = allowDontRemind ? result.dontRemind : true;
  if (remember) await _remember(storageKey);
  return true;
}

/// 读存档是否已同意。
///
/// 读不到、读抛异常、存档值类型不对，一律按「未同意」处理：声明不能因为本地
/// 存储异常被跳过，也不能反过来把用户当成已同意。
Future<bool> _accepted(String storageKey) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(storageKey) == true;
  } catch (error) {
    debugPrint('[disclaimer] 读取同意状态失败，按未同意处理：$error');
    return false;
  }
}

/// 写入同意标记。失败只影响下次是否再问一次，因此吞掉异常。
Future<void> _remember(String storageKey) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(storageKey, true);
  } catch (error) {
    debugPrint('[disclaimer] 写入同意状态失败，下次会再询问一次：$error');
  }
}
