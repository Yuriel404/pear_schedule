/// 后台检查相关**用户可见文案的唯一来源**。
///
/// 提醒设置页的"最近检查"一行、检查记录页的每条标题、点「立即检查」后的提示，
/// 说的都是同一件事，所以措辞必须从一处出：否则两处会慢慢长歪，用户看到同一
/// 次检查在不同页面有不同说法。
library;

import 'background_sync_state.dart';

/// 一次检查的结果串（接在时间后面）。
///
/// - 成功：`检查成功 · 暂无更新` / `检查成功 · 新增考试 2 项 · 新增成绩 1 项`
/// - 失败：直接给一句带下一步动作的说明，如 `网络连接失败，请检查网络后重试`
String backgroundSyncResultText(
  BackgroundSyncFailure failure,
  int newExams,
  int newScores,
) {
  if (failure != BackgroundSyncFailure.none) {
    return backgroundSyncFailureText(failure);
  }
  return '检查成功 · ${backgroundSyncUpdateText(newExams, newScores)}';
}

/// 这次查到了什么（成功时用）：
/// `暂无更新` / `新增考试 2 项` / `新增考试 2 项 · 新增成绩 1 项`
String backgroundSyncUpdateText(int newExams, int newScores) {
  final parts = <String>[
    if (newExams > 0) '新增考试 $newExams 项',
    if (newScores > 0) '新增成绩 $newScores 项',
  ];
  return parts.isEmpty ? '暂无更新' : parts.join(' · ');
}

/// 点「立即检查」跑完之后的提示（SnackBar）：
/// `检查完成，暂无更新` / `检查完成，发现新考试 2 项、新成绩 1 项`
///
/// 与 [backgroundSyncResultText] 的差别只在语境：这里是"刚做完一次动作"的口吻，
/// 所以用「发现」，并列项之间用顿号而不是间隔号。
String backgroundSyncOutcomeText(
  BackgroundSyncFailure failure,
  int newExams,
  int newScores,
) {
  if (failure != BackgroundSyncFailure.none) {
    return backgroundSyncFailureText(failure);
  }
  final parts = <String>[
    if (newExams > 0) '新考试 $newExams 项',
    if (newScores > 0) '新成绩 $newScores 项',
  ];
  return parts.isEmpty ? '检查完成，暂无更新' : '检查完成，发现${parts.join('、')}';
}

/// 没查出结果的原因，**带上"接下来该做什么"**。
///
/// 这里宁可啰嗦也不写"未知错误"：后台任务没有界面，用户唯一的抓手就是这句话。
String backgroundSyncFailureText(BackgroundSyncFailure failure) =>
    switch (failure) {
      // 成功的情况由上面两个函数处理，这里只为让 switch 穷尽。
      BackgroundSyncFailure.none => '检查成功',
      BackgroundSyncFailure.disabled => '后台检查未开启，请先启用至少一项检查',
      BackgroundSyncFailure.signedOut => '当前未登录，请重新登录后再试',
      BackgroundSyncFailure.sessionUnavailable => '无法恢复登录状态，请打开应用重新登录',
      BackgroundSyncFailure.network => '网络连接失败，请检查网络后重试',
      BackgroundSyncFailure.server => '教务系统暂时不可用，请稍后重试',
      BackgroundSyncFailure.parse => '无法解析教务系统返回的数据，请稍后重试',
      BackgroundSyncFailure.missingSemester => '尚未获取学期信息，请先打开一次课表',
      BackgroundSyncFailure.timeout => '检查超时，请稍后重试',
      BackgroundSyncFailure.unknown => '检查失败，请稍后重试',
    };
