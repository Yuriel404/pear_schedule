import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_bounds.dart';

/// 桌面窗口位置存档：编解码与「还看不看得见」判定。
///
/// 这两段逻辑被平台通道夹在中间，真机上很难构造场景（拔掉副屏、改缩放），
/// 所以把它们从 `window_setup_io.dart` 抽出来钉在这里。
void main() {
  const minimum = Size(960, 700);

  group('encode / decode', () {
    test('编解码往返不丢精度', () {
      const bounds = Rect.fromLTWH(-1200.5, 40.25, 1600, 900);
      expect(WindowBounds.decode(WindowBounds.encode(bounds),
          minimumSize: minimum), bounds);
    });

    test('没有存档、空串、字段数不对都返回 null', () {
      expect(WindowBounds.decode(null, minimumSize: minimum), isNull);
      expect(WindowBounds.decode('', minimumSize: minimum), isNull);
      expect(WindowBounds.decode('10,20,1280', minimumSize: minimum), isNull);
      expect(
          WindowBounds.decode('10,20,1280,800,5', minimumSize: minimum), isNull);
    });

    test('有非数字字段就整条作废，不猜缺省值', () {
      expect(WindowBounds.decode('10,20,abc,800', minimumSize: minimum), isNull);
      expect(WindowBounds.decode('10,20,1280,', minimumSize: minimum), isNull);
    });

    test('宽或高小于最小尺寸视为没存过', () {
      expect(
          WindowBounds.decode('0,0,959,800', minimumSize: minimum), isNull);
      expect(
          WindowBounds.decode('0,0,1280,699', minimumSize: minimum), isNull);
      expect(
          WindowBounds.decode('0,0,960,700', minimumSize: minimum), isNotNull);
    });

    test('负坐标是合法的（主屏左边有副屏）', () {
      final decoded =
          WindowBounds.decode('-1920,0,1280,800', minimumSize: minimum);
      expect(decoded, const Rect.fromLTWH(-1920, 0, 1280, 800));
    });
  });

  group('visibleIn', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1040);

    test('完全在主屏工作区内', () {
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(100, 100, 1280, 800), [primary]),
          isTrue);
    });

    test('拔掉右侧副屏后坐标仍为正数，但已经没有交集', () {
      const onRemovedDisplay = Rect.fromLTWH(2000, 100, 1280, 800);
      expect(WindowBounds.visibleIn(onRemovedDisplay, [primary]), isFalse);
    });

    test('拔掉左侧副屏后坐标为负，同样没有交集', () {
      const onRemovedDisplay = Rect.fromLTWH(-2000, 100, 1280, 800);
      expect(WindowBounds.visibleIn(onRemovedDisplay, [primary]), isFalse);
    });

    test('左侧副屏还在时负坐标可见', () {
      const left = Rect.fromLTWH(-1920, 0, 1920, 1040);
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(-1900, 100, 1280, 800), [primary, left]),
          isTrue);
    });

    test('只露一角但小于可视下限算看不见', () {
      // 右边缘只剩 150 宽的可视区，低于 200 的下限。
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(1770, 100, 1280, 800), [primary]),
          isFalse);
      // 220 宽、140 高：过了高限（120）与宽限（200）。
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(1700, 900, 1280, 800), [primary]),
          isTrue);
    });

    test('窗口比显示器大时按交集宽度判，仍算可见', () {
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(-2000, -2000, 5000, 5000), [primary]),
          isTrue);
    });

    test('显示器列表为空时不判定为可见（由调用方决定是否信任存档）', () {
      expect(
          WindowBounds.visibleIn(
              const Rect.fromLTWH(100, 100, 1280, 800), const []),
          isFalse);
    });
  });
}
