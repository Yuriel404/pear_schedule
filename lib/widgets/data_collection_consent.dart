/// 数据收集与政策的文案、入口，**集中一处**。
///
/// 两处入口共用它：启动时的《服务条款与隐私政策》与设置页的
/// 「数据收集与隐私政策」。正文来自 [legalTermsText] / [legalPrivacyText]，
/// 随安装包固化发布，**不在运行时请求官网**。
library;

import 'package:flutter/material.dart';

import '../data/legal_documents.dart';
import '../views/consent_document_page.dart';

/// 设置页开关的标题与说明。
const String dataCollectionSwitchTitle = '允许数据收集';
const String dataCollectionSwitchDescription = '不包含隐私信息的匿名使用情况，用于改进应用';

/// 隐私政策地址（仅用于文案与兜底跳转，正文不从这里拉取）。
const String privacyPolicyUrl = legalPrivacyUrl;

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

/// 启动政策页「同意并继续」的解锁等待时长。
const Duration policyAcceptWait = Duration(seconds: 3);

/// 以「师生服务平台」同款进入式协议页展示《服务条款与隐私政策》。
///
/// 交互与 [showConsentDocumentPage] 一致：
/// - 服务条款与 Android 隐私政策两份正文都随包内置，进入页面后等待 3 秒即可同意，
///   不要求滚动到底；
/// - 底部可勾选「参加用户体验改进计划」，默认不勾选；
/// - 点「不同意并退出」返回 [PolicyDecision.declined]；
/// - 点标题栏关闭或系统返回返回 [PolicyDecision.deferred]。
Future<PolicyDecision> showPolicyDialog(BuildContext context) async {
  final result = await showConsentDocumentPage(
    context,
    title: '服务条款与隐私政策',
    appBarTitle: '服务条款与隐私政策',
    showHeader: false,
    content: '$legalTermsText\n\n\n$legalPrivacyText',
    acceptWait: policyAcceptWait,
    acceptLabel: '同意并继续',
    declineLabel: '不同意并退出',
    allowDontRemind: true,
    dontRemindTitle: '参加用户体验改进计划',
    dontRemindDescription:
        '可选。收集不包含隐私信息的匿名使用情况用于改进应用；'
        '可随时在设置中修改偏好。',
  );
  if (result == null) return PolicyDecision.deferred;
  if (!result.accepted) return PolicyDecision.declined;
  return result.dontRemind
      ? PolicyDecision.agreedWithData
      : PolicyDecision.agreedWithoutData;
}
