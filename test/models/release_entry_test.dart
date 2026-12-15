import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/data/release_notes.dart';
import 'package:njust_schedule/models/release_entry.dart';

void main() {
  group('发布说明解析', () {
    test('按一级标题切成多条，二级/三级标题留在当前条目里', () {
      const markdown = '''
# 梨课程 v1.2.1 发布说明

## 新增功能

- 甲

### 优化

- 乙

# 梨课程 v1.2.0 发布说明

## 新增功能

- 丙
''';
      final entries = ReleaseEntry.parseAll(markdown);

      expect(entries.map((entry) => entry.version), ['v1.2.1', 'v1.2.0']);
      expect(entries.first.body, contains('## 新增功能'));
      expect(entries.first.body, contains('### 优化'));
      expect(entries.first.body, isNot(contains('丙')));
      expect(entries.last.body, contains('丙'));
    });

    test('日期行拆成日期与平台，日期统一成短格式，引言多行接成一段', () {
      const markdown = '''
# 梨课程 v1.2.0 发布说明

发布日期：2026 年 11 月 27 日 ｜ 适用平台：Android / Web

> 本次更新新增日程功能，
> 并为任意课程添加待办。

## 新增功能

- 日程
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.date, '2026-11-27');
      expect(entry.platform, 'Android / Web');
      expect(entry.summary, '本次更新新增日程功能，并为任意课程添加待办。');
      // 正文里不该再重复日期行与引言。
      expect(entry.body, isNot(contains('发布日期')));
      expect(entry.body, isNot(contains('本次更新新增')));
      expect(entry.body, contains('## 新增功能'));
    });

    test('元信息表格里的日期与平台也能读出，其余字段留在正文表格里', () {
      const markdown = '''
# 梨课程 v1.1.8 发布说明

| 字段 | 值 |
| --- | --- |
| 版本号 | 1.1.8 |
| 发布日期 | 2026-10-06 |
| 平台 | Android（APK）、Web |

> 本版主线是蹭课查询。

## 新增功能

- 甲
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.date, '2026-10-06');
      expect(entry.platform, 'Android（APK）、Web');
      expect(entry.summary, '本版主线是蹭课查询。');
      // 元信息表格保留其余字段，日期与平台行已提到折叠态，不再重复。
      expect(entry.body, contains('| 版本号 | 1.1.8 |'));
      expect(entry.body, isNot(contains('发布日期')));
      expect(entry.body, isNot(contains('| 平台 |')));
      expect(entry.body, contains('## 新增功能'));
    });

    test('正文里的表格即便出现「发布日期」字样也不当元信息', () {
      const markdown = '''
# 梨课程 v1.0.0 发布说明

| 字段 | 值 |
| --- | --- |
| 版本号 | 1.0.0 |

## 其他

| 发布日期 | 2026-01-01 |
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.date, isNull);
      expect(entry.body, contains('| 发布日期 | 2026-01-01 |'));
    });

    test('标题、日期行与首尾空行之后才是正文，开头的分隔线被丢掉', () {
      const markdown = '''
# 梨课程 v1.1.0 发布说明

发布日期：2026 年 1 月 1 日

---

## 新增功能

- 甲
- 乙
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.body.startsWith('## 新增功能'), isTrue);
      expect(entry.body, isNot(contains('---')));
      expect(entry.sectionCount, 1);
      expect(entry.bulletCount, 2);
    });

    test('正文里的引用块不会被当成引言吃掉', () {
      const markdown = '''
# 梨课程 v1.0.0 发布说明

> 引言。

## 注意事项

> 这一段是正文里的引用。
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.summary, '引言。');
      expect(entry.body, contains('这一段是正文里的引用。'));
    });

    test('折叠态显示的引言去掉行内 Markdown 标记', () {
      const markdown = '''
# 梨课程 v1.2.0 发布说明

> 本版为 **v1.2.0 正式版**：见 [发布页](https://example.com) 与 `README`。
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.summary, '本版为 v1.2.0 正式版：见 发布页 与 README。');
    });

    test('缺日期、缺引言的条目照常解析，标题里没有版本号时退回标题', () {
      const markdown = '''
# 梨课程早期版本

- 只有一条
''';
      final entry = ReleaseEntry.parseAll(markdown).single;

      expect(entry.date, isNull);
      expect(entry.summary, isNull);
      expect(entry.version, '梨课程早期版本');
      expect(entry.bulletCount, 1);
    });

    test('第一个标题之前的内容不归属任何条目', () {
      const markdown = '''
这是文件前言。

# 梨课程 v1.0.0 发布说明

- 甲
''';
      final entries = ReleaseEntry.parseAll(markdown);

      expect(entries, hasLength(1));
      expect(entries.single.body, isNot(contains('前言')));
    });

    test('空文档不抛异常', () {
      expect(ReleaseEntry.parseAll(''), isEmpty);
    });
  });

  group('当前版本标记', () {
    const entry = ReleaseEntry(
      title: '梨课程 v1.2.2 发布说明',
      version: 'v1.2.2',
      body: '- 甲',
    );

    test('忽略前导 v 与构建号', () {
      expect(entry.matchesVersion('v1.2.2-10126'), isTrue);
      expect(entry.matchesVersion('1.2.2'), isTrue);
    });

    test('版本不同或未知时不标记', () {
      expect(entry.matchesVersion('v1.2.3-10127'), isFalse);
      expect(entry.matchesVersion(null), isFalse);
    });
  });

  group('仓库里的真实发布说明', () {
    final entries = ReleaseEntry.parseAll(releaseNotesMarkdown);

    test('能拆出多个版本，且版本号都可识别', () {
      expect(entries.length, greaterThan(5));
      for (final entry in entries) {
        expect(entry.version, startsWith('v'));
      }
    });

    test('最新一版在最前，并且有引言与正文', () {
      final latest = entries.first;
      expect(latest.summary, isNotNull);
      expect(latest.body.trim(), isNotEmpty);
      expect(latest.bulletCount, greaterThan(0));
    });

    test('带发布日期的条目统一成 YYYY-MM-DD（老版本没写日期也照常展示）', () {
      final dated = entries.where((entry) => entry.date != null).toList();
      expect(dated, isNotEmpty);
      for (final entry in dated) {
        expect(
          entry.date,
          matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
          reason: '${entry.version} 的日期格式不对：${entry.date}',
        );
      }
    });
  });
}
