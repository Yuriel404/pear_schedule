/// 数据收集与政策的文案、弹窗，**集中一处**。
///
/// 两处入口共用它：启动时的《使用协议与隐私政策》弹窗（`root_page.dart`）与
/// 设置页的「数据收集与隐私政策」二级页。分散写必然出现「弹窗里说的」和
/// 「设置里写的」不一致，而这在合规上等同于没说清。
///
/// 措辞上刻意避开两个说法：
/// - 不用「隐私政策变更」：那描述的是政策文本的更新事件，用户会以为要点开看新
///   条款，和「要不要允许收集」是两件事；
/// - 不用「信息收集」：术语化且偏负面，用户看到「收集」二字容易直接拒绝，
///   而实际上这一步是 opt-in、拒绝也完全不影响使用。
library;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';

/// 设置页开关的标题与说明。
const String dataCollectionSwitchTitle = '允许数据收集';
const String dataCollectionSwitchDescription = '不包含隐私信息的匿名使用情况，用于改进应用';

/// 隐私政策地址（随包内置一份常量，用系统浏览器打开）。
///
/// 放常量而不是散在界面里：政策地址属于「说出去就不好改」的承诺，集中一处便于
/// 核对与替换。
const String privacyPolicyUrl = 'https://m.njust.store/privacy.html';

/// 使用协议条款（原文照旧，仅把「点击同意并继续」那句改掉——现在有多个按钮）。
const String _agreementBody =
    '一、使用协议\n'
    '1. 本应用为非官方课程表工具，仅用于个人学习信息查询、整理与展示，不代表学校或任何官方机构。\n'
    '\n'
    '2. 为实现登录、课表、成绩、考试安排等功能，本应用可能在本地处理和保存你主动输入的账号、密码与登录会话凭据（用于下次启动免重复登录），以及学校系统返回的姓名、学号、课表、成绩、考试安排等信息。\n'
    '\n'
    '3. 上述数据默认仅用于本应用内的登录验证、信息展示、缓存和个性化设置，不会主动上传至开发者服务器；但版本检测、图片加载及学校系统访问等功能会产生必要的网络请求。\n'
    '\n'
    '4. 本应用展示的数据来源于学校相关系统或用户自行输入内容，开发者不保证数据始终实时、完整或绝对准确，请以学校官方通知和系统信息为准。\n'
    '\n'
    '5. 因学校系统调整、统一认证策略变化、接口失效、网络异常、验证码机制、第三方资源问题或不可抗力导致的功能异常、登录失败或数据缺失，本应用不承担责任。\n'
    '\n'
    '6. 用户应妥善保管个人账号、密码及设备安全。因用户自行泄露账号、借用他人账号、在不安全环境中使用或进行不当操作造成的后果，由用户自行承担。\n'
    '\n'
    '7. 用户不得利用本应用从事任何违法违规行为，不得破坏、绕过或滥用学校相关系统及本应用功能。';

/// 启动时的《使用协议与隐私政策》弹窗正文。
///
/// 协议与数据收集**放在同一个弹窗里**：分成两个弹窗时，用户启动一次要点两次
/// 「同意」，体验上是纯粹的打扰。但两者在按钮上仍然分开表达——同意协议不等于
/// 同意收集。
///
/// 数据收集这里只写一句话：弹窗的作用是让人做出选择，而不是让人读完一份文档；
/// 完整说明放在隐私政策网页（[privacyPolicyUrl]）里维护，应用内不再重复一份，
/// 免得两处说法迟早对不上。
/// 弹窗正文：从开头一直到「具体内容请参阅」，后面紧跟一个可点的《隐私政策》。
///
/// 拆成 head / tail 两段而不是一整串，是因为「隐私政策」四个字要做成行内链接：
/// 只有把链接前后的文本分开，渲染时才能在中间插入可点击的 [WidgetSpan]。
const String policyBodyHead =
    '请在使用本应用前阅读并了解以下内容。\n'
    '\n'
    '$_agreementBody\n'
    '\n'
    '二、数据收集\n'
    '经你同意后，我们会收集不包含隐私信息的匿名使用情况，'
    '用于定位问题、改进功能与优化使用体验。'
    '具体内容请参阅';

/// 用户在政策弹窗里做出的选择。
enum PolicyDecision {
  /// 不同意协议——应用将退出（与旧版行为一致）。
  declined,

  /// 同意协议，但不允许数据收集。
  agreedWithoutData,

  /// 同意协议，并允许数据收集。
  agreedWithData,
}

/// 启动时展示《使用协议与隐私政策》。
///
/// 交互形式是「协议正文 + 两个复选框 + 同意并继续」：
/// - 第一个复选框是接受使用协议，**不勾选则按钮不可点**——这才是「明确同意」；
/// - 第二个复选框是参加用户体验改进计划（即数据收集），**可选**：不勾选照样能
///   正常使用全部功能。
/// 两个复选框都**默认不勾选**：预勾选在《个人信息保护法》与 GDPR 下都等于没有
/// 取得同意，必须由用户主动勾选，所以这里一律从 false 起。
///
/// 不可点击遮罩关闭：这是一次必须做出的选择。
Future<PolicyDecision> showPolicyDialog(BuildContext context) async {
  final decision = await showDialog<PolicyDecision>(
    context: context,
    barrierDismissible: false,
    builder: (context) => const _PolicyDialog(),
  );
  // 理论上不会走到 null（不可点遮罩关闭），兜底按「不同意」处理最保守。
  return decision ?? PolicyDecision.declined;
}

