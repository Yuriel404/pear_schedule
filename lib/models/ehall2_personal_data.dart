import 'package:flutter/material.dart';

/// ehall2「新个人数据」卡片的条目：校园一卡通、网络计费（校园网）、图书馆、邮箱。
///
/// 数据来自 ehall2 首页「新个人数据」卡片（CUS_CARD_NEW_PERSONALDATA），
/// 仅做只读查询；解析函数全部为纯函数，便于单测。
class Ehall2PersonalDataItem {
  const Ehall2PersonalDataItem({
    required this.wid,
    required this.title,
    required this.mainInfo,
    required this.subInfo,
    this.needRetrieve = '',
    this.extraInfo = '',
  });

  /// ehall2「新个人数据」卡片内各条目的固定编号。
  static const widgetIds = <String>['1', '2', '3', '4'];

  /// 智慧理工服务门户：搜索「邮箱开户」可自助申请 edu.cn 邮箱。
  static const ehall2PortalUrl =
      'https://ehall2.njust.edu.cn/default/index.html#/';

  /// 学校邮箱登录地址。
  static const schoolMailUrl = 'https://mail.njust.edu.cn';

  /// 校园网认证门户：连上校园网后在这里认证上网。
  ///
  /// 刻意保持 http：学校这个认证页就是 http 的（且常在校内 DNS 下才可达）。
  static const campusNetworkAuthUrl = 'http://m.njust.edu.cn';

  /// 校园网自助服务：查流量与账单明细。
  static const campusNetworkBillUrl = 'https://jnaas.njust.edu.cn/selfservice/';

  /// 统一身份认证「账号安全」：绑定 / 解绑邮箱的入口。
  static const accountSecurityUrl =
      'https://ids.njust.edu.cn/personalInfo/personCenter/index.html'
      '#/accountsecurity';

  /// 各条目的展示名（不依赖服务端返回的 title，保持界面文案稳定）。
  static const displayTitles = <String, String>{
    '1': '一卡通',
    '2': '校园网',
    '3': '图书馆',
    '4': '邮箱',
  };

  /// 各条目的图标。
  static IconData displayIcon(String wid) {
    switch (wid) {
      case '1':
        return Icons.credit_card_rounded;
      case '2':
        return Icons.wifi_rounded;
      case '3':
        return Icons.local_library_rounded;
      case '4':
        return Icons.mail_outline_rounded;
      case 'dorm-energy':
        return Icons.bolt_rounded;
      default:
        return Icons.widgets_rounded;
    }
  }

  /// 从明细 JSON（execCardMethod → getPersonalDataDetail 的 data 字段）解析。
  ///
  /// mainInfo 形如「余额16.00元」「当前超期0册」；subInfo 为辅助说明。
  /// 字段缺失按空串处理，由上层决定是否展示。
  factory Ehall2PersonalDataItem.fromDetailJson(Map<dynamic, dynamic> json) {
    return Ehall2PersonalDataItem(
      wid: json['wid']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      mainInfo: json['mainInfo']?.toString() ?? '',
      subInfo: json['subInfo']?.toString() ?? '',
      needRetrieve: json['needRetrieve']?.toString() ?? '',
      extraInfo: json['extraInfo']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'wid': wid,
      'title': title,
      'mainInfo': mainInfo,
      'subInfo': subInfo,
      'needRetrieve': needRetrieve,
      'extraInfo': extraInfo,
    };
  }

  /// 界面展示的主信息：邮箱未绑定（mainInfo 为空）时给出引导文案，
  /// 其余条目为空时显示「暂无数据」。
  String get displayMainInfo {
    if (mainInfo.isNotEmpty) return mainInfo;
    return wid == '4' ? '未绑定' : '暂无数据';
  }

  /// 展示时是否按多行展示（宿舍电费有多间宿舍时逐行列出）。
  bool get isMultiline => wid == 'dorm-energy';

  /// 界面展示的辅助信息：邮箱未绑定时补充说明；一卡通的 subInfo 是
  /// ehall2 服务端缓存这份余额的数据时间戳（非查询时间），加前缀标明。
  /// 数据为占位符「-」（该账号无对应账户数据）时不展示，避免出现
  /// 「余额数据更新于 -」这种无意义文案。
  String get displaySubInfo {
    if (subInfo == '-' || (wid == '1' && subInfo.trim() == '-')) {
      return wid == '4' ? '绑定后可显示未读邮件提醒' : '';
    }
    if (wid == '1' && subInfo.isNotEmpty) return '余额数据更新于 $subInfo';
    if (subInfo.isNotEmpty) return subInfo;
    return wid == '4' ? '绑定后可显示未读邮件提醒' : '';
  }

  /// 从 getPageView 响应原文中提取「新个人数据」卡片的实例 ID（cardWid）。
  ///
  /// getPageView 返回的布局 JSON 里每个卡片带 `cardId`（卡片代码）与
  /// `cardWid`（实例 ID，作为 execCardMethod 的路径段）。注意响应可能是
  /// **转义过的** JSON 字符串（`\"cardId\":\"...\"`），正则允许引号前有反斜杠。
  /// 优先在 cardId 出现位置之后的窗口内找 cardWid；找不到返回 null，
  /// 由上层按「暂不可用」静默处理。
  static String? extractCardWid(String pageViewBody) {
    const cardCode = 'CUS_CARD_NEW_PERSONALDATA';
    final anchor = pageViewBody.indexOf(cardCode);
    if (anchor < 0) return null;
    final window = pageViewBody.substring(
      anchor,
      pageViewBody.length < anchor + 1200 ? pageViewBody.length : anchor + 1200,
    );
    final match = RegExp(r'cardWid\\?":\s*\\?"(\d+)').firstMatch(window);
    if (match != null) return match.group(1);
    // 兜底：整个响应里第一个 cardWid（布局通常只有一个「新个人数据」卡片）。
    final fallback = RegExp(
      r'cardWid\\?":\s*\\?"(\d+)',
    ).firstMatch(pageViewBody);
    return fallback?.group(1);
  }

  final String wid;

  /// 服务端返回的条目名（校园一卡通 / 网络计费 / 图书馆 / 邮箱）。
  final String title;

  /// 主信息，如「余额16.00元」「当前超期0册」「未读：2封」。
  final String mainInfo;

  /// 辅助信息，如「网络认证计费余额」。
  final String subInfo;

  /// 服务端标记：'1' 表示需要再调明细接口取数；'0' 表示数据已在列表里，
  /// 不要再查明细（未绑定邮箱时服务端这样标记）。
  final String needRetrieve;

  /// 附加信息：明细接口的必传参数（param.extraInfo）。邮箱条目为绑定的
  /// 邮箱地址（未绑定为空），其余条目为空串。漏传会返回「参数异常」。
  final String extraInfo;

  /// 界面展示名：优先用本地固定文案，未知 wid 回退服务端 title。
  String get displayTitle => Ehall2PersonalDataItem.displayTitles[wid] ?? title;

  /// 邮箱是否已绑定：服务端在绑定后会回填 extraInfo（绑定的邮箱地址），
  /// 未绑定时为空。用它决定点击邮箱条目后给「去绑定」还是「登录邮箱」。
  bool get isMailBound => wid == '4' && extraInfo.isNotEmpty;
}
