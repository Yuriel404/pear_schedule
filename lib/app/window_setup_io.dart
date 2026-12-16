// 0.6.0 把 0.5.x 那套接口挪到了 `legacy.dart` 并标了 deprecated，新的
// nativeapi 接口是另一套模型（拿 Window 对象、属性监听、EventRequest）。这里
// 只需要「开窗定尺寸、关前记住」，用兼容层是官方文档写给 0.5.x 代码的迁移路径。
// 依赖锁在 0.6.0：被移除时必然伴随一次版本升级，到那时再换新接口。
// ignore_for_file: deprecated_member_use
import 'dart:ui';

import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/legacy.dart';

import 'runtime_support.dart';
import 'window_bounds.dart';

/// 桌面窗口的初始尺寸、最小尺寸与位置记忆。
///
/// 只支持 Windows / macOS / Linux，手机与 Web 直接返回。条件导入只能分出
/// 「原生」与「Web」，分不出原生里的手机，所以这里还要按平台再判一次
/// （判据在 [RuntimeSupport.isDesktop]，与其它能力开关同一处）。
///
/// 用 `legacy.dart` 那个兼容入口而不是新的 nativeapi 接口：新接口要自己拿
/// `Window`、事件订阅换一整套写法，而这里只需要「开窗时定尺寸、关了记住」，
/// 兼容层够用，也少一层平台差异。
///
/// 显示器信息走 `screen_retriever` 0.3.1：它没有原生目录、不注册插件通道，
/// 纯 Dart 调 `nativeapi`（`window_manager` 0.6 的同一个底层），因此不会给
/// 构建加一份要编译的 C++。用途只有一个——判断回填的位置还看不看得见。
///
/// **为什么锁 window_manager 0.6.0**：0.7.x 要求 Flutter 3.50，本项目在
/// 3.47.4，升上去解析直接失败。这条约束写在 `pubspec.yaml` 的注释里。
const double _defaultWidth = 1280;
const double _defaultHeight = 800;

/// 最小窗口尺寸：960×700 是 1024×768 屏减去任务栏后的可用尺寸再留一点余量，
/// 也是断点表里「大屏 + 矮窗口」那一格的实测下限（见 window_size.dart）。
const double _minWidth = 960;
const double _minHeight = 700;

/// 窗口的逻辑尺寸下限，与上面两个常量同源，给 [WindowBounds] 用。
const Size _minimumSize = Size(_minWidth, _minHeight);

const String _boundsKey = 'desktop_window_bounds_v1';
const String _maximizedKey = 'desktop_window_maximized_v1';

_WindowBoundsSaver? _saver;

Rect? _miniRestoreBounds;
bool _miniRestoreMaximized = false;
bool _miniActive = false;

const Size _miniSize = Size(380, 236);
const Size _miniMinimumSize = Size(320, 180);

/// 进入迷你悬浮条形态：隐藏标题栏、不缩放、置顶，并记住原来的窗口位置。
///
/// 只改变窗口形态，不切换页面：显示哪张卡片由 RootPage 决定。进入前记录
/// 窗口是否最大化与原始 bounds，退出时原样还原，用户不必手动再拉回大小。
Future<void> enterDesktopMiniWindow() async {
  if (!RuntimeSupport.isDesktop || _miniActive) return;
  try {
    _miniRestoreMaximized = await windowManager.isMaximized();
    _miniRestoreBounds = _miniRestoreMaximized
        ? null
        : await windowManager.getBounds();
    if (_miniRestoreMaximized) await windowManager.unmaximize();
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setMinimumSize(_miniMinimumSize);
    await windowManager.setResizable(false);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setOpacity(0.97);
    await windowManager.setSize(_miniSize);
    _miniActive = true;
  } catch (_) {
    _miniActive = false;
  }
}

/// 退出迷你悬浮条，恢复普通桌面窗口的尺寸、标题栏与置顶状态。
Future<void> restoreDesktopWindow() async {
  if (!RuntimeSupport.isDesktop) return;
  _miniActive = false;
  try {
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setOpacity(1);
    await windowManager.setResizable(true);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setMinimumSize(_minimumSize);
    if (_miniRestoreMaximized) {
      await windowManager.maximize();
    } else if (_miniRestoreBounds != null) {
      await windowManager.setBounds(_miniRestoreBounds!);
    }
  } catch (_) {
    // 恢复失败不抛给界面：用户可以手动拖动窗口。
  }
  _miniRestoreBounds = null;
  _miniRestoreMaximized = false;
}

