import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:njust_schedule/services/cached_image_store.dart';
import 'package:njust_schedule/services/image_cache_key.dart';
import 'package:njust_schedule/services/image_save_service.dart';
import 'package:njust_schedule/views/campus_tools_page.dart';
import 'package:njust_schedule/widgets/cached_network_image.dart';
import 'package:photo_view/photo_view.dart';

const _imageUrl =
    'https://course-cdn.njust.store/NJUSTSchedule/imgs/CampusMap2.jpg';

/// 1×1 的合法 PNG，仅用于让解码流程可以正常走通。
final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

List<int> _sampleBytes() => List<int>.generate(64, (index) => index);

void main() {
  group('imageCacheFileName', () {
    test('同一 URL 生成稳定文件名', () {
      expect(imageCacheFileName(_imageUrl), imageCacheFileName(_imageUrl));
    });

    test('不同 URL 不会互相覆盖', () {
      expect(
        imageCacheFileName('https://example.com/a.jpg'),
        isNot(imageCacheFileName('https://example.com/b.jpg')),
      );
    });

    test('非 ASCII 与查询参数不会产生非法文件名', () {
      final name = imageCacheFileName(
        'https://example.com/img/校园 地图.jpg?a=1&b=2',
      );
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains(r'\')));
      expect(name, isNot(contains('?')));
      expect(name, isNot(contains(' ')));
    });

    test('超长文件名被截断且保留扩展名', () {
      final name = imageCacheFileName('https://example.com/${'x' * 300}.jpg');
      expect(name.length, lessThan(80));
      expect(name, endsWith('.jpg'));
    });

    test('校验信息文件名与图片文件名成对出现', () {
      expect(
        imageCacheMetaFileName(_imageUrl),
        '${imageCacheFileName(_imageUrl)}.meta',
      );
    });
  });

  group('loadCachedImageBytes', () {
    late Directory cacheDirectory;
    late int requestCount;

    setUp(() {
      cacheDirectory = Directory.systemTemp.createTempSync('image_cache_test');
      requestCount = 0;
    });

    tearDown(() {
      if (cacheDirectory.existsSync()) {
        cacheDirectory.deleteSync(recursive: true);
      }
    });

    File cacheFile() => File(
      '${cacheDirectory.path}${Platform.pathSeparator}${imageCacheFileName(_imageUrl)}',
    );

    File metaFile() => File(
      '${cacheDirectory.path}${Platform.pathSeparator}${imageCacheMetaFileName(_imageUrl)}',
    );

    Map<String, dynamic> readMeta() =>
        jsonDecode(metaFile().readAsStringSync()) as Map<String, dynamic>;

    http.Client downloadingClient(List<int> bytes, {String? etag = '"v1"'}) {
      return MockClient((request) async {
        requestCount++;
        return http.Response.bytes(
          bytes,
          200,
          headers: etag == null ? const {} : {'etag': etag},
        );
      });
    }

    test('首次调用下载并写入磁盘缓存与校验信息', () async {
      final bytes = _sampleBytes();

      final loaded = await loadCachedImageBytes(
        _imageUrl,
        client: downloadingClient(bytes),
        cacheDirectory: cacheDirectory,
      );

      expect(loaded, equals(bytes));
      expect(requestCount, 1);
      expect(cacheFile().readAsBytesSync(), equals(bytes));
      expect(readMeta()['etag'], '"v1"');
    });

    test('校验窗口内重复加载不再发起请求', () async {
      final bytes = _sampleBytes();
      final client = downloadingClient(bytes);

      await loadCachedImageBytes(
        _imageUrl,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      final second = await loadCachedImageBytes(
        _imageUrl,
        client: client,
        cacheDirectory: cacheDirectory,
      );

      expect(second, equals(bytes));
      expect(requestCount, 1);
    });

    test('超出窗口后带 If-None-Match 主动校验，304 复用缓存且不改写字节', () async {
      final bytes = _sampleBytes();
      String? sentIfNoneMatch;
      final client = MockClient((request) async {
        requestCount++;
        sentIfNoneMatch = request.headers['if-none-match'];
        if (sentIfNoneMatch != null) {
          return http.Response.bytes(
            const <int>[],
            304,
            headers: const {'etag': '"v1"'},
          );
        }
        return http.Response.bytes(bytes, 200, headers: const {'etag': '"v1"'});
      });

      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      expect(sentIfNoneMatch, isNull, reason: '首次下载不应带校验头');

      final second = await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );

      expect(second, equals(bytes));
      expect(requestCount, 2);
      expect(sentIfNoneMatch, '"v1"', reason: '应当带上上次记录的 ETag');
      expect(cacheFile().readAsBytesSync(), equals(bytes));
    });

    test('304 会刷新校验时间，窗口内不再重复请求', () async {
      final bytes = _sampleBytes();
      final client = MockClient((request) async {
        requestCount++;
        if (request.headers.containsKey('if-none-match')) {
          return http.Response.bytes(
            const <int>[],
            304,
            headers: const {'etag': '"v1"'},
          );
        }
        return http.Response.bytes(bytes, 200, headers: const {'etag': '"v1"'});
      });

      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      expect(requestCount, 2);

      // 304 之后 validatedAt 被刷新，窗口内应当直接复用。
      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: const Duration(minutes: 5),
        client: client,
        cacheDirectory: cacheDirectory,
      );
      expect(requestCount, 2);
    });

    test('服务端返回 200 时替换缓存与校验信息', () async {
      final original = _sampleBytes();
      final updated = List<int>.generate(32, (index) => 255 - index);
      final client = MockClient((request) async {
        requestCount++;
        if (request.headers.containsKey('if-none-match')) {
          return http.Response.bytes(
            updated,
            200,
            headers: const {'etag': '"v2"'},
          );
        }
        return http.Response.bytes(
          original,
          200,
          headers: const {'etag': '"v1"'},
        );
      });

      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      final refreshed = await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );

      expect(refreshed, equals(updated));
      expect(cacheFile().readAsBytesSync(), equals(updated));
      expect(readMeta()['etag'], '"v2"');
    });

    test('服务端未提供校验信息时退化为按 maxAge 判断', () async {
      final bytes = _sampleBytes();
      final client = downloadingClient(bytes, etag: null);

      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      final reused = await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        maxAge: const Duration(days: 1),
        client: client,
        cacheDirectory: cacheDirectory,
      );
      expect(reused, equals(bytes));
      expect(requestCount, 1);

      await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        maxAge: Duration.zero,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      expect(requestCount, 2);
    });

    test('校验时网络失败会退回磁盘缓存', () async {
      final bytes = _sampleBytes();

      await loadCachedImageBytes(
        _imageUrl,
        client: downloadingClient(bytes),
        cacheDirectory: cacheDirectory,
      );

      final failingClient = MockClient((request) async {
        requestCount++;
        throw const SocketException('网络不可用');
      });
      final loaded = await loadCachedImageBytes(
        _imageUrl,
        revalidateAfter: Duration.zero,
        client: failingClient,
        cacheDirectory: cacheDirectory,
      );

      expect(loaded, equals(bytes));
      expect(requestCount, 2);
    });

    test('forceRefresh 跳过缓存直接下载', () async {
      final client = downloadingClient(_sampleBytes());

      await loadCachedImageBytes(
        _imageUrl,
        client: client,
        cacheDirectory: cacheDirectory,
      );
      await loadCachedImageBytes(
        _imageUrl,
        forceRefresh: true,
        client: client,
        cacheDirectory: cacheDirectory,
      );

      expect(requestCount, 2);
    });

    test('无缓存且网络失败时抛出异常', () async {
      final failingClient = MockClient((request) async {
        throw const SocketException('网络不可用');
      });

      await expectLater(
        loadCachedImageBytes(
          _imageUrl,
          client: failingClient,
          cacheDirectory: cacheDirectory,
        ),
        throwsA(isA<SocketException>()),
      );
      expect(cacheFile().existsSync(), isFalse);
    });

    test('非 200 响应且无缓存时抛出异常且不写缓存', () async {
      final client = MockClient((request) async => http.Response('nope', 404));

      await expectLater(
        loadCachedImageBytes(
          _imageUrl,
          client: client,
          cacheDirectory: cacheDirectory,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(cacheFile().existsSync(), isFalse);
    });
  });

  group('buildImageSaveFileName', () {
    test('包含标题与时间戳', () {
      final name = buildImageSaveFileName(
        title: '江阴地图',
        timestamp: DateTime(2026, 9, 22, 12, 5, 1),
      );
      expect(name, '梨课程_江阴地图_20260922_120501.jpg');
    });

    test('标题中的非法字符会被替换', () {
      final name = buildImageSaveFileName(
        title: 'a/b:c*d?e',
        timestamp: DateTime(2026, 1, 2, 3, 4, 5),
      );
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains(':')));
      expect(name, isNot(contains('*')));
      expect(name, isNot(contains('?')));
      expect(name, endsWith('.jpg'));
    });

    test('同一图片不同时刻保存不会重名', () {
      final first = buildImageSaveFileName(
        title: '校历',
        timestamp: DateTime(2026, 9, 22, 12, 5, 1),
      );
      final second = buildImageSaveFileName(
        title: '校历',
        timestamp: DateTime(2026, 9, 22, 12, 5, 2),
      );
      expect(first, isNot(second));
    });
  });

  group('CachedNetworkImage', () {
    testWidgets('解码尺寸限制在布局范围内，并按比例缩放', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 2),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 100,
                height: 50,
                child: CachedNetworkImage(
                  url: 'https://example.com/a.png',
                  loader: (url) async => _pngBytes,
                ),
              ),
            ),
          ),
        ),
      );
      // FutureBuilder 拿到字节后再走一帧。
      await tester.pump();
      await tester.pump();

      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      expect(provider.width, 200, reason: '100 逻辑像素 × dpr 2');
      expect(provider.height, 100, reason: '50 逻辑像素 × dpr 2');
      expect(provider.policy, ResizeImagePolicy.fit);
    });

    testWidgets('decodedScale 会放大解码尺寸', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 1),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 100,
                height: 100,
                child: CachedNetworkImage(
                  url: 'https://example.com/a.png',
                  decodedScale: 2,
                  loader: (url) async => _pngBytes,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final provider =
          tester.widget<Image>(find.byType(Image)).image as ResizeImage;
      expect(provider.width, 200);
      expect(provider.height, 200);
    });

    testWidgets('reloadToken 变化会重新读取字节', (tester) async {
      var loadCount = 0;
      Future<Uint8List> loader(String url) async {
        loadCount++;
        return _pngBytes;
      }

      Widget build(int token) => MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 1),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 50,
              height: 50,
              child: CachedNetworkImage(
                url: 'https://example.com/a.png',
                reloadToken: token,
                loader: loader,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(build(0));
      await tester.pump();
      await tester.pump();
      expect(loadCount, 1);

      await tester.pumpWidget(build(1));
      await tester.pump();
      await tester.pump();
      expect(loadCount, 2, reason: 'reloadToken 变化应当触发重新读取');
    });

    testWidgets('长按卡片（含标题区域）会触发保存流程', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: CampusToolsPage()));
      await tester.pump();

      // 长按卡片标题，而不是图片区域：整张卡片都应当是热区。
      await tester.longPress(find.text('校历'));
      await tester.pump();

      expect(find.textContaining('正在保存'), findsOneWidget);
    });

    testWidgets('长按预览页大图会触发保存流程', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: CampusToolsPage()));
      await tester.pump();

      await tester.tap(find.byType(CachedNetworkImage).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.longPress(find.byType(PhotoView));
      await tester.pump();

      expect(find.textContaining('正在保存'), findsOneWidget);
    });

    testWidgets('加载失败时渲染 errorBuilder', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CachedNetworkImage(
            url: 'https://example.com/a.png',
            loader: (url) async => throw const SocketException('网络不可用'),
            errorBuilder: (context, error) => const Text('加载失败'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('加载失败'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });
  });
}
