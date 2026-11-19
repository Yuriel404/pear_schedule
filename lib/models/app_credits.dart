/// 「感谢列表」的云端数据模型。
///
/// JSON 形如：
/// ```json
/// {
///   "version": 1,
///   "sections": [
///     {
///       "title": "技术支持",
///       "members": [
///         {"name": "404 Not Found", "avatar": "https://cdn.example.com/a.png"},
///         {"name": "时雨"}
///       ]
///     }
///   ]
/// }
/// ```
///
/// 约定：
/// - `members` 里的每一项可以是对象，也可以直接写成字符串（等价于只给名字），
///   这样在 CMS 里临时塞一个没头像的人不必改结构。
/// - `avatar` 允许留空：留空、给空串、或给的地址不是 http(s) 时都按「没有头像」
///   处理，界面显示名字首字的占位圈，不会出现加载失败的破图。
/// - 解析原则与常用链接表一致，是 **fail-safe**：整份 JSON 无效（不是 Map、
///   没有 sections、各节都空）时返回 [AppCreditsCatalog.builtIn]；单条成员
///   缺名字则只丢弃那一条，单节没标题或没成员则只丢弃那一节。
class CreditMember {
  const CreditMember(this.name, {this.avatarUrl});

  final String name;

  /// 头像地址；null 表示没有头像（界面用首字占位）。
  final String? avatarUrl;

  bool get isValid => name.trim().isNotEmpty;

  factory CreditMember.tryParse(Object? raw) {
    // 允许直接写字符串：CMS 里改名比改结构省事。
    if (raw is String) return CreditMember(raw.trim());
    if (raw is! Map) return const CreditMember('');
    final name = raw['name'];
    if (name is! String) return const CreditMember('');
    final avatar = raw['avatar'];
    return CreditMember(
      name.trim(),
      avatarUrl: _normalizeAvatarUrl(avatar),
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    if (avatarUrl != null) 'avatar': avatarUrl,
  };
}

class CreditSection {
  const CreditSection({required this.title, required this.members});

  final String title;
  final List<CreditMember> members;

  bool get isValid => title.trim().isNotEmpty && members.isNotEmpty;

  factory CreditSection.tryParse(Object? raw) {
    if (raw is! Map) {
      return const CreditSection(title: '', members: []);
    }
    final title = raw['title'];
    if (title is! String) {
      return const CreditSection(title: '', members: []);
    }
    return CreditSection(
      title: title.trim(),
      members: _parseMembers(raw['members']),
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'members': members.map((member) => member.toJson()).toList(),
  };
}

/// Light 的 WeAvatar 头像。
///
/// WeAvatar 只认邮箱的 SHA256（不是昵称），地址里的哈希由 Light 的邮箱算出；
/// 与云端 `credits.json` 里的同一条保持完全一致——拉不到云端时用内置名单渲染，
/// 头像不该跟着消失。
const _lightAvatarUrl =
    'https://weavatar.com/avatar/'
    'f0b931cb1c33458dace363493ef1517375f3a9103d1d52f0802cebb8aa0076ae?s=160';

class AppCreditsCatalog {
  const AppCreditsCatalog({required this.sections});

  final List<CreditSection> sections;

