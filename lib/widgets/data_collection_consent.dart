/// 数据收集（Microsoft Clarity + Google Firebase）的文案与弹窗，**集中一处**。
///
/// 两个入口共用它：首次启动的询问弹窗（`root_page.dart`）与设置页的开关
/// （`settings_page.dart`）。分散写必然出现「弹窗里说的」和「设置里写的」不一致，
/// 而这在合规上等同于没说清，所以统一放在这里。
///
/// 措辞上刻意避开两个说法：
/// - 不用「隐私政策变更」：那描述的是政策文本的更新事件，用户会以为要点开
///   看新条款，和「要不要允许收集」是两件事；
/// - 不用「信息收集」：术语化且偏负面，用户看到「收集」二字容易直接拒绝，
///   而实际上这一步是 opt-in、拒绝也完全不影响使用。
library;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 设置页开关的标题与一句话说明。
const String dataCollectionSwitchTitle = '允许数据收集';
const String dataCollectionSwitchDescription = '匿名使用统计与崩溃信息，用于改进应用';

/// 隐私政策地址（随包内置一份常量，用系统浏览器打开）。
///
/// 放常量而不是散在界面里：政策地址属于「说出去就不好改」的承诺，
/// 集中一处便于核对与替换。
const String privacyPolicyUrl = 'https://m.njust.store/privacy.html';

/// 首次启动询问弹窗的正文。
const String _askBody =
    '是否允许我们收集匿名的使用数据与崩溃信息？\n'
    '\n'
    '· 崩溃与异常信息（Google Firebase）：崩溃时的堆栈、应用版本与设备信息\n'
    '· 使用统计（Google Firebase）：页面与功能的使用情况\n'
    '· 操作轨迹与页面截图（Microsoft Clarity）：用于发现哪里点不动、哪里不好用\n'
    '\n'
    '这些数据用于定位崩溃、改进功能与界面，不包含你的学号、密码、课表与成绩内容。\n'
    '\n'
    '默认关闭，拒绝也不影响任何功能的使用；你可以随时在「设置 → 隐私」里更改，'
    '或在那里查看完整的隐私政策。';

/// 「数据收集」部分的完整正文。
///
/// 设置页的「数据收集说明」弹窗与《隐私政策》页共用同一份文本，避免两处说法
/// 不一致。小标题用【】而不是「一、二、三」：它会被整段嵌进政策页的章节里，
/// 自带编号会和外层章节号打架。
const String dataCollectionDetailsBody =
    '为了定位崩溃、改进功能与界面，梨课程可以收集以下匿名数据。默认关闭，'
    '只有你明确点过「允许」之后才会开始。\n'
    '\n'
    '【收集什么】\n'
    '· 崩溃与异常信息（Google Firebase Crashlytics）：崩溃时的调用堆栈、所在页面、'
    '应用版本、设备型号与系统版本。\n'
    '· 使用统计（Google Firebase Analytics）：页面打开与功能使用次数、会话时长、'
    '应用版本、设备信息与大致地区（由 IP 推断）。\n'
    '· 交互行为记录（Microsoft Clarity）：页面上的点击、滑动等操作轨迹与页面截图，'
    '以会话回放的形式用于排查交互问题。\n'
    '\n'
    '【用来做什么】\n'
    '· 复现并修复崩溃与卡顿；\n'
    '· 了解哪些功能常用、哪些流程容易卡住，据此改进界面与交互。\n'
    '这些数据不会用于广告投放，也不会出售给任何第三方。\n'
    '\n'
    '【不会收集什么】\n'
    '· 你的学号、密码与教务系统会话凭据；\n'
    '· 课表、成绩、考试安排的具体内容；\n'
    '· 你填写的备注、自定义课程与选择的图片。\n'
    '\n'
    '【由谁处理】\n'
    '数据分别由 Microsoft Clarity 与 Google Firebase 处理，受其各自的隐私政策约束。\n'
    '\n'
    '【你的选择】\n'
    '· 默认关闭；拒绝授权同样可以正常使用全部功能。\n'
    '· 可随时在「设置 → 隐私 → 允许数据收集」中开启或关闭，关闭后立即停止采集。\n'
    '· 已经上报的数据无法撤回或删除，这一点我们如实说明。';

/// 首次启动时询问是否允许数据收集。返回 true 表示用户点了「允许」。
///
/// 不可点击遮罩关闭：这必须是一个明确的选择。返回 false 与「暂不开启」等价，
/// 都会记成「已经问过」，之后不再打扰。
Future<bool> askDataCollectionConsent(BuildContext context) async {
  final allowed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return AlertDialog(
        backgroundColor: AppColors.card(context),
        title: const Text('帮助我们改进梨课程'),
        content: const SingleChildScrollView(child: Text(_askBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            // 用「暂不开启」而不是「拒绝」：拒绝听起来像「不给你用」，
            // 而实际只是这次不上报数据，功能一切照旧。
            child: const Text('暂不开启'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('允许'),
          ),
        ],
      );
    },
  );
  return allowed ?? false;
}

/// 展示「收集哪些数据、用来做什么、如何关闭」的完整说明。
Future<void> showDataCollectionDetailsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) {
      return AlertDialog(
        backgroundColor: AppColors.card(context),
        title: const Text('数据收集说明'),
        content: const SingleChildScrollView(
          child: Text(dataCollectionDetailsBody),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      );
    },
  );
}