/// 协议弹窗本体。
///
/// 单独做成 StatefulWidget（而不是在 [showPolicyDialog] 里用 StatefulBuilder）：
/// 正文需要一个**长期持有**的 [ScrollController] 来挂常显滚动条，函数式写法
/// 没有地方在弹窗关闭时 dispose 它。
class _PolicyDialog extends StatefulWidget {
  const _PolicyDialog();

  @override
  State<_PolicyDialog> createState() => _PolicyDialogState();
}

class _PolicyDialogState extends State<_PolicyDialog> {
  final ScrollController _scrollController = ScrollController();
  bool _acceptedAgreement = false;
  bool _joinedImprovement = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 系统返回键也不能关掉它：这是必须明确做出的一次选择。允许返回的话，
    // 弹窗会以 null 收场（被当成「不同意」），用户没做任何决定就被推进
    // 「不同意并退出」的结局——那正是很多人反馈的「怎么点都提示未同意」。
    return PopScope(
      canPop: false,
      child: Dialog.fullscreen(
        backgroundColor: AppColors.card(context),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.privacy_tip_outlined,
                      color: AppColors.accentDeep(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '使用协议与隐私政策',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, thickness: 0.5),
              Expanded(
                child: ScrollbarTheme(
                  data: ScrollbarThemeData(
                    thickness: const WidgetStatePropertyAll(5.0),
                    radius: const Radius.circular(3),
                    thumbColor: WidgetStatePropertyAll(
                      AppColors.accentDeep(context).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: policyBodyHead),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: _buildPolicyLink(context),
                            ),
                            const TextSpan(text: '。'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 0.5),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildPolicyCheckbox(
                      title: '我已阅读并接受《使用协议与隐私政策》',
                      value: _acceptedAgreement,
                      onChanged: (value) =>
                          setState(() => _acceptedAgreement = value),
                    ),
                    _buildPolicyCheckbox(
                      title: '参加用户体验改进计划',
                      subtitle:
                          '可选。收集不包含隐私信息的匿名使用情况用于改进应用；'
                          '可随时在设置中修改偏好',
                      value: _joinedImprovement,
                      onChanged: (value) =>
                          setState(() => _joinedImprovement = value),
                    ),
                    if (!_acceptedAgreement)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Text(
                          '请先勾选上方协议，再点「同意并继续」',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(
                              context,
                            ).pop(PolicyDecision.declined),
                            child: const Text('不同意并退出'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _acceptedAgreement
                                ? () => Navigator.of(context).pop(
                                    _joinedImprovement
                                        ? PolicyDecision.agreedWithData
                                        : PolicyDecision.agreedWithoutData,
                                  )
                                : null,
                            child: const Text('同意并继续'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹窗里的一个复选框（方框 + 标题 + 可选说明）。
  ///
  /// 不用 [CheckboxListTile]：它带固定的最小高度与内边距，两个选项之间会空出
  /// 一大块，看起来像没排完。这里自己排——**整行可点**（手机上好按），行高跟着
  /// 文字走，选项之间的间距由各自的 [Padding] 控制，紧凑但不挤。
  Widget _buildPolicyCheckbox({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Checkbox 内部自带 Center，放进固定尺寸里就能和首行文字对齐；
            // shrinkWrap + compact 收掉 Material 默认的 48dp 触摸热区，避免
            // 方框看起来"浮"在文字左边。
            SizedBox(
              width: 28,
              height: 28,
              child: Checkbox(
                value: value,
                onChanged: (checked) => onChanged(checked ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                activeColor: AppColors.accentDeep(context),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                // 与方框的视觉基线对齐：文字比方框矮一点。
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 弹窗正文里的行内链接：《隐私政策》。
///
/// 用 [AppScope] 里的 links 打开（与设置页那个「隐私政策」入口同一套逻辑），
/// 点击后交给系统浏览器，不会把用户困在弹窗里。
///
/// WidgetSpan 的 child 是独立 widget，拿不到外层 TextSpan 的样式，因此这里显式
/// 按正文样式取字号再叠加颜色与下划线，保证和周围文字看起来是一句话。
Widget _buildPolicyLink(BuildContext context) {
  final baseStyle = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
  return GestureDetector(
    onTap: () => AppScope.of(context).links.open(privacyPolicyUrl),
    child: Text(
      '《隐私政策》',
      style: baseStyle.copyWith(
        color: AppColors.accentDeep(context),
        fontWeight: FontWeight.w600,
        decoration: TextDecoration.underline,
        decorationColor: AppColors.accentDeep(context),
      ),
    ),
  );
}

/// 数据收集的**详细内容不在应用内展开**：
/// - 启动弹窗只写一句话，并给一个指向 [privacyPolicyUrl] 的行内链接；
/// - 完整说明放在隐私政策网页里维护，作为可长期查阅的权威版本。应用内不再保留
///   第二份，免得两处说法迟早不一致。