  /// 内置兜底表：接入云端之前「关于」弹窗里的那几组名单，原样保留。
  ///
  /// CDN 故障、字段改名、返回半截 HTML 等情况下用它渲染，效果等同于没有云端
  /// 功能——名单照常完整显示，只是改不了。
  static const builtIn = AppCreditsCatalog(
    sections: [
      CreditSection(
        title: '技术支持',
        members: [
          CreditMember('404 Not Found'),
          CreditMember('时雨'),
          CreditMember('GINKA'),
          CreditMember('Light', avatarUrl: _lightAvatarUrl),
          CreditMember('四十年之后'),
        ],
      ),
      CreditSection(
        title: '开发赞助',
        members: [
          CreditMember('Zealous'),
          CreditMember('长河落日'),
          CreditMember('秋日私语'),
          CreditMember('猫猫虫喵'),
          CreditMember('金枪鱼船'),
          CreditMember('MoLeiii'),
          CreditMember('doma'),
          CreditMember('kafuyuno'),
          CreditMember('Thanatos'),
          CreditMember('杜言她'),
          CreditMember('汤圆圆儿'),
          CreditMember('仿生硝基会梦到电子苯环吗'),
          CreditMember('lyee'),
          CreditMember('超级喜欢玉米粥'),
          CreditMember('K-Vainglory'),
          CreditMember('Giraaaffe'),
          CreditMember('鼎'),
          CreditMember('成枝'),
          CreditMember('草东街上的万能青年'),
          CreditMember('垚落'),
          CreditMember('叮叮当'),
          CreditMember('朔'),
          CreditMember('绘屿浮'),
          CreditMember('나는 당신을 영원히 사랑합니다'),
        ],
      ),
      CreditSection(
        title: '软件测试',
        members: [
          CreditMember('404 Not Found'),
          CreditMember('GINKA'),
          CreditMember('Light', avatarUrl: _lightAvatarUrl),
          CreditMember('Null'),
        ],
      ),
      CreditSection(
        title: '测试数据提供',
        members: [
          CreditMember('404 Not Found'),
          CreditMember('KAM1'),
          CreditMember('11'),
          CreditMember('鼎'),
          CreditMember('wlt'),
          CreditMember('虫讴'),
          CreditMember('冉星'),
          CreditMember('LaurenceLiry'),
        ],
      ),
      CreditSection(title: '软件图标', members: [CreditMember('吱吱')]),
      CreditSection(
        title: '宣传推广',
        members: [
          CreditMember('404 Not Found'),
          CreditMember('长河落日'),
          CreditMember('Light', avatarUrl: _lightAvatarUrl),
          CreditMember('Hiryuu Concordea Tei'),
          CreditMember('Giraaaffe'),
          CreditMember('我是冷少你记住'),
          CreditMember('简单就好'),
          CreditMember('渝'),
          CreditMember('微热冷水茶'),
          CreditMember('安瑜瑾'),
          CreditMember('皇帝'),
          CreditMember('No1sette'),
          CreditMember('星星说'),
          CreditMember('商成钰'),
          CreditMember('秋日私语'),
          CreditMember('薄情'),
          CreditMember('ommo'),
          CreditMember('春夏秋冬'),
          CreditMember('残月的余响'),
          CreditMember('梦千，等一回'),
          CreditMember('尼古丁真刘二'),
          CreditMember('っ'),
          CreditMember('《銀槍》～Cries, beyondTheWRECK'),
          CreditMember('杜言她'),
          CreditMember('梁译儒'),
          CreditMember('汤圆圆儿'),
          CreditMember('山野都有雾灯'),
          CreditMember('秦小雨'),
          CreditMember('Z'),
          CreditMember('...'),
        ],
      ),
    ],
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'sections': sections.map((section) => section.toJson()).toList(),
  };

  /// 解析远端 JSON；整份无效时返回 [builtIn]。
  factory AppCreditsCatalog.tryParse(Object? raw) {
    if (raw is! Map) return builtIn;
    final rawSections = raw['sections'];
    if (rawSections is! List) return builtIn;
    final sections = <CreditSection>[];
    for (final entry in rawSections) {
      final section = CreditSection.tryParse(entry);
      if (section.isValid) sections.add(section);
    }
    if (sections.isEmpty) return builtIn;
    return AppCreditsCatalog(sections: List.unmodifiable(sections));
  }
}

List<CreditMember> _parseMembers(Object? raw) {
  if (raw is! List) return const [];
  final members = <CreditMember>[];
  for (final entry in raw) {
    final member = CreditMember.tryParse(entry);
    if (member.isValid) members.add(member);
  }
  return List.unmodifiable(members);
}

/// 头像是可选装饰：只有合法的 http(s) 绝对地址才留下，其余一律当作没有。
String? _normalizeAvatarUrl(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.isAbsolute) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return trimmed;
}
