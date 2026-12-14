import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/library_book.dart';
import 'package:njust_schedule/services/library_opac_service.dart';
import 'package:njust_schedule/views/library_page.dart';

class _FakeLibraryService extends LibraryOpacService {
  @override
  Future<List<String>> fetchHotKeywords({bool refresh = false}) async =>
      const [];

  @override
  Future<List<LibraryHotBook>> fetchHotLendBooks({
    bool refresh = false,
  }) async => const [];

  @override
  Future<LibrarySearchResult> search({
    required String keyword,
    String fieldCode = '',
    int page = 1,
    int pageSize = 20,
    String sortField = 'relevance',
    String sortType = 'desc',
    String campus = 'all',
  }) async {
    return const LibrarySearchResult(
      total: 1,
      books: [
        LibraryBook(
          title: '数据结构',
          author: '严蔚敏',
          publisher: '清华大学出版社',
          pubYear: '2018',
          isbn: '9787302511234',
          callNo: 'TP311.12/503',
          docTypeName: '中文图书',
          marcRecNo: '123456',
          copies: 2,
        ),
      ],
    );
  }

  @override
  Future<List<LibraryHolding>> holdings(String marcRecNo) async {
    return const [
      LibraryHolding(
        callNo: 'TP311.12/503',
        barcode: 'B0001',
        volume: '-',
        location: '南京校区—自科图书阅览室（504室）',
        status: '可借',
      ),
      LibraryHolding(
        callNo: 'TP311.12/503',
        barcode: 'B0002',
        volume: '-',
        location: '南京校区—自科图书阅览室（504室）',
        status: '借出',
      ),
    ];
  }

  @override
  void close() {}
}

void main() {
  testWidgets('检索结果卡片展示书目与可借状态，点开按校区分组显示馆藏', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple),
        ),
        home: LibraryPage(service: _FakeLibraryService()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('检索馆藏'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '数据结构');
    await tester.tap(find.widgetWithText(FilledButton, '检索'));
    await tester.pumpAndSettle();

    expect(find.text('数据结构'), findsWidgets);
    expect(find.text('共 1 条馆藏'), findsOneWidget);
    expect(find.text('严蔚敏'), findsOneWidget);
    expect(find.text('TP311.12/503'), findsOneWidget);
    expect(find.text('馆藏 2 册'), findsOneWidget);
    expect(find.text('查看馆藏'), findsOneWidget);

    await tester.tap(find.text('数据结构').last);
    await tester.pumpAndSettle();

    expect(find.text('收起馆藏'), findsOneWidget);
    expect(find.text('自科图书阅览室（504室）'), findsNWidgets(2));
    expect(find.text('可借 1/2'), findsOneWidget);
    expect(find.text('可借 1'), findsOneWidget);
  });

  testWidgets('窄屏 320 + 200% 字号下结果卡片与馆藏不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple),
        ),
        home: LibraryPage(service: _FakeLibraryService()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '数据结构');
    await tester.tap(find.widgetWithText(FilledButton, '检索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据结构').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('自科图书阅览室（504室）'), findsNWidgets(2));
  });
}
