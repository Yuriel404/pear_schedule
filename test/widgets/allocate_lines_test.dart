import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/text_fit.dart';

void main() {
  const lineHeight = 10.0;
  const gap = 2.0;

  LineAllocation allocate({
    required double rows,
    required int neededTitle,
    required int neededSub,
    bool hasSub = true,
  }) {
    return allocateLines(
      availableHeight: rows * lineHeight,
      titleLineHeight: lineHeight,
      subLineHeight: lineHeight,
      neededTitleLines: neededTitle,
      neededSubLines: neededSub,
      gap: gap,
      hasSub: hasSub,
    );
  }

  group('allocateLines 教室优先', () {
    test('空间充足 → 课程名与教室都完整', () {
      final result = allocate(rows: 6, neededTitle: 3, neededSub: 2);
      expect(result.titleLines, 3);
      expect(result.subLines, 2);
    });

    test('4 行 / 课程名 3 / 教室 2 → 教室完整，课程名让位', () {
      final result = allocate(rows: 4, neededTitle: 3, neededSub: 2);
      // 学生要先知道去哪上课：教室完整（2 行），课程名压缩到 1 行并省略。
      expect(result.subLines, 2);
      expect(result.titleLines, 1);
    });

    test('课程名极长也不抢占教室空间', () {
      final result = allocate(rows: 4, neededTitle: 9, neededSub: 2);
      expect(result.subLines, 2);
      expect(result.titleLines, 1);
    });

    test('课程名短时，剩余高度回填给教室', () {
      final result = allocate(rows: 4, neededTitle: 1, neededSub: 5);
      expect(result.titleLines, 1);
      expect(result.subLines, 2); // 4 行 - 课名 1 行 - 间距
    });

    test('教室只要 1 行时，其余都给课程名', () {
      final result = allocate(rows: 5, neededTitle: 4, neededSub: 1);
      expect(result.subLines, 1);
      expect(result.titleLines, 3); // 5 - 教室 1 - 间距(0.2 行)
    });

    test('只剩 2 行：教室连一行都放不下时隐藏，全部给课程名', () {
      final result = allocate(rows: 2, neededTitle: 3, neededSub: 2);
      expect(result.subLines, 0);
      expect(result.titleLines, 2);
    });

    test('只剩 1 行：只显示课程名', () {
      final result = allocate(rows: 1, neededTitle: 3, neededSub: 2);
      expect(result.subLines, 0);
      expect(result.titleLines, 1);
    });

    test('没有教室时全部给课程名', () {
      final result = allocate(
        rows: 5,
        neededTitle: 9,
        neededSub: 0,
        hasSub: false,
      );
      expect(result.titleLines, 5);
      expect(result.subLines, 0);
    });

    test('空间富余时给缓冲行，但缓冲最多多一行（不会大片留白）', () {
      final result = allocate(rows: 10, neededTitle: 2, neededSub: 1);
      // 教室需求 1 行 → 富余空间给它补 1 行缓冲，消除临界误判导致的省略号。
      expect(result.subLines, 2);
      expect(result.subLines, lessThanOrEqualTo(1 + 1));
      expect(result.titleLines, greaterThanOrEqualTo(2));
      expect(result.titleLines, lessThanOrEqualTo(2 + 1));
    });

    test('临界文本（教室只差一点放不下）靠缓冲避免省略号', () {
      // 真实场景：窄列下「Ⅳ-A410」测量为 1 行，渲染却因不到 1px 打省略号。
      // 富余空间补的一行缓冲正好兜住这种临界情况。
      final result = allocate(rows: 9, neededTitle: 5, neededSub: 1);
      expect(result.subLines, 2);
      expect(result.titleLines, greaterThanOrEqualTo(5));
    });

    test('课程名始终至少 1 行（没有课名的卡片不可接受）', () {
      for (final rows in [1.0, 1.5, 2.0, 3.0]) {
        final result = allocate(rows: rows, neededTitle: 4, neededSub: 3);
        expect(result.titleLines, greaterThanOrEqualTo(1));
      }
    });
  });
}
