import 'package:flutter/material.dart';

import '../data/dorm_energy_disclaimer.dart';
import '../data/exam_score_disclaimer.dart';
import 'feature_disclaimer_gate.dart';

/// 是否已同意宿舍电费的授权与免责声明。
///
/// 与考试、成绩的两个免责声明不同，这里做成**阻断式**：电费功能会使用统一
/// 身份认证凭据访问一卡通，并把用户导向外部收款页面。不同意就不进入该功能，
/// 其余功能不受影响。
const String dormEnergyDisclaimerStorageKey =
    'dorm_energy_disclaimer_accepted_v1';

/// 展示一次电费声明，返回是否同意。
///
/// 已同意过则直接返回 true，不弹页面；没有「不再提醒」选项，同意即长期有效。
/// 读档与写档的顺序见 [ensureFeatureDisclaimer]——同意后本次一定放行，不因
/// 写盘失败被拦回。
Future<bool> ensureDormEnergyDisclaimer(BuildContext context) {
  return ensureFeatureDisclaimer(
    context,
    storageKey: dormEnergyDisclaimerStorageKey,
    title: dormEnergyDisclaimerTitle,
    subtitle: dataDisclaimerSubtitle,
    appBarTitle: '授权说明',
    content: dormEnergyDisclaimerText,
    acceptLabel: '同意并继续',
    declineLabel: '不同意并退出',
  );
}
