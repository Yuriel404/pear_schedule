import 'package:flutter/material.dart';

import '../views/login_page.dart';
import 'app_page_route.dart';
import 'app_scope.dart';
import 'window_size.dart';

/// 打开账号与登录页面。
///
/// 手机端仍是「个人」tab；桌面端导航只保留高频模块，账号改成一个可从导航栏、
/// 顶栏或「去登录」按钮进入的独立页面，返回后回到原来的模块。
Future<void> openAccountDestination(BuildContext context) async {
  final desktop = WindowWidth.of(
    MediaQuery.sizeOf(context).width,
  ).usesSideNavigation;
  if (!desktop) {
    AppScope.of(context).root.selectTab(2);
    return;
  }
  await Navigator.of(context).push(
    appPageRoute<void>(
      context: context,
      builder: (_) => const _DesktopAccountPage(),
      settings: const RouteSettings(name: '/account'),
    ),
  );
}

/// 桌面端账号页：在根路由之上盖一页，带系统返回。
class _DesktopAccountPage extends StatelessWidget {
  const _DesktopAccountPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: SafeArea(child: LoginPage()));
  }
}
