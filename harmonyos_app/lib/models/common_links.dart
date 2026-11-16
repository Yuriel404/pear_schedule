/// 常用链接的云端数据模型。
///
/// JSON 形如：
/// ```json
/// {
///   "version": 1,
///   "groups": [
///     {
///       "title": "校园服务",
///       "icon": "account_balance",
///       "links": [{"title": "官网", "url": "https://www.njust.edu.cn/"}]
///     },
///     {
///       "title": "考试与证书",
///       "icon": "fact_check",
///       "subgroup": {
///         "title": "全国大学英语四六级（CET）",
///         "links": [
///           {"title": "四六级准考证打印", "url": "https://cet-bm.neea.edu.cn/", "guide": "cetTicket"}
///         ]
///       },
///       "links": []
///     }
///   ]
/// }
/// ```
///
/// 解析原则是 **fail-safe**：整份 JSON 无效（不是 Map、没有 groups、groups 全空）
/// 时返回 [CommonLinksCatalog.builtIn]——用内置表兜底，页面照常可用。单条链接
/// 的标题或地址非法则只丢弃那一条，不影响其它条目。
///
/// `icon` 用字符串名而不是图标码，方便云端调整；未知名字回退到通用链接图标。
enum CommonLinkGuide { none, cetTicket }

class CommonLinkItem {
  const CommonLinkItem(this.title, this.url, {this.guide = CommonLinkGuide.none});

  final String title;
  final String url;
  final CommonLinkGuide guide;

  bool get isValid {
    if (title.trim().isEmpty || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url);
    return uri != null && ['http', 'https'].contains(uri.scheme);
  }

  factory CommonLinkItem.tryParse(Object? raw) {
    if (raw is! Map) return const CommonLinkItem('', '');
    final title = raw['title'];
    final url = raw['url'];
    if (title is! String || url is! String) {
      return const CommonLinkItem('', '');
    }
    final guide = raw['guide'];
    return CommonLinkItem(
      title.trim(),
      url.trim(),
      guide: guide == 'cetTicket'
          ? CommonLinkGuide.cetTicket
          : CommonLinkGuide.none,
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'url': url,
    if (guide == CommonLinkGuide.cetTicket) 'guide': 'cetTicket',
  };
}

class CommonLinkSubgroup {
  const CommonLinkSubgroup({required this.title, required this.links});

  final String title;
  final List<CommonLinkItem> links;

  bool get isValid => title.trim().isNotEmpty && links.isNotEmpty;

  factory CommonLinkSubgroup.tryParse(Object? raw) {
    if (raw is! Map) return CommonLinkSubgroup(title: '', links: const []);
    final title = raw['title'];
    if (title is! String) {
      return CommonLinkSubgroup(title: '', links: const []);
    }
    final links = _parseLinks(raw['links']);
    return CommonLinkSubgroup(title: title.trim(), links: links);
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'links': links.map((link) => link.toJson()).toList(),
  };
}

class CommonLinkGroup {
  const CommonLinkGroup({
    required this.title,
    required this.icon,
    required this.links,
    this.subgroup,
  });

  final String title;

  /// 图标名（见 [iconData] 的映射表），不是图标码。
  final String icon;
  final List<CommonLinkItem> links;
  final CommonLinkSubgroup? subgroup;

  bool get isValid {
    if (title.trim().isEmpty) return false;
    return links.isNotEmpty || (subgroup != null && subgroup!.isValid);
  }

  factory CommonLinkGroup.tryParse(Object? raw) {
    if (raw is! Map) {
      return CommonLinkGroup(title: '', icon: 'link', links: const []);
    }
    final title = raw['title'];
    final icon = raw['icon'];
    if (title is! String) {
      return CommonLinkGroup(title: '', icon: 'link', links: const []);
    }
    final rawSubgroup = raw['subgroup'];
    final subgroup = rawSubgroup == null
        ? null
        : CommonLinkSubgroup.tryParse(rawSubgroup);
    return CommonLinkGroup(
      title: title.trim(),
      icon: icon is String && icon.trim().isNotEmpty ? icon.trim() : 'link',
      links: _parseLinks(raw['links']),
      subgroup: subgroup != null && subgroup.isValid ? subgroup : null,
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'icon': icon,
    'links': links.map((link) => link.toJson()).toList(),
    if (subgroup != null) 'subgroup': subgroup!.toJson(),
  };
}

class CommonLinksCatalog {
  const CommonLinksCatalog({required this.groups});

