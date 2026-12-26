import 'dart:convert';

import 'package:njust_schedule/data/agenda_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/models/app_center_layout.dart';
import 'package:njust_schedule/models/dorm_energy_memo.dart';
import 'package:njust_schedule/repositories/feature_guide_store.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/apps_page.dart';
import 'package:njust_schedule/widgets/exam_score_carousel.dart';

/// 内存版存档，与 `test/repositories/settings_repository_test.dart` 里的同款。
class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

/// 设置一改，[TodayWidgetSync] 会排一个 2 秒的防抖任务去刷新桌面小组件。
/// 测试里必须把这个定时器走完，否则框架会判定 "A Timer is still pending"。
Future<void> _flushWidgetSync(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  Future<AppDependencies> pumpApps(
    WidgetTester tester, {
    // 360×800 逻辑像素，接近最常见的手机尺寸。
    Size logicalSize = const Size(360, 800),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = logicalSize * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      // 日程仓库在移动端走 Drift：测试里给一个内存库，不碰真实文件。
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    // 依赖里带了定时器（诊断上报、会话落盘等），不释放会让测试框架报
    // "A Timer is still pending"。
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.settingsRepository.acceptCurrentPolicy(
      dataCollection: false,
    );
    // 旧用例关注页面原有布局；首次引导另有专门用例，这里先标记已看过，避免
    // 遮罩拦住后续点击。
    for (final feature in FeatureGuideStore.features) {
      await dependencies.featureGuides.markSeen(feature.key);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(dependencies: dependencies, child: const AppsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 依赖里有一个 2 秒的一次性定时器（启动后的延迟任务），不把它走完，
    // 测试结束时框架会判定 "A Timer is still pending"。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    return dependencies;
  }

  testWidgets('默认是卡片布局，18 个入口渲染在网格里', (tester) async {
    final dependencies = await pumpApps(tester);

    expect(
      dependencies.settingsRepository.appCenterLayout,
      AppCenterLayout.card,
    );
    expect(find.text('应用中心'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    // 没有收藏时不出现分区标题，保持升级前的观感。
    expect(find.text('常用'), findsNothing);
    expect(find.text('成绩学分'), findsOneWidget);
  });

  testWidgets('教学评价卡片显示真实副标题，不落到占位文案', (tester) async {
    await pumpApps(tester);

    final card = find.ancestor(
      of: find.text('教学评价'),
      matching: find.byType(InkWell),
    );
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('登录后可用')),
      findsOneWidget,
    );
    expect(find.text('功能入口预留'), findsNothing);
    await _flushWidgetSync(tester);
  });

  testWidgets('桌面宽窗搜索收进标题行，页面不溢出', (tester) async {
    await pumpApps(tester, logicalSize: const Size(1280, 800));

    expect(find.text('常用服务与全部校园入口'), findsOneWidget);
    final title = tester.getCenter(find.text('应用中心'));
    final search = tester.getCenter(find.text('搜索功能'));
    // 两者属于同一行标题区，中心高度差在半行内。
    expect((title.dy - search.dy).abs(), lessThan(20));
    expect(tester.takeException(), isNull);
    // 宽屏下搜索仍在，编辑按钮也保留。
    expect(find.text('编辑'), findsOneWidget);
    await _flushWidgetSync(tester);
  });

  testWidgets('840 宽屏标题行同样放下搜索与编辑，不溢出', (tester) async {
    await pumpApps(tester, logicalSize: const Size(840, 800));

    expect(find.text('应用中心'), findsOneWidget);
    expect(find.text('搜索功能'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _flushWidgetSync(tester);
  });

  testWidgets('桌面快捷操作引导可收起，并写入偏好', (tester) async {
    final dependencies = await pumpApps(
      tester,
      logicalSize: const Size(1280, 800),
    );

    expect(find.text('桌面快捷操作'), findsOneWidget);
    expect(find.text('查看快捷键'), findsOneWidget);

    await tester.tap(find.byTooltip('收起，不再显示'));
    await tester.pumpAndSettle();
    expect(find.text('桌面快捷操作'), findsNothing);
    expect(dependencies.settingsRepository.desktopGuideDismissed, isTrue);
    await _flushWidgetSync(tester);
  });

  testWidgets('窄屏不显示桌面快捷操作引导', (tester) async {
    await pumpApps(tester, logicalSize: const Size(390, 844));

    expect(find.text('桌面快捷操作'), findsNothing);
    expect(tester.takeException(), isNull);
    await _flushWidgetSync(tester);
  });

  testWidgets('搜索无结果时给出可执行的「清除搜索」', (tester) async {
    await pumpApps(tester);

    await tester.enterText(find.byType(TextField), '不存在的功能');
    await tester.pumpAndSettle();
    expect(find.textContaining('没有匹配'), findsOneWidget);
    expect(find.text('清除搜索'), findsOneWidget);

    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('清除搜索'), findsNothing);
    expect(find.text('成绩学分'), findsOneWidget);
    await _flushWidgetSync(tester);
  });

  testWidgets('窄屏 + 大字号下三种布局都不溢出', (tester) async {
    // 320dp 宽 + 系统字体 1.3 倍：最能暴露换行与固定高度算错的情况。
    final dependencies = await pumpApps(
      tester,
      logicalSize: const Size(320, 640),
      textScale: 1.3,
    );

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();

    for (final layout in AppCenterLayout.values) {
      await tester.tap(find.text(layout.label));
      await tester.pumpAndSettle();
      expect(dependencies.settingsRepository.appCenterLayout, layout);
      // 溢出会以 RenderFlex overflow 异常让本用例直接失败。
      expect(tester.takeException(), isNull);
    }
    await _flushWidgetSync(tester);
  });

  testWidgets('编辑态可以切换三种布局，切换后立即生效并持久化', (tester) async {
    final dependencies = await pumpApps(tester);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);
    expect(find.text('点星标加入常用，最多 8 个'), findsOneWidget);

    for (final layout in [
      AppCenterLayout.grid,
      AppCenterLayout.list,
      AppCenterLayout.card,
    ]) {
      await tester.tap(find.text(layout.label));
      await tester.pumpAndSettle();
      expect(dependencies.settingsRepository.appCenterLayout, layout);
    }
    await _flushWidgetSync(tester);
  });

  testWidgets('编辑态点入口等于收藏，退出编辑后入口置顶到「常用」', (tester) async {
    final dependencies = await pumpApps(tester);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();

    // 编辑态下点击不跳转，只切换收藏。
    await tester.tap(find.text('i图书馆'));
    await tester.pumpAndSettle();
    expect(dependencies.settingsRepository.appCenterFavorites, ['library']);
    expect(find.text('常用'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);

    // 再点一次取消收藏，分区标题应当消失。
    await tester.tap(find.text('i图书馆').last);
    await tester.pumpAndSettle();
    expect(dependencies.settingsRepository.appCenterFavorites, isEmpty);
    expect(find.text('常用'), findsNothing);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    await _flushWidgetSync(tester);
  });

  testWidgets('长按普通入口进入编辑态，长按「设置」保留构建信息入口', (tester) async {
    await pumpApps(tester);

    await tester.longPress(find.text('成绩学分'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    // 「设置」卡片的隐藏入口优先级更高，不能被编辑态吃掉。
    // 它在网格最后一行，先滚到可见位置再长按。
    // 搜索框内部也有 Scrollable，这里必须指定页面的 CustomScrollView，
    // 否则 scrollUntilVisible 会命中多个 Scrollable。
    await tester.scrollUntilVisible(
      find.text('设置'),
      300,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsNothing);
    await _flushWidgetSync(tester);
  });

  testWidgets('宿舍电费卡片描述列出已添加的宿舍', (tester) async {
    final dependencies = await pumpApps(tester);
    expect(find.text('查询和充值宿舍电费'), findsOneWidget);

    await dependencies.settingsRepository.setDormEnergyMemos(const [
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307-C',
        balance: 447.12,
        key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3173&1307-C房间',
      ),
      DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: '27舍1307客厅',
        balance: 40.54,
        key: '0&南京理工大学|270&27舍 孝陵卫校区|013&第13层|3175&1307客厅',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('27舍1307-C、27舍1307客厅'), findsOneWidget);

    await dependencies.settingsRepository.setDormEnergyMemos(const []);
    await tester.pumpAndSettle();
    expect(find.text('查询和充值宿舍电费'), findsOneWidget);
    await _flushWidgetSync(tester);
  });

  testWidgets('编辑态：宽屏提供「侧边栏应用」入口', (tester) async {
    await pumpApps(tester, logicalSize: const Size(1280, 800));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('侧边栏应用'), findsOneWidget);
    await _flushWidgetSync(tester);
  });

  testWidgets('编辑态：手机端不提供「侧边栏应用」入口', (tester) async {
    await pumpApps(tester);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('侧边栏应用'), findsNothing);
    await _flushWidgetSync(tester);
  });

  testWidgets('主题切换后应用页面仍正常显示', (tester) async {
    final dependencies = await pumpApps(tester);

    final settings = dependencies.settingsRepository;
    await settings.setThemeMode('dark');
    await tester.pumpAndSettle();
    expect(find.text('应用中心'), findsOneWidget);
    expect(settings.themeMode, 'dark');

    await settings.setThemeMode('light');
    await tester.pumpAndSettle();
    expect(find.text('应用中心'), findsOneWidget);
    expect(settings.themeMode, 'light');
    await _flushWidgetSync(tester);
  });

  testWidgets('提醒条显示后切换浅色/深色主题不消失', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final storage = _MemoryStorage();
    // 预置“已读考试”轮播档案：模拟用户此前已看过提醒，再次主动显示。
    final examKey = [
      'C001',
      '高等数学',
      '2099-01-10 09:00~11:00',
      'A101',
    ].join('|');
    await storage.setString(
      'last_login_student_id',
      'S1',
    );
    await storage.setString(
      'exam_alert_carousel_exam_keys',
      '{"S1":["$examKey"]}',
    );
    final examJson = {
      'semester': '2025-2026-1',
      'courseCode': 'C001',
      'courseName': '高等数学',
      'examTime': '2099-01-10 09:00~11:00',
      'examRoom': 'A101',
      'seatNumber': '12',
    };
    await storage.setString(
      'exam_entries',
      jsonEncode([examJson]),
    );

    final dependencies = AppDependencies(
      storage: storage,
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.settingsRepository.acceptCurrentPolicy(
      dataCollection: false,
    );
    await dependencies.settingsRepository.setExamScoreCarouselDismissed(true);
    for (final feature in FeatureGuideStore.features) {
      await dependencies.featureGuides.markSeen(feature.key);
    }
    // 标记登录态：应用页轮播只在已登录时加载；并从存档恢复账号与考试数据。
    await dependencies.account.restore();
    dependencies.account.markSessionRestored();
    await dependencies.examsRepository.restore();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppScope(dependencies: dependencies, child: const AppsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // 打开提醒面板，主动“显示提醒条”。
    await tester.tap(find.byTooltip('考试与成绩提醒'));
    await tester.pumpAndSettle();
    expect(find.text('显示提醒条'), findsOneWidget);
    await tester.tap(find.text('显示提醒条'));
    await tester.pumpAndSettle();
    expect(find.byType(ExamScoreCarousel), findsOneWidget);

    // 切到深色：提醒条必须仍然显示，不能因为主题重建被收起来。
    await dependencies.settingsRepository.setThemeMode('dark');
    await tester.pumpAndSettle();
    expect(find.byType(ExamScoreCarousel), findsOneWidget);

    // 再切回浅色：同样保留。
    await dependencies.settingsRepository.setThemeMode('light');
    await tester.pumpAndSettle();
    expect(find.byType(ExamScoreCarousel), findsOneWidget);
    await _flushWidgetSync(tester);
  });
}
