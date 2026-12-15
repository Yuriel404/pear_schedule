/// 失物招领的列表条目。
///
/// 数据来自 ehall 微应用 `swzlxt` 的 `itemFind/getLostItems.do`，字段名沿用
/// 学校接口的拼音缩写（BT=标题、WPMS=物品描述、FBSJ=发布时间）。
class LostFoundItem {
  const LostFoundItem({
    required this.wid,
    required this.title,
    required this.description,
    required this.publishedAt,
    required this.categoryCode,
    this.imageToken,
    this.index = 0,
    this.status = 'ON',
    this.ownerId = '',
  });

  /// 记录 ID，详情与图片都用它。
  final String wid;
  final String title;
  final String description;
  final String publishedAt;

  /// 物品类别代码：WP_YKT / WP_XSZ / WP_SFZ / WP_DZSM / WP_QB / WP_QT。
  final String categoryCode;

  /// 图片令牌；为空表示这条没有配图。
  final String? imageToken;

  /// 列表序号（1 起）。
  final int index;

  /// 记录状态：`ON` 进行中、`OFF` 已关闭。
  ///
  /// 关闭是**软删除**：接口只把 `ZT` 从 `ON` 改成 `OFF`，记录本身还在库里。
  /// 移动端列表只返回 `ON`，要看历史得走 PC 端 `modelpage/*` 接口。
  final String status;

  /// 是否已结束（已归还 / 已找到，或被作者删除）。
  bool get isClosed => status.toUpperCase() == 'OFF';

  /// 发布人学号（`DJRGH`）。
  ///
  /// 学校的写接口**不校验归属**，拿到 WID 就能改别人的记录；所有写操作
  /// 都要先拿这个字段和当前登录学号比对。
  final String ownerId;

  factory LostFoundItem.fromJson(Map<dynamic, dynamic> json) {
    return LostFoundItem(
      wid: json['WID']?.toString() ?? '',
      title: (json['BT']?.toString() ?? '').trim(),
      description: (json['WPMS']?.toString() ?? '').trim(),
      publishedAt: (json['FBSJ']?.toString() ?? '').trim(),
      categoryCode: json['WPLX']?.toString() ?? '',
      imageToken: _nullIfEmpty(json['WPZP']?.toString()),
      index: (json['RN'] as num?)?.toInt() ?? 0,
      status: _statusOf(json['ZT']),
      ownerId: (json['DJRGH']?.toString() ?? '').trim(),
    );
  }

  static String _statusOf(Object? value) {
    final text = (value ?? '').toString().trim().toUpperCase();
    return text.isEmpty ? 'ON' : text;
  }

  String get displayTitle => title.isEmpty ? '未命名物品' : title;
  String get displayTime => _trimMillis(publishedAt);
  String get categoryLabel => LostFoundCategory.labelOf(categoryCode);

  /// 诊断日志用的完整字段快照。
  Map<String, dynamic> toJson() => {
    'wid': wid,
    'title': title,
    'description': description,
    'publishedAt': publishedAt,
    'categoryCode': categoryCode,
    'imageToken': imageToken,
    'index': index,
    'status': status,
    'ownerId': ownerId,
  };

  static String? _nullIfEmpty(String? value) {
    final text = (value ?? '').trim();
    return text.isEmpty || text == 'null' ? null : text;
  }
}

/// 失物招领详情。
class LostFoundDetail {
  const LostFoundDetail({
    required this.wid,
    required this.title,
    required this.description,
    required this.publishedAt,
    required this.categoryLabel,
    required this.contactName,
    required this.contactPhone,
    required this.contactTypeLabel,
    required this.pickupPlace,
    required this.categoryCode,
    required this.contactTypeCode,
    this.imageToken,
    this.status = 'ON',
    this.ownerId = '',
  });

  final String wid;
  final String title;
  final String description;
  final String publishedAt;
  final String categoryLabel;
  final String contactName;
  final String contactPhone;
  final String contactTypeLabel;

  /// 领取地点，例如「线下联系自取」。
  final String pickupPlace;

  /// 类别与联系方式类型**代码**（`WP_XSZ` / `LXFS_SJ`）。
  ///
  /// 展示用的是中文名，但重新发布时接口要的是代码，两者都得留。
  final String categoryCode;
  final String contactTypeCode;

  final String? imageToken;

  /// `ON` 进行中 / `OFF` 已关闭。
  final String status;

  /// 发布人学号（`DJRGH`），写操作前用它校验归属。
  final String ownerId;

  bool get isClosed => status.toUpperCase() == 'OFF';