  final List<CommonLinkGroup> groups;

  /// 内置兜底表：与接入云端前页面里的常量表一致。
  ///
  /// CDN 故障、字段改名、返回半截 HTML 等情况下用它渲染，
  /// 效果等同于没有云端功能——用户仍能看到全部链接。
  static const builtIn = CommonLinksCatalog(groups: [
    CommonLinkGroup(
      title: '校园服务',
      icon: 'account_balance',
      links: [
        CommonLinkItem('南京理工大学/官网', 'https://www.njust.edu.cn/'),
        CommonLinkItem(
          '南京理工大学/统一身份认证平台',
          'https://ehall2.njust.edu.cn/',
        ),
        CommonLinkItem('南京理工大学/研究生院', 'https://gs.njust.edu.cn/'),
        CommonLinkItem('南京理工大学/教务处', 'https://jwc.njust.edu.cn/'),
        CommonLinkItem('南京理工大学/图书馆', 'https://lib.njust.edu.cn/'),
        CommonLinkItem('南京理工大学/WebVPN', 'https://webvpn.njust.edu.cn/'),
        CommonLinkItem('校园网认证服务', 'https://m.njust.edu.cn'),
        CommonLinkItem('南京理工大学/学校邮箱', 'https://mail.njust.edu.cn/'),
        CommonLinkItem(
          '南京理工大学/缴费平台',
          'https://cwcmh.njust.edu.cn/payment/pay/payment.jsp',
        ),
        CommonLinkItem('南京理工大学/智慧团委', 'https://zhtw.njust.edu.cn/'),
        CommonLinkItem(
          '南京理工大学/X·Space',
          'https://xspace.njust.edu.cn/main.htm',
        ),
      ],
    ),
    CommonLinkGroup(
      title: '考试与证书',
      icon: 'fact_check',
      subgroup: CommonLinkSubgroup(
        title: '全国大学英语四六级（CET）',
        links: [
          CommonLinkItem('四六级报名', 'http://cet-bm.neea.edu.cn/'),
          CommonLinkItem(
            '四六级准考证打印',
            'https://cet-bm.neea.edu.cn/',
            guide: CommonLinkGuide.cetTicket,
          ),
          CommonLinkItem('四六级成绩', 'http://cet.neea.edu.cn/cet/'),
        ],
      ),
      links: [
        CommonLinkItem(
          '计算机等级考试报名&准考证',
          'https://ncre.neea.edu.cn/',
        ),
        CommonLinkItem(
          '计算机等级考试成绩',
          'https://cjcx.neea.edu.cn/html1/folder/22014/5476-1.htm',
        ),
        CommonLinkItem('普通话成绩', 'http://www.cltt.org/studentscore'),
        CommonLinkItem('CCF计算机专业资格认证', 'https://cspro.org/'),
      ],
    ),
    CommonLinkGroup(
      title: '学习与资源',
      icon: 'menu_book',
      links: [
        CommonLinkItem('超星学习通', 'http://i.mooc.chaoxing.com/space/index'),
        CommonLinkItem('中国大学MOOC', 'https://www.icourse163.org/'),
        CommonLinkItem('NJUST开放知识库', 'https://njust.wiki/'),
        CommonLinkItem('南京理工大学生存手册', 'https://manual.njust.wiki'),
        CommonLinkItem('梨课程官网', 'https://m.njust.store'),
      ],
    ),
  ]);

  Map<String, Object?> toJson() => {
    'version': 1,
    'groups': groups.map((group) => group.toJson()).toList(),
  };

  /// 解析远端 JSON；整份无效时返回 [builtIn]。
  factory CommonLinksCatalog.tryParse(Object? raw) {
    if (raw is! Map) return builtIn;
    final rawGroups = raw['groups'];
    if (rawGroups is! List) return builtIn;
    final groups = <CommonLinkGroup>[];
    for (final entry in rawGroups) {
      final group = CommonLinkGroup.tryParse(entry);
      if (group.isValid) groups.add(group);
    }
    if (groups.isEmpty) return builtIn;
    return CommonLinksCatalog(groups: List.unmodifiable(groups));
  }
}

List<CommonLinkItem> _parseLinks(Object? raw) {
  if (raw is! List) return const [];
  final links = <CommonLinkItem>[];
  for (final entry in raw) {
    final link = CommonLinkItem.tryParse(entry);
    if (link.isValid) links.add(link);
  }
  return List.unmodifiable(links);
}
