import 'package:flutter/material.dart';

import '../services/diagnostic_log.dart';
import '../views/evaluation_overview_page.dart'
    deferred as evaluation_overview_page;
import 'deferred_navigation.dart';

/// 所有评教入口共用的跳转：应用中心、成绩页与通知点击都走这里。
Future<void> openEvaluationOverview(
  BuildContext context, {
  DiagnosticLog? diagnostics,
}) {
  return pushDeferredPage(
    context,
    load: evaluation_overview_page.loadLibrary,
    path: '/evaluation',
    label: '教学评价',
    diagnostics: diagnostics,
    builder: () => evaluation_overview_page.EvaluationOverviewPage(),
  );
}
