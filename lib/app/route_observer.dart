import 'package:flutter/widgets.dart';

/// 全局路由观察者。
///
/// 目前只有课表页在用：从「课表协作」返回时要知道自己重新回到最上层，
/// 好把同学课表重新读一遍（叠加层的数据源在协作页里会变）。
///
/// 单独放一个文件而不是挂在 `app.dart` 上，是为了让页面 import 它时
/// 不把整棵根组件依赖拖进来。
final RouteObserver<ModalRoute<void>> appRouteObserver =
    RouteObserver<ModalRoute<void>>();
