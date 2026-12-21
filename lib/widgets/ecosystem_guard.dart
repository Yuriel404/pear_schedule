import 'package:flutter/material.dart';

import '../services/account_center_controller.dart';
import '../services/account_center_feature.dart';
import '../services/oauth_navigation.dart';
import 'set_password_dialog.dart';

/// 进入生态应用前的统一拦截。
///
/// 生态应用（食堂点评等）只认用户中心签发的令牌，所以打开之前必须确认这一次
/// 能拿到令牌。三种情况分开处理：已有令牌直接放行；已有密码或社交绑定就走一
/// 次授权；两者都没有必须先设密码，否则授权回来仍然免密不了。
extension EcosystemGuard on AccountCenterController {
  /// 返回 true 表示可以继续打开生态应用。
  ///
  /// 返回 false 只表示用户中途放弃或授权页打不开，调用方不要再往下走。
  Future<bool> ensureEcosystemReady(BuildContext context) async {
    if (!kAccountCenterEnabled) return true;
    switch (ecosystemReadiness) {
      case EcosystemReadiness.ready:
      case EcosystemReadiness.unknown:
        return true;

      case EcosystemReadiness.needsSetPassword:
        final done = await SetPasswordDialog.show(context, controller: this);
        if (!done || !context.mounted) return done;
        // 设密只解决「以后能免密登录」。当前还没有官方令牌，需要紧接着完成
        // 一次授权，把单点登录会话建立起来。
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('密码已设置，接下来登录一次账号中心即可免密进入')),
        );
        return _startUserCenterLogin(context);

      case EcosystemReadiness.needsUserCenterLogin:
        return _startUserCenterLogin(context);
    }
  }

  Future<bool> _startUserCenterLogin(BuildContext context) async {
    final uri = await beginUserCenterLogin();
    final opened = await openAuthorizationPage(uri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开账号中心')));
    }
    return opened;
  }
}
