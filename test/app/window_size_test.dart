import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/window_size.dart';

void main() {
  group('WindowWidth.of', () {
    test('四个区间的边界取值', () {
      expect(WindowWidth.of(0), WindowWidth.compact);
      expect(WindowWidth.of(599.9), WindowWidth.compact);
      expect(WindowWidth.of(600), WindowWidth.medium);
      expect(WindowWidth.of(839.9), WindowWidth.medium);
      expect(WindowWidth.of(840), WindowWidth.expanded);
      expect(WindowWidth.of(1199.9), WindowWidth.expanded);
      expect(WindowWidth.of(1200), WindowWidth.large);
      expect(WindowWidth.of(2560), WindowWidth.large);
    });

    test('侧边导航从 medium 起生效', () {
      expect(WindowWidth.compact.usesSideNavigation, isFalse);
      expect(WindowWidth.medium.usesSideNavigation, isTrue);
      expect(WindowWidth.expanded.usesSideNavigation, isTrue);
      expect(WindowWidth.large.usesSideNavigation, isTrue);
    });

    test('常驻详情面板只在 large 生效', () {
      expect(WindowWidth.compact.canDockDetailPanel, isFalse);
      expect(WindowWidth.medium.canDockDetailPanel, isFalse);
      expect(WindowWidth.expanded.canDockDetailPanel, isFalse);
      expect(WindowWidth.large.canDockDetailPanel, isTrue);
    });
  });

  group('WindowHeight.of', () {
    test('三档的边界取值', () {
      expect(WindowHeight.of(0), WindowHeight.short);
      expect(WindowHeight.of(619.9), WindowHeight.short);
      expect(WindowHeight.of(620), WindowHeight.normal);
      expect(WindowHeight.of(899.9), WindowHeight.normal);
      expect(WindowHeight.of(900), WindowHeight.tall);
      expect(WindowHeight.of(1440), WindowHeight.tall);
    });
  });

  group('平板横屏与桌面窗口的典型尺寸', () {
    test('1024×768 落在 expanded 与 normal', () {
      expect(WindowWidth.of(1024), WindowWidth.expanded);
      expect(WindowHeight.of(768), WindowHeight.normal);
    });

    test('1280×800 落在 large 与 normal', () {
      expect(WindowWidth.of(1280), WindowWidth.large);
      expect(WindowHeight.of(800), WindowHeight.normal);
    });

    test('桌面默认窗口 1280×800 可以常驻面板', () {
      expect(WindowWidth.of(1280).canDockDetailPanel, isTrue);
    });

    test('最小窗口 960×700 不开常驻面板', () {
      expect(WindowWidth.of(960), WindowWidth.expanded);
      expect(WindowWidth.of(960).canDockDetailPanel, isFalse);
    });
  });
}
