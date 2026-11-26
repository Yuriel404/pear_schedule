import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/dorm_energy_disclaimer.dart';
import '../data/exam_score_disclaimer.dart';
import '../views/consent_document_page.dart';

/// 是否已同意宿舍电费的授权与免责声明。
///
/// 与考试、成绩的两个免责声明不同，这里做成**阻断式**：电费功能会使用统一
/// 身份认证凭据访问一卡通，并把用户导向外部收款页面。不同意就不进入该功能，
/// 其余功能不受影响。
const String dormEnergyDisclaimerStorageKey =
    'dorm_energy_disclaimer_accepted_v1';

/// 展示一次电费声明，返回是否同意。
///
/// 已同意过则直接返回 true，不弹页面。
Future<bool> ensureDormEnergyDisclaimer(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(dormEnergyDisclaimerStorageKey) == true) return true;
  } catch (_) {
    // 读不到存档时照常展示：声明不能因为本地存储异常被跳过。
  }
  if (!context.mounted) return false;
  final result = await showConsentDocumentPage(
    context,
    title: dormEnergyDisclaimerTitle,
    subtitle: dataDisclaimerSubtitle,
    appBarTitle: '授权说明',
    content: dormEnergyDisclaimerText,
    acceptLabel: '同意并继续',
    declineLabel: '不同意并退出',
  );
  final accepted = result?.accepted == true;
  if (!accepted) return false;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(dormEnergyDisclaimerStorageKey, true);
  } catch (_) {
    // 写入失败只影响下次是否再次展示，不阻塞使用。
  }
  return true;
}
