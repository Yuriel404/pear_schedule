/// 数据收集与政策的文案、弹窗，**集中一处**。
///
/// 两处入口共用它：启动时的《使用协议与隐私政策》（`root_page.dart`）与
/// 设置页的「数据收集与隐私政策」二级页。分散写必然出现「弹窗里说的」和
/// 「设置里写的」不一致，而这在合规上等同于没说清。
///
/// 启动协议复用「师生服务平台」的进入式协议页（[ConsentDocumentPage]），
/// 不再用 `Dialog`：它原来是一个全屏对话框，状态栏被遮罩压灰、系统返回键
/// 也被 `PopScope` 吞掉；换成路由页后，标题栏、状态栏与返回行为都与
/// 师生服务平台的免责声明一致。
library;

import 'package:flutter/material.dart';

import '../app/app_scope.dart';
import '../views/consent_document_page.dart';

/// 设置页开关的标题与说明。
const String dataCollectionSwitchTitle = '允许数据收集';
const String dataCollectionSwitchDescription = '不包含隐私信息的匿名使用情况，用于改进应用';

/// 隐私政策地址（随包内置一份常量，用系统浏览器打开）。
const String privacyPolicyUrl = 'https://m.njust.store/privacy.html';

/// 使用协议条款。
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

/// 启动时的《使用协议与隐私政策》正文。
///
/// 协议与数据收集放在同一页：用户启动一次只需读一次、点一次「同意」；
/// 但数据收集仍是独立的 `Checkbox`，不勾选也能正常使用全部功能。
/// 完整说明放在隐私政策网页里维护，应用内只保留本页与底部入口。
const String policyBodyHead =
    '请在使用本应用前阅读并了解以下内容。\n'
    '\n'
    '$_agreementBody\n'
    '\n'
    '二、数据收集\n'
    '经你同意后，我们会收集不包含隐私信息的匿名使用情况，'
    '用于定位问题、改进功能与优化使用体验。'
    '具体内容请参阅《隐私政策》。';

/// 用户在政策页里做出的选择。
enum PolicyDecision {
  /// 点了「不同意并退出」。
  declined,

  /// 直接返回或关闭页面：本次没做决定，停留在「请先同意」页面。
  deferred,

  /// 同意协议，但不允许数据收集。
  agreedWithoutData,

  /// 同意协议，并允许数据收集。
  agreedWithData,
}

/// 以「师生服务平台」同款进入式协议页展示《使用协议与隐私政策》。
///
/// 交互与 [showConsentDocumentPage] 一致：
/// - 正文必须滑到底，「同意并继续」才可用；
/// - 底部可勾选「参加用户体验改进计划」，默认不勾选；
/// - 点「不同意并退出」返回 [PolicyDecision.declined]；
/// - 点标题栏关闭或系统返回返回 [PolicyDecision.deferred]，调用方不应把
///   「没做决定」当成拒绝。
Future<PolicyDecision> showPolicyDialog(BuildContext context) async {
  final result = await showConsentDocumentPage(
    context,
    title: '使用协议与隐私政策',
    subtitle: '请完整阅读以下内容；同意后即可使用本应用',
    appBarTitle: '使用协议',
    content: '$policyBodyHead\n\n《隐私政策》：$privacyPolicyUrl',
    acceptLabel: '同意并继续',
    declineLabel: '不同意并退出',
    allowDontRemind: true,
    dontRemindTitle: '参加用户体验改进计划',
    dontRemindDescription:
        '可选。收集不包含隐私信息的匿名使用情况用于改进应用；'
        '可随时在设置中修改偏好。',
    footerLinkLabel: '查看《隐私政策》',
    onFooterLinkTap: () => AppScope.of(context).links.open(privacyPolicyUrl),
  );
  if (result == null) return PolicyDecision.deferred;
  if (!result.accepted) return PolicyDecision.declined;
  return result.dontRemind
      ? PolicyDecision.agreedWithData
      : PolicyDecision.agreedWithoutData;
}
