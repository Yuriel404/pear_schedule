import 'app_version.dart';

/// 一条发布说明（`RELEASE_NOTES.md` 里的一个 `# … 发布说明` 小节）。
///
/// 「关于 → 更新日志」按版本折叠展示，折叠态要能一眼看出"哪一版、什么时候发的、
/// 大致改了什么"，所以这里把标题、日期、引言与正文拆成独立字段，正文仍保持
/// Markdown 原样交给 `MarkdownLite` 渲染——不在这里做二次排版，渲染细节只存在一处。
///
/// 解析刻意保持宽松：发布说明是人工维护的 Markdown，格式会漂移（有的版本没有
/// 日期行、引言分多行、小标题带 emoji）。任何一段解析不出来都只影响那一段，
/// 整份文档始终可以展示。
class ReleaseEntry {
  const ReleaseEntry({
    required this.title,
    required this.version,
    required this.body,
    this.date,
    this.platform,
    this.summary,
    this.sectionCount = 0,
    this.bulletCount = 0,
  });

  /// 原始标题，例如「梨课程 v1.2.2 发布说明」。
  final String title;

  /// 版本号，取标题里第一个 `v…` 片段，例如 `v1.2.2`；标题里没有时退回 [title]。
  final String version;

  /// 发布日期，统一成 `2026-11-27` 这种短格式；缺省为 null。
  final String? date;

  /// 适用平台（如 `Android / Web`）；缺省为 null。
  final String? platform;

  /// 标题下的引言（`>` 引用块），多行已并成一段；缺省为 null。
  final String? summary;

  /// 去掉标题、日期行与引言后的 Markdown 正文。
  final String body;

  /// 正文里二级小标题（`## …`）的条数，用于折叠态展示"分几块讲"。
  final int sectionCount;

  /// 正文里一级条目的条数（`- `），用于折叠态展示"改了多少项"。
  final int bulletCount;

  bool get isEmpty => body.trim().isEmpty && summary == null;

  /// 是否就是本机安装的这一版。
  ///
  /// 只比版本名，忽略构建号：本机是 `v1.2.2-10126`，而发布说明的标题只写到
  /// `v1.2.2`，带构建号直接比会永远不相等，折叠列表里就标不出"当前版本"。
  bool matchesVersion(String? currentVersion) {
    if (currentVersion == null) return false;
    return _baseVersion(version) == _baseVersion(currentVersion);
  }

  /// 把整份 Markdown 拆成按出现顺序排列的发布条目（最新的一版在最前）。
  static List<ReleaseEntry> parseAll(String markdown) {
    final entries = <ReleaseEntry>[];
    String? title;
    var lines = <String>[];

    void flush() {
      final currentTitle = title;
      if (currentTitle == null) return;
      entries.add(_parseEntry(currentTitle, lines));
      lines = <String>[];
    }

    for (final line in markdown.split(RegExp(r'\r?\n'))) {
      // 只认一级标题：`## 新增功能`、`### 一、新增功能` 都属于当前条目。
      final heading = _entryHeading.firstMatch(line);
      if (heading != null) {
        flush();
        title = heading.group(1)!.trim();
        continue;
      }
      if (title == null) continue; // 第一个标题之前的内容不归属任何版本。
      lines.add(line);
    }
    flush();
    return entries;
  }

  static ReleaseEntry _parseEntry(String title, List<String> lines) {
    String? date;
    String? platform;
    final summaryLines = <String>[];
    final bodyLines = <String>[];

    void addSummary(String quoteLine) {
      final text = quoteLine.substring(1).trim();
      if (text.isNotEmpty) summaryLines.add(text);
    }

    // 标题之后、正文之前是元信息区：早期版本写成一行「发布日期：… ｜ 适用平台：…」，
    // 后来改成了 `| 字段 | 值 |` 表格。两种都要认，且只在这一段里认——正文里的
    // 表格也可能出现"发布日期"之类的字样，那种属于正文，不能挪去当页眉。
    var metaActive = true;
    var inQuote = false;
    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final trimmed = line.trim();

      if (metaActive) {
        final dateField = _dateLine.firstMatch(trimmed);
        if (dateField != null && date == null) {
          final parts = dateField.group(1)!.split('｜');
          date = _normalizeDate(parts.first);
          if (parts.length > 1) {
            platform = _clean(
              parts[1],
            ).replaceFirst(RegExp(r'^适用平台[：:]\s*'), '');
          }
          continue;
        }
        final metaRow = _metaRow.firstMatch(trimmed);
        if (metaRow != null) {
          final key = _clean(metaRow.group(1)!);
          final value = _clean(metaRow.group(2)!);
          if (key == '发布日期' && date == null) {
            date = _normalizeDate(value);
            continue;
          }
          if (key == '平台' && platform == null) {
            platform = value;
            continue;
          }
          bodyLines.add(line); // 版本号、构建号等其余字段原样留在正文表格里。
          continue;
        }
        if (trimmed.startsWith('>')) {
          metaActive = false;
          inQuote = true;
          addSummary(trimmed);
          continue;
        }
        if (trimmed.isEmpty) {
          bodyLines.add(line);
          continue;
        }
        metaActive = false;
        bodyLines.add(line);
        continue;
      }

      if (inQuote) {
        if (trimmed.startsWith('>')) {
          addSummary(trimmed);
          continue;
        }
        if (trimmed.isEmpty) {
          bodyLines.add(line);
          continue;
        }
        inQuote = false;
      }
      bodyLines.add(line);
    }

