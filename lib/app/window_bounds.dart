import 'dart:ui';

/// 桌面窗口尺寸与位置存档的编解码、以及「这块矩形还能不能看见」的判定。
///
/// 单独成文件是为了可测：平台通道（`window_manager`）与显示器查询（FFI）都
/// 拿不到真实值，被它们夹在中间的这段纯逻辑就没法验证。这里不 import 任何
/// 插件，只处理 `Rect` 与字符串。
///
/// 数值一律是逻辑像素，与 `window_manager.getBounds()` 的口径一致。
abstract final class WindowBounds {
  /// 回填的窗口至少要和某块显示器的工作区有这么大的可视交集。
  ///
  /// 200×120 大约是标题栏加两行内容的面积：小于这个数等于「只露出一角」，
  /// 用户既不好拖也认不出是什么窗口，不如当没存过重新居中。
  static const double minVisibleWidth = 200;
  static const double minVisibleHeight = 120;

  /// 存档格式：`左,上,宽,高`。不用 JSON：四个数没有结构可讲，多一层解析
  /// 反而多一处能出错的地方。
  static String encode(Rect bounds) =>
      '${bounds.left},${bounds.top},${bounds.width},${bounds.height}';

  /// 解析存档。格式不对、宽高不够最小尺寸都返回 null。
  ///
  /// 这里只做「形状」校验；「还看得见吗」要显示器列表，交给 [visibleIn]。
  static Rect? decode(String? raw, {required Size minimumSize}) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(',');
    if (parts.length != 4) return null;
    final values = <double>[];
    for (final part in parts) {
      final value = double.tryParse(part);
      if (value == null) return null;
      values.add(value);
    }
    final bounds = Rect.fromLTWH(values[0], values[1], values[2], values[3]);
    if (bounds.width < minimumSize.width ||
        bounds.height < minimumSize.height) {
      return null;
    }
    return bounds;
  }

  /// [bounds] 是否还落在 [workAreas] 中某一块内，且交集不小于下限。
  ///
  /// 不能只判 `left >= 0`：副屏可能在主屏右侧（坐标为几千），拔掉之后那个
  /// 坐标依然是正数。只能拿当前显示器列表逐个求交。
  static bool visibleIn(Rect bounds, Iterable<Rect> workAreas) {
    for (final work in workAreas) {
      final overlap = work.intersect(bounds);
      if (overlap.width >= minVisibleWidth &&
          overlap.height >= minVisibleHeight) {
        return true;
      }
    }
    return false;
  }
}
