import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/semester_date_catalog.dart';

void main() {
  group('校历解析', () {
    final catalog = SemesterDateCatalog.tryParse({
      'updatedAt': '2026-07-20',
      'semesters': [
        {
          'term': '2026-2027-1',
          'name': '2026-2027学年第1学期',
          'startDate': '2026-08-24',
        },
        {'term': '2026-2027-2', 'startDate': '2026-09-14'},
      ],
    })!;

    test('一份文件里的两个学期都能查到', () {
      expect(catalog.isEmpty, isFalse);
      expect(catalog.items, hasLength(2));
      expect(catalog.dateOf('2026-2027-1'), DateTime(2026, 8, 24));
      expect(catalog.dateOf('2026-2027-2'), DateTime(2026, 9, 14));
    });

    test('可读名称也能命中（研究生教务给的是文本）', () {
      expect(catalog.dateOf('2026-2027学年第1学期'), DateTime(2026, 8, 24));
    });

    test('研究生门户的秋 / 春学期能命中 -1 / -2 条目', () {
      expect(catalog.dateOf('2026-2027秋学期'), DateTime(2026, 8, 24));
      expect(catalog.dateOf('2026-2027春学期'), DateTime(2026, 9, 14));
    });

    test('没有的学期返回 null，而不是抛异常', () {
      expect(catalog.dateOf('2025-2026-2'), isNull);
    });
  });

  group('容错', () {
    test('各种日期写法都能解析', () {
      final parsed = SemesterDateCatalog.tryParse({
        'semesters': [
          {'term': '1', 'startDate': '2026-08-24'},
          {'term': '2', 'startDate': '2026/8/25'},
          {'term': '3', 'startDate': '2026-08-26 00:00:00'},
        ],
      })!;
      expect(parsed.dateOf('1'), DateTime(2026, 8, 24));
      expect(parsed.dateOf('2'), DateTime(2026, 8, 25));
      expect(parsed.dateOf('3'), DateTime(2026, 8, 26));
    });

    test('"学期 → 日期"字典也支持', () {
      final parsed = SemesterDateCatalog.tryParse({
        '2026-2027-1': '2026-08-24',
        '2026-2027-2': {'startDate': '2026-09-14'},
      })!;
      expect(parsed.dateOf('2026-2027-1'), DateTime(2026, 8, 24));
      expect(parsed.dateOf('2026-2027-2'), DateTime(2026, 9, 14));
    });

    test('坏条目只跳过，不影响其它学期', () {
      final parsed = SemesterDateCatalog.tryParse({
        'semesters': [
          {'startDate': '2026-08-24'}, // 缺 term
          {'term': 'x'}, // 缺日期
          {'term': '2026-2027-1', 'startDate': '2026-02-31'}, // 日期不存在
          '这不是对象',
          {'term': '2026-2027-2', 'startDate': '2026-09-14'},
        ],
      })!;
      expect(parsed.items, hasLength(1));
      expect(parsed.dateOf('2026-2027-2'), DateTime(2026, 9, 14));
    });

    test('结构完全不对 → null', () {
      expect(SemesterDateCatalog.tryParse(42), isNull);
      expect(SemesterDateCatalog.tryParse(null), isNull);
    });
  });

  group('学期标识归一化', () {
    test('教务值 / 斜杠 / 可读文本归一到同一个 key', () {
      expect(normalizeTermKey('2026-2027-1'), '2026-2027-1');
      expect(normalizeTermKey('2026/2027/1'), '2026-2027-1');
      expect(normalizeTermKey('2026-2027学年第1学期'), '2026-2027-1');
      expect(normalizeTermKey(' 2026-2027-1 '), '2026-2027-1');
    });

    test('研究生门户的秋学期 / 春学期映射到 -1 / -2', () {
      expect(normalizeTermKey('2026-2027秋学期'), '2026-2027-1');
      expect(normalizeTermKey('2026-2027春学期'), '2026-2027-2');
      expect(normalizeTermKey('2026-2027学年秋季学期'), '2026-2027-1');
      expect(normalizeTermKey('2026—2027 春季'), '2026-2027-2');
    });

    test('不认识的写法原样保留，仍能精确匹配', () {
      expect(normalizeTermKey('2026秋季'), '2026秋季');
    });
  });

  test('日期文案统一补零', () {
    expect(formatSemesterDate(DateTime(2026, 8, 4)), '2026-08-04');
  });

  group('fromEntries（教务处条目合并）', () {
    test('追加教务处条目后可按学期查到，来源标记保留', () {
      final base = SemesterDateCatalog.tryParse({
        'semesters': [
          {'term': '2026-2027-1', 'startDate': '2026-08-24'},
        ],
      })!;
      final merged = SemesterDateCatalog.fromEntries([
        ...base.items,
        SemesterDateEntry(
          term: '2026-2027-2',
          startDate: DateTime(2027, 2, 22),
          fromAcademicAffairs: true,
        ),
      ]);
      expect(merged.dateOf('2026-2027-1'), DateTime(2026, 8, 24));
      expect(merged.dateOf('2026-2027-2'), DateTime(2027, 2, 22));
      expect(merged.entryOf('2026-2027-2')!.fromAcademicAffairs, isTrue);
      expect(merged.entryOf('2026-2027-1')!.fromAcademicAffairs, isFalse);
    });

    test('先出现的条目优先，合并不会覆盖云端已有学期', () {
      final merged = SemesterDateCatalog.fromEntries([
        SemesterDateEntry(
          term: '2026-2027-1',
          startDate: DateTime(2026, 8, 24),
        ),
        SemesterDateEntry(
          term: '2026-2027-1',
          startDate: DateTime(2026, 8, 31),
        ),
      ]);
      expect(merged.dateOf('2026-2027-1'), DateTime(2026, 8, 24));
    });

    test('空列表返回空校历', () {
      expect(SemesterDateCatalog.fromEntries(const []).isEmpty, isTrue);
    });
  });

  group('学年年份推断（教学周历只有月日时补全年份）', () {
    test('秋季学期在学年第 1 年，春季学期在第 2 年', () {
      expect(inferAcademicYearForTerm('2026-2027-1'), 2026);
      expect(inferAcademicYearForTerm('2026-2027-2'), 2027);
      expect(inferAcademicYearForTerm('2026-2027-3'), 2027);
    });

    test('可读名称 / 斜杠写法同样能推断', () {
      expect(inferAcademicYearForTerm('2026-2027学年第1学期'), 2026);
      expect(inferAcademicYearForTerm('2026/2027/2'), 2027);
      expect(inferAcademicYearForTerm('2026-2027秋学期'), 2026);
      expect(inferAcademicYearForTerm('2026-2027春学期'), 2027);
    });

    test('识别不出学期标识时返回 null', () {
      expect(inferAcademicYearForTerm('2026秋季'), isNull);
      expect(inferAcademicYearForTerm(''), isNull);
    });

    test('学期序号识别（缺省按秋季处理）', () {
      expect(semesterIndexOf('2026-2027-2'), 2);
      expect(semesterIndexOf('乱写的'), 1);
    });
  });
}