    final body = _stripEdges(bodyLines).join('\n');
    return ReleaseEntry(
      title: title,
      version: _versionIn(title) ?? title,
      date: date,
      platform: platform,
      summary: summaryLines.isEmpty ? null : _joinWrapped(summaryLines),
      body: body,
      sectionCount: _count(body, _sectionHeading),
      bulletCount: _count(body, _bullet),
    );
  }

  /// 去掉正文首尾空行，以及紧跟标题的分隔线。
  ///
  /// `---` 在每个条目开头都出现，卡片本身已有留白，再画一条线只会像排版错误。
  static List<String> _stripEdges(List<String> lines) {
    var start = 0;
    var end = lines.length;
    while (start < end && lines[start].trim().isEmpty) {
      start++;
    }
    while (end > start && lines[end - 1].trim().isEmpty) {
      end--;
    }
    if (start < end && _rule.hasMatch(lines[start].trim())) {
      start++;
      while (start < end && lines[start].trim().isEmpty) {
        start++;
      }
    }
    return lines.sublist(start, end);
  }

  static int _count(String body, RegExp pattern) => body
      .split('\n')
      .where((line) => pattern.hasMatch(line))
      .length;

  static final RegExp _entryHeading = RegExp(r'^#\s+(.+)$');
  static final RegExp _sectionHeading = RegExp(r'^##\s+\S');
  static final RegExp _bullet = RegExp(r'^-\s+\S');
  static final RegExp _rule = RegExp(r'^-{3,}$');
  static final RegExp _versionPattern = RegExp(r'v\d+(?:[.\-+][0-9A-Za-z]+)*');
  static final RegExp _dateLine = RegExp(r'^发布日期[：:]\s*(.+)$');
  static final RegExp _metaRow = RegExp(r'^\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|$');
  static final RegExp _chineseDate = RegExp(
    r'^(\d{4})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日$',
  );
  static final RegExp _asciiTail = RegExp(r'[A-Za-z0-9]$');
  static final RegExp _asciiHead = RegExp(r'^[A-Za-z0-9]');
  static final RegExp _markdownLink = RegExp(r'\[([^\]]+)\]\([^)]+\)');

  static String? _versionIn(String title) =>
      _versionPattern.firstMatch(title)?.group(0);

  static String _clean(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// 日期统一成 `2026-11-27`：新旧两版发布说明各写各的（中文长日期 / ISO），
  /// 折叠列表里十几条排在一起，混着两种格式会显得很散。
  static String _normalizeDate(String raw) {
    final cleaned = _clean(raw);
    final match = _chineseDate.firstMatch(cleaned);
    if (match == null) return cleaned;
    final month = match.group(2)!.padLeft(2, '0');
    final day = match.group(3)!.padLeft(2, '0');
    return '${match.group(1)}-$month-$day';
  }

  /// 把按行硬折的引言接回一段，并去掉行内标记。
  ///
  /// 发布说明是手写换行，中文句子会在行尾断开：中文之间直接相接，只有两侧都是
  /// 半角字母数字时才补一个空格，否则 `WebVPN` 这类词会被粘成一行乱码。
  ///
  /// 引言在折叠态是纯文本（`Text` 而不是 Markdown 渲染器），`**粗体**`、反引号
  /// 这些标记得先清掉，否则卡片上会原样露出星号。
  static String _joinWrapped(List<String> lines) {
    final buffer = StringBuffer();
    String? previous;
    for (final line in lines) {
      if (previous != null &&
          _asciiTail.hasMatch(previous) &&
          _asciiHead.hasMatch(line)) {
        buffer.write(' ');
      }
      buffer.write(line);
      previous = line;
    }
    return _stripInlineMarkup(buffer.toString());
  }

  static String _stripInlineMarkup(String text) => text
      .replaceAllMapped(_markdownLink, (match) => match.group(1)!)
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('~~', '')
      .replaceAll('`', '');

  static String _baseVersion(String value) {
    final normalized = normalizeAppVersion(value);
    final dash = normalized.indexOf('-');
    return dash <= 0 ? normalized : normalized.substring(0, dash);
  }
}
