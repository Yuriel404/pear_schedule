import '../services/credential_obfuscation.dart';

/// 从教务显示串里取出纯姓名。
///
/// 本科课表页与研究生门户给出的都是「张三（2021123456）」或「张三(学号)」，
/// 账号列表已经单独展示学号，这里只保留姓名，避免姓名后、或缺失姓名时把
/// 学号重复显示两遍。没有可识别姓名时返回空串，由界面回退为只显示学号。
String savedAccountNameOf(String rawName, String studentId) {
  var name = rawName.trim();
  final id = studentId.trim();
  if (name.isEmpty) return '';
  if (id.isNotEmpty) {
    final suffix = RegExp('[（(]\\s*${RegExp.escape(id)}\\s*[)）]\\s*\$');
    name = name.replaceFirst(suffix, '').trim();
    if (name == id) return '';
  }
  if (name == '未知') return '';
  return name;
}

/// 本机保存的一个学校账号。
///
/// 主键是学号：账号类型（本科 / 研究生）由学号唯一决定（`AccountType`），
/// 同一个学号不可能既是本科又是研究生，因此不需要额外的 id。
///
/// 只保存「能重新登录」所需的最小集合：学号、混淆后的密码、账号类型，再加
/// 两个时间戳与一个姓名。会话 Cookie 不在这里——它由 `SessionPersistence`
/// 单独保管，而且只属于当前登录的那个账号。
class SavedAccount {
  const SavedAccount({
    required this.studentId,
    required this.passwordToken,
    required this.isGraduateAccount,
    required this.savedAt,
    this.lastUsedAt,
    this.name = '',
  });

  /// 学号，同时是这份记录的主键。
  final String studentId;

  /// 混淆后的密码（格式见 [obfuscateCredential]）。空串表示没有保存密码。
  ///
  /// 扫码登录不产生密码，这类账号只能显示、不能一键切换；界面要如实说明，
  /// 不能让用户点了没有反应。
  final String passwordToken;

  final bool isGraduateAccount;

  /// 首次保存到本机的时间。
  final DateTime savedAt;

  /// 最近一次登录成功的时间；从未登录过则为 null。
  final DateTime? lastUsedAt;

  /// 姓名。登录并同步之后从教务处读回，用来在列表里区分相似的学号。
  final String name;

  /// 解出的明文密码；没有保存或数据损坏时为空串。
  String get password => deobfuscateCredential(passwordToken) ?? '';

  bool get hasPassword => password.isNotEmpty;

  /// 可用于展示的纯姓名；历史记录误存成「姓名（学号）」时在这里一并清洗。
  String get cleanName => savedAccountNameOf(name, studentId);

  /// 是否真的保存了姓名；没有时不重复展示学号。
  bool get hasName => cleanName.isNotEmpty;

  /// 列表里显示的主标题：有姓名用姓名，没有就退回学号。
  String get displayName => hasName ? cleanName : studentId;

  /// 类型标签，与个人页 [_InfoTile] 的取值保持一致。
  String get accountTypeLabel => isGraduateAccount ? '研究生' : '本科生';

  SavedAccount copyWith({
    String? passwordToken,
    bool? isGraduateAccount,
    DateTime? savedAt,
    DateTime? lastUsedAt,
    String? name,
  }) {
    return SavedAccount(
      studentId: studentId,
      passwordToken: passwordToken ?? this.passwordToken,
      isGraduateAccount: isGraduateAccount ?? this.isGraduateAccount,
      savedAt: savedAt ?? this.savedAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      name: name == null ? this.name : savedAccountNameOf(name, studentId),
    );
  }

  Map<String, dynamic> toJson() => {
    'studentId': studentId,
    'password': passwordToken,
    'graduate': isGraduateAccount,
    'savedAt': savedAt.millisecondsSinceEpoch,
    if (lastUsedAt != null) 'lastUsedAt': lastUsedAt!.millisecondsSinceEpoch,
    if (name.isNotEmpty) 'name': name,
  };

  /// 从存档还原；任何必填字段缺失或类型不对都返回 null，由调用方丢弃这一条。
  ///
  /// 单条损坏不牵连整个列表：多账号是「多存几份凭据」，坏一条丢一条比整份
  /// 存档作废更符合用户预期。
  static SavedAccount? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final studentId = raw['studentId']?.toString().trim() ?? '';
    if (studentId.isEmpty) return null;
    final savedAt = (raw['savedAt'] as num?)?.toInt() ?? 0;
    if (savedAt <= 0) return null;
    final lastUsedAt = (raw['lastUsedAt'] as num?)?.toInt();
    return SavedAccount(
      studentId: studentId,
      passwordToken: raw['password']?.toString() ?? '',
      isGraduateAccount: raw['graduate'] == true,
      savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
      lastUsedAt: lastUsedAt == null || lastUsedAt <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastUsedAt),
      // 兼容已经落盘的旧记录：它们可能把「姓名（学号）」整串存进了 name。
      name: savedAccountNameOf(raw['name']?.toString() ?? '', studentId),
    );
  }

  /// 同一学号的记录视为同一个账号（用于去重与「再次登录时更新」）。
  @override
  bool operator ==(Object other) =>
      other is SavedAccount && other.studentId == studentId;

  @override
  int get hashCode => studentId.hashCode;

  @override
  String toString() => 'SavedAccount($studentId, $accountTypeLabel)';
}
