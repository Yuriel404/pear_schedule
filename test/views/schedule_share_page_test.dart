import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_colors.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/models/schedule_snapshot.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/schedule_share_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

ScheduleSnapshot _snapshot(String owner, {List<SnapshotCourse>? courses}) {
  return ScheduleSnapshot(
    owner: owner,
    createdAt: 1795717000,
    courses:
        courses ??
        const [
          SnapshotCourse(
            title: '大学物理',
            dayIndex: 0,
            startSection: 0,
            sectionCount: 2,
            weeks: [1, 2],
          ),
        ],
  );
}

Map<String, Object?> _expiredRoomSession({String code = '123456'}) {
  final expiredAt =
      DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch ~/
      1000;
  return {
    'code': code,
    'memberId': 'me',
    'token': 'token',
    'nickname': '我',
    'expiresAt': expiredAt,
  };
}

Map<String, Object?> _expiredRoomCache({String code = '123456'}) {
  final expiredAt =
      DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch ~/
      1000;
  return {
    'code': code,
    'expiresAt': expiredAt,
    'ownerId': 'me',
    'members': [
      {
        'id': 'me',
        'nickname': '我',
        'owner': true,
        'snapshot': _snapshot('我').toJson(),
      },
      {
        'id': 'friend',
        'nickname': '小明',
        'owner': false,
        'snapshot': _snapshot(
          '小明',
          courses: const [
            SnapshotCourse(
              title: '线性代数',
              dayIndex: 1,
              startSection: 2,
              sectionCount: 2,
              weeks: [1, 2],
            ),
          ],
        ).toJson(),
      },
    ],
  };
}

Map<String, Object?> _roomSessionJson({
  required String code,
  required String memberId,
  required int expiresAt,
  String pin = '1234',
}) {
  return {
    'code': code,
    'memberId': memberId,
    'token': 'token-$memberId',
    'nickname': '我',
    'expiresAt': expiresAt,
    'pin': pin,
  };
}

Map<String, Object?> _roomInfoJson({
  required String code,
  required String ownerId,
  required String ownerName,
  required String friendId,
  required String friendName,
  required int expiresAt,
}) {
  return {
    'code': code,
    'expiresAt': expiresAt,
    'ownerId': ownerId,
    'members': [
      {
        'id': ownerId,
        'nickname': ownerName,
        'owner': true,
        'snapshot': _snapshot(ownerName).toJson(),
      },
      {
        'id': friendId,
        'nickname': friendName,
        'owner': false,
        'snapshot': _snapshot(
          friendName,
          courses: const [
            SnapshotCourse(
              title: '线性代数',
              dayIndex: 1,
              startSection: 2,
              sectionCount: 2,
              weeks: [1, 2],
            ),
          ],
        ).toJson(),
      },
    ],
  };
}

