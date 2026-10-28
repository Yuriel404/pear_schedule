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

  factory LostFoundItem.fromJson(Map<dynamic, dynamic> json) {
    return LostFoundItem(
      wid: json['WID']?.toString() ?? '',
      title: (json['BT']?.toString() ?? '').trim(),
      description: (json['WPMS']?.toString() ?? '').trim(),
      publishedAt: (json['FBSJ']?.toString() ?? '').trim(),
      categoryCode: json['WPLX']?.toString() ?? '',
      imageToken: _nullIfEmpty(json['WPZP']?.toString()),
      index: (json['RN'] as num?)?.toInt() ?? 0,
    );
  }

  String get displayTitle => title.isEmpty ? '未命名物品' : title;
  String get displayTime => _trimMillis(publishedAt);
  String get categoryLabel => LostFoundCategory.labelOf(categoryCode);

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
    this.imageToken,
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
  final String? imageToken;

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
      imageToken: LostFoundItem._nullIfEmpty(json['WPZP']?.toString()),
    );
  }

  String get displayTitle => title.isEmpty ? '未命名物品' : title;
  String get displayTime => _trimMillis(publishedAt);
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