  factory LostFoundDetail.fromJson(Map<dynamic, dynamic> json) {
    return LostFoundDetail(
      wid: json['WID']?.toString() ?? '',
      title: (json['BT']?.toString() ?? '').trim(),
      description: (json['WPMS']?.toString() ?? '').trim(),
      publishedAt: _trimMillis(json['FBSJ']?.toString() ?? ''),
      categoryLabel: (json['WPLX_DISPLAY']?.toString() ?? '').trim(),
      contactName: (json['LXRXM']?.toString() ?? '').trim(),
      contactPhone: (json['LXFS']?.toString() ?? '').trim(),
      contactTypeLabel: (json['LXFSLX_DISPLAY']?.toString() ?? '').trim(),
      pickupPlace: (json['LQDD']?.toString() ?? '').trim(),
      categoryCode: (json['WPLX']?.toString() ?? '').trim(),
      contactTypeCode: (json['LXFSLX']?.toString() ?? '').trim(),
      imageToken: LostFoundItem._nullIfEmpty(json['WPZP']?.toString()),
      status: LostFoundItem._statusOf(json['ZT']),
      ownerId: (json['DJRGH']?.toString() ?? '').trim(),
    );
  }

  String get displayTitle => title.isEmpty ? '未命名物品' : title;
  String get displayTime => _trimMillis(publishedAt);

  /// 展示 / 复制用的联系方式，已剥掉 `86-` 国家码前缀。
  String get displayContactPhone => stripPhoneCountryPrefix(contactPhone);
}

/// 去掉联系方式开头的手机国家码前缀（`86-` / `+86-`）。
///
/// 学校接口返回的手机号自带国家码（`LXFS: "86-15066168658"`）。联系方式
/// 类型切成微信 / QQ 后，这个前缀并不会消失——它只是随原值存下来的一段
/// 文本，于是前台会显示成「86-微信号」。所以联系方式原样存、展示时剥掉，
/// 发布时也不再补（那正是历史数据里冒出前缀的来源）。
///
/// 只认带连字符的写法：`8613800000000` 这种连写既可能是手机号也可能是
/// 以 86 开头的 QQ 号，不做猜测。
String stripPhoneCountryPrefix(String value) {
  final text = value.trim();
  for (final prefix in const ['+86-', '86-']) {
    if (text.startsWith(prefix)) return text.substring(prefix.length).trim();
  }
  return text;
}

/// 一条记录挂的附件。`WPZP` 不是文件 id，需要先查这个列表再按 URL 下载。
class LostFoundAttachment {
  const LostFoundAttachment({
    required this.id,
    required this.name,
    required this.fileUrl,
    required this.smallUrl,
    required this.middleUrl,
    required this.isImage,
  });

  final String id;
  final String name;

  /// 原图，形如 `/publicappnew/sys/emapcomponent/file/getAttachmentFile/xxx.do`。
  final String fileUrl;
  final String smallUrl;
  final String middleUrl;
  final bool isImage;

  factory LostFoundAttachment.fromJson(Map<dynamic, dynamic> json) {
    return LostFoundAttachment(
      id: json['id']?.toString() ?? '',
      name: (json['name']?.toString() ?? '').trim(),
      fileUrl: (json['fileUrl']?.toString() ?? '').trim(),
      smallUrl: (json['smallSizeImageUrl']?.toString() ?? '').trim(),
      middleUrl: (json['middleSizeImageUrl']?.toString() ?? '').trim(),
      isImage: json['isImage'] == true,
    );
  }
}

/// 平台的类别筛选。`all` 表示不筛选。
class LostFoundCategory {
  const LostFoundCategory(this.code, this.label);

  final String code;
  final String label;

  static const all = <LostFoundCategory>[
    LostFoundCategory('all', '全部类型'),
    LostFoundCategory('WP_YKT', '一卡通'),
    LostFoundCategory('WP_XSZ', '学生证'),
    LostFoundCategory('WP_SFZ', '身份证/市民卡'),
    LostFoundCategory('WP_DZSM', '电子数码'),
    LostFoundCategory('WP_QB', '钱包/背包'),
    LostFoundCategory('WP_QT', '其他'),
  ];

  static String labelOf(String code) {
    for (final item in all) {
      if (item.code == code) return item.label;
    }
    return '其他';
  }
}

/// 招领 / 失物。
enum LostFoundType {
  found('zl', '招领'),
  lost('xw', '失物');

  const LostFoundType(this.code, this.label);

  final String code;
  final String label;
}

/// `2024-02-25 10:35:20.5` → `2024-02-25 10:35:20`。
String _trimMillis(String value) {
  final dot = value.indexOf('.');
  return dot > 0 ? value.substring(0, dot) : value;
}