ThemeData _theme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? const Color(0xFFF8F4FF)
        : const Color(0xFF2A263D),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  Size size = const Size(360, 800),
  List<ScheduleSnapshot> peers = const [],
  List<SnapshotCourse>? peerCourses,
  bool expiredRoom = false,
  String expiredCode = '123456',
  Map<String, Object?>? roomCollection,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({
    'peer_schedule_snapshots::guest': [
      for (final peer in peers)
        _snapshot(peer.owner, courses: peerCourses ?? peer.courses).encode(),
    ],
    if (expiredRoom)
      'share_room_session::guest': jsonEncode(
        _expiredRoomSession(code: expiredCode),
      ),
    if (expiredRoom)
      'share_room_cache::guest': jsonEncode(
        _expiredRoomCache(code: expiredCode),
      ),
    if (roomCollection != null)
      'share_room_collection::guest': jsonEncode(roomCollection),
  });

  final storage = _MemoryStorage()
    ..values.addAll({
      'collaboration_notice_dismissed': true,
      'custom_courses': jsonEncode([
        {
          'id': 'custom-test-1',
          'source': 'custom',
          'title': '测试课程',
          'location': '教一',
          'teacher': '',
          'dayIndex': 2,
          'startSection': 1,
          'sectionCount': 2,
          'color': 0xFF9A8AE6,
          'activeWeeks': [1, 2],
        },
      ]),
    });
  final dependencies = AppDependencies(
    storage: storage,
    agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
  );
  addTearDown(dependencies.dispose);
  await dependencies.settingsRepository.restore();
  await dependencies.scheduleRepository.restore();
  await dependencies.agenda.ready;
  await tester.pumpWidget(
    AppScope(
      dependencies: dependencies,
      child: MaterialApp(
        theme: _theme(Brightness.light),
        home: const ScheduleSharePage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('未加入房间时先显示创建与加入入口，房间号不足 8 位或密码不足 4 位时不可提交', (tester) async {
    await _pumpPage(tester);

    expect(find.text('一起找时间'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-room-create')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-room-join')), findsOneWidget);
    expect(find.text('等待其他成员'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-room-join')));
    await tester.pumpAndSettle();
    expect(find.text('加入房间'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('share-join-code')),
      '1234567',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '加入'))
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const ValueKey('share-join-code')),
      '12345678',
    );
    await tester.enterText(find.byKey(const ValueKey('share-join-pin')), '123');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '加入'))
          .onPressed,
      isNull,
    );

    await tester.enterText(
      find.byKey(const ValueKey('share-join-pin')),
      '1234',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '加入'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('本机导入的同学直接在参与成员里显示与开关，结果空态可一键全选', (tester) async {
    await _pumpPage(tester, peers: [_snapshot('小明')]);

    expect(find.text('参与成员'), findsOneWidget);
    expect(find.text('小明'), findsOneWidget);
    expect(find.text('2 人'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-free-grid')), findsOneWidget);

    await tester.tap(find.text('小明'));
    await tester.pumpAndSettle();

    expect(find.text('1 人'), findsOneWidget);
    expect(find.text('未选择其他成员'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-free-grid')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('share-empty-select-all')));
    await tester.pumpAndSettle();

    expect(find.text('2 人'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-free-grid')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-free-cell-0-0')), findsOneWidget);
  });

  testWidgets('过期房间保留上次同步内容，并提供新建房间入口', (tester) async {
    await _pumpPage(tester, expiredRoom: true);

    expect(find.text('已过期'), findsOneWidget);
    expect(find.text('已过期，显示上次同步的内容'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-new-room')), findsOneWidget);
    expect(find.text('小明'), findsOneWidget);
    expect(find.text('2 人'), findsWidgets);
    expect(find.byKey(const ValueKey('share-free-grid')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-room-refresh')), findsNothing);
  });

  testWidgets('360dp 窄屏下 8 位房间号保持单行，不从中间折行', (tester) async {
    await _pumpPage(tester, expiredRoom: true, expiredCode: '12345678');

    final codeRect = tester.getRect(
      find.byKey(const ValueKey('share-room-code')),
    );
    expect(codeRect.height, lessThan(50));
    expect(codeRect.width, lessThanOrEqualTo(360 - 32 - 36));
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有房间时仍可新建和加入，并能切换本机保存的多个房间', (tester) async {
    final futureAt =
        DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/
        1000;
    const firstCode = '11112222';
    const secondCode = '33334444';
    await _pumpPage(
      tester,
      roomCollection: {
        'activeCode': firstCode,
        'sessions': [
          _roomSessionJson(
            code: firstCode,
            memberId: 'me-a',
            expiresAt: futureAt,
            pin: '1234',
          ),
          _roomSessionJson(
            code: secondCode,
            memberId: 'me-b',
            expiresAt: 0,
            pin: '5678',
          ),
        ],
        'rooms': {
          firstCode: _roomInfoJson(
            code: firstCode,
            ownerId: 'me-a',
            ownerName: '我',
            friendId: 'friend-a',
            friendName: '小明',
            expiresAt: futureAt,
          ),
          secondCode: _roomInfoJson(
            code: secondCode,
            ownerId: 'me-b',
            ownerName: '我',
            friendId: 'friend-b',
            friendName: '小红',
            expiresAt: 0,
          ),
        },
      },
    );

    expect(find.byKey(const ValueKey('share-room-create')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-room-join')), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('share-room-switch-$firstCode')),
          )
          .selected,
      isTrue,
    );
    expect(find.text('小明'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('share-room-switch-$secondCode')),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('share-room-switch-$secondCode')),
          )
          .selected,
      isTrue,
    );
    expect(find.text('小红'), findsOneWidget);
    expect(find.text('永久有效'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final prefs = await SharedPreferences.getInstance();
    final stored =
        jsonDecode(prefs.getString('share_room_collection::guest')!)
            as Map<String, dynamic>;
    expect(stored['activeCode'], secondCode);
    expect((stored['sessions'] as List).length, 2);
  });

  testWidgets('创建房间弹窗可以选择永久有效', (tester) async {
    await _pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('share-room-create')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-create-pin')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-create-ttl')), findsOneWidget);
    expect(find.text('12 小时'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-create-ttl')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('永久有效').last);
    await tester.pumpAndSettle();

    expect(find.text('永久有效'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('时长筛选可重置，筛掉全部时段时显示清除筛选动作', (tester) async {
    final peer = _snapshot(
      '满课同学',
      courses: [
        for (var day = 0; day < 7; day++)
          SnapshotCourse(
            title: '课程$day',
            dayIndex: day,
            startSection: 0,
            sectionCount: 13,
            weeks: const [1, 2],
          ),
      ],
    );
    await _pumpPage(tester, peers: [peer]);

    expect(find.text('没有符合条件的时段'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-result-hero')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-duration-180')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-filter-reset')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-filter-reset')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-filter-reset')), findsNothing);
  });

  testWidgets('导入课表码先在弹窗内校验，格式正确后才加入参与成员', (tester) async {
    await _pumpPage(tester);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-import-code')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('share-import-code')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('share-import-input')),
      '不是课表码',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();

    expect(find.text('课表码无效'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-import-input')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('share-import-input')),
      _snapshot('小明').encode(),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-import-input')), findsNothing);
    await tester.scrollUntilVisible(
      find.text('小明'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('小明'), findsOneWidget);
    expect(find.text('2 人'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('宽屏使用双栏布局，内容不超出视口', (tester) async {
    await _pumpPage(
      tester,
      size: const Size(1180, 900),
      peers: [_snapshot('小明')],
    );

    expect(find.text('参与成员'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-result-hero')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏文字放大后页面不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 760) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await _pumpPage(
      tester,
      size: const Size(320, 760),
      peers: [_snapshot('小明')],
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