/// 迷你卡片顶部的拖动把手：交给系统移动窗口。
Future<void> startDesktopWindowDrag() async {
  if (!RuntimeSupport.isDesktop || !_miniActive) return;
  try {
    await windowManager.startDragging();
  } catch (_) {
    // 无边框窗口在极少数环境不支持；忽略即可，卡片仍可点击返回。
  }
}

/// 初始化桌面窗口。重复调用安全。
Future<void> setUpDesktopWindow() async {
  if (!RuntimeSupport.isDesktop) return;
  try {
    await windowManager.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    final saved = _restoreBounds(prefs.getString(_boundsKey));
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        // 第一次启动给一个能在 1080p 与 2K 屏上都放得下的尺寸；之后用上次关掉
        // 时的位置与尺寸。
        size: saved?.size ?? const Size(_defaultWidth, _defaultHeight),
        minimumSize: _minimumSize,
        // 只有第一次启动才居中：记住位置的机器上再居中会盖掉记忆。
        center: saved == null,
        title: '梨课程',
        titleBarStyle: TitleBarStyle.normal,
      ),
      () async {
        if (saved != null) await windowManager.setBounds(saved);
        if (prefs.getBool(_maximizedKey) ?? false) {
          await windowManager.maximize();
        }
        await windowManager.show();
        await windowManager.focus();
      },
    );
    _saver ??= _WindowBoundsSaver(prefs);
    windowManager.addListener(_saver!);
  } catch (_) {
    // 窗口设置失败不该拦住启动：没有它也能用，只是窗口回到系统默认。
  }
}

/// 读回上次的位置与尺寸，并确认它还在某块显示器上。
///
/// 多屏用户拔掉外接屏、改了分辨率或缩放到 150% 之后，存档里的坐标可能是屏幕
/// 之外的，窗口会开在看不见的地方。这种情况按「没存过」处理，让调用方居中。
Rect? _restoreBounds(String? raw) {
  final bounds = WindowBounds.decode(raw, minimumSize: _minimumSize);
  if (bounds == null) return null;
  final workAreas = _workAreas();
  // 一块都查不到（FFI 不可用、平台不支持）时不否定存档：宁可位置不理想，也
  // 不要在正常机器上把用户记住的位置丢掉。
  if (workAreas.isEmpty) return bounds;
  return WindowBounds.visibleIn(bounds, workAreas) ? bounds : null;
}

/// 当前所有显示器的工作区（显示器减去任务栏/Dock/菜单栏）。
///
/// 每次启动现查，不缓存：插拔显示器和改分辨率都发生在上一次运行之后。
List<Rect> _workAreas() {
  final areas = <Rect>[];
  try {
    for (final display in DisplayManager.instance.getAll()) {
      final work = display.workArea;
      areas.add(Rect.fromLTWH(work.x, work.y, work.width, work.height));
    }
  } catch (_) {
    // FFI 不可用或平台不支持：交给调用方按「查不到」处理。
  }
  return areas;
}

/// 记录窗口位置、尺寸与最大化状态。
///
/// 只在移动/缩放**结束**时写（这两个回调本身就是手势结束才发），不在拖动
/// 过程中写——每帧落盘一次是没必要的磁盘操作。最大化时不记尺寸：那个尺寸是
/// 桌面尺寸，还原后会撑满整屏。
class _WindowBoundsSaver with WindowListener {
  _WindowBoundsSaver(this._prefs);

  final SharedPreferences _prefs;

  @override
  void onWindowMoved() => _save();

  @override
  void onWindowResized() => _save();

  @override
  void onWindowMaximize() => _prefs.setBool(_maximizedKey, true);

  @override
  void onWindowUnmaximize() {
    _prefs.setBool(_maximizedKey, false);
    _save();
  }

  Future<void> _save() async {
    try {
      if (await windowManager.isMaximized()) return;
      final bounds = await windowManager.getBounds();
      if (bounds.width < _minWidth || bounds.height < _minHeight) return;
      await _prefs.setString(_boundsKey, WindowBounds.encode(bounds));
    } catch (_) {
      // 记录位置失败无关紧要，下一次重新开窗走默认值。
    }
  }
}
