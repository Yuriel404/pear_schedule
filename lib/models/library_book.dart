/// 图书馆 OPAC 的一条书目检索结果。
///
/// 字段与 `ajax_search_adv.php` 的 `content[]` 一一对应，取值全部来自实测响应；
/// 缺字段时给空串而不是 null，界面不用到处判空。
class LibraryBook {
  const LibraryBook({
    required this.title,
    required this.author,
    required this.publisher,
    required this.pubYear,
    required this.isbn,
    required this.callNo,
    required this.docTypeName,
    required this.marcRecNo,
    required this.copies,
  });

  final String title;
  final String author;
  final String publisher;
  final String pubYear;
  final String isbn;

  /// 索书号，如 `TP311.12/503`。
  final String callNo;

  /// 「中文图书」「西文期刊」这类文档类型名。
  final String docTypeName;

  /// 书目记录号：查馆藏时原样拼进 `marc_no=`，**不要**再编码。
  final String marcRecNo;

  /// 该书目在本馆的馆藏复本数（与馆藏表行数一致）。
  final int copies;

  bool get hasIsbn => isbn.isNotEmpty;

  /// 「作者  出版社  2018」这类副标题；缺项自动跳过。
  String get metaText => [
    if (author.isNotEmpty) author,
    if (publisher.isNotEmpty) publisher,
    if (pubYear.isNotEmpty) pubYear,
  ].join('  ');

  factory LibraryBook.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString().trim() ?? '';
    return LibraryBook(
      title: text('title'),
      author: text('author'),
      publisher: text('publisher'),
      pubYear: text('pubYear'),
      isbn: text('isbn'),
      callNo: text('callNo'),
      docTypeName: text('docTypeName'),
      marcRecNo: text('marcRecNo'),
      copies: int.tryParse(json['num']?.toString() ?? '') ?? 0,
    );
  }
}

/// 一条馆藏（一本书的一个复本）。
///
/// 来自 `ajax_item.php` 的 HTML 表格，列固定为
/// 索书号 / 条码号 / 年卷期 / 校区—馆藏地 / 书刊状态。
class LibraryHolding {
  const LibraryHolding({
    required this.callNo,
    required this.barcode,
    required this.volume,
    required this.location,
    required this.status,
  });

  final String callNo;
  final String barcode;

  /// 年卷期：图书通常是 `-`，期刊才有值。
  final String volume;

  /// 「南京校区—自科图书阅览室（504室）」。
  final String location;

  /// 「可借」「借出」「阅览」等原文。
  final String status;

  /// 能不能借出去。阅览室的复本状态是「阅览」，不算可借。
  bool get isAvailable => status.contains('可借');

  /// `校区` 与 `馆藏地`；页面按校区分组显示更直观。
  String get campus {
    final index = location.indexOf('—');
    return index <= 0 ? '' : location.substring(0, index);
  }

  String get room {
    final index = location.indexOf('—');
    return index <= 0 ? location : location.substring(index + 1);
  }
}

/// 首页榜单里的一个条目（热门借阅）。
class LibraryHotBook {
  const LibraryHotBook({required this.title, required this.marcRecNo});

  final String title;
  final String marcRecNo;
}

/// 首页榜单：热门检索词 + 热门借阅。
///
/// 没有关键词时展示，点任一项直接发起检索，省得用户空着屏幕不知道搜什么。
class LibraryHotLists {
  const LibraryHotLists({required this.keywords, required this.lendBooks});

  final List<String> keywords;
  final List<LibraryHotBook> lendBooks;

  bool get isEmpty => keywords.isEmpty && lendBooks.isEmpty;

  static const empty = LibraryHotLists(keywords: [], lendBooks: []);
}

/// 一次检索的结果：命中总数 + 当前页。
class LibrarySearchResult {
  const LibrarySearchResult({
    required this.total,
    required this.books,
    this.degraded = false,
  });

  final int total;
  final List<LibraryBook> books;

  /// 是否来自降级通道（`openlink.php`）。
  ///
  /// 高级检索接口报错时会自动改走老通道，这时结果里没有相关度排序、
  /// 也没有分面筛选，界面必须把这件事告诉用户，不能假装一切正常。
  final bool degraded;

  bool get isEmpty => books.isEmpty;

  static const empty = LibrarySearchResult(total: 0, books: []);
}
