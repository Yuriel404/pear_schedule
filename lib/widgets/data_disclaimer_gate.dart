import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/exam_score_disclaimer.dart';
import '../views/consent_document_page.dart';

/// 页面级的免责声明：首次进入自动展示一次，之后不再自动弹。
///
/// 为什么不阻断：考试信息与成绩查询本身就是数据展示页，未同意就把用户挡在
/// 门外，等于让他连「这页长什么样」都看不到。这里只做首次告知，用户直接关闭
/// 也能继续使用；真正的使用前提（例如在线咨询发布内容）才需要强制同意。
///
/// [storageKey] 按页面分开传，两个页面各自记录，互不影响。
Future<void> maybeShowDataDisclaimer(
  BuildContext context, {
  required String storageKey,
  required String title,
  required String content,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(storageKey) == true) return;
  } catch (_) {
    // 读不到存档就照常展示：声明不能因为本地存储异常被跳过。
  }
  if (!context.mounted) return;
  final result = await showConsentDocumentPage(
    context,
    title: title,
    subtitle: dataDisclaimerSubtitle,
    content: content,
    acceptLabel: '我已了解',
    declineLabel: '关闭',
    allowDontRemind: true,
    dontRemindTitle: '不再提示',
    dontRemindDescription: '下次进入不再自动展示；清除应用数据后会重新展示',
  );
  if (result == null || !result.accepted || !result.dontRemind) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(storageKey, true);
  } catch (_) {
    // 写入失败只影响下次是否再次提醒，不阻塞使用。
  }
}
