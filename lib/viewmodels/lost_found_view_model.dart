import 'dart:typed_data';

import '../models/lost_found_item.dart';
import '../services/njust_jwc_service.dart';
import 'view_model.dart';

/// 失物招领列表的状态：类型 / 类别筛选、关键词、分页与加载更多。
class LostFoundViewModel extends ViewModel {
  LostFoundViewModel(this._api) : super(const []);

  final NjustJwcService _api;

  static const int pageSize = 10;

  /// null 表示「全部」：失物与招领合并展示。
  LostFoundType? _type;

  /// 「全部」模式下记住每条记录的实际类型，详情页要用。
  final Map<String, LostFoundType> _typeByWid = {};

  String _itemType = 'all';
  String _searchText = '';
  bool _mine = false;
  final List<LostFoundItem> _items = <LostFoundItem>[];
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  bool _loadingMore = false;
  int _requestId = 0;
  String? _error;

  /// 是否已经跑过一次加载（成功或失败都算）。
  ///
  /// 首次进页面时 load 在 postFrame 里发起，那一帧 _loading 还是 false；
  /// 没有这个标记，界面会先闪一下「没有找到相关记录」再切成骨架。
  bool _everLoaded = false;

  LostFoundType? get type => _type;

  /// 某条记录实际属于招领还是失物。
  ///
  /// 「全部」模式下两类混在同一个列表里，详情与编辑都必须知道具体类型。
  LostFoundType typeOf(LostFoundItem item) =>
      _type ?? _typeByWid[item.wid] ?? LostFoundType.found;

  String get itemType => _itemType;
  String get searchText => _searchText;
  bool get mine => _mine;
  List<LostFoundItem> get items => List.unmodifiable(_items);
  int get total => _total;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  String? get error => _error;
  bool get hasMore => _items.length < _total;

  /// 首次加载尚未返回：这一帧就该显示骨架，而不是空态。
  ///
  /// 口径与师生服务平台的 initialLoading 一致；失败也会结束这个状态，
  /// 好让错误页露出来（见 load 的 finally）。
  bool get initialLoading => !_everLoaded && _items.isEmpty;
  bool get isEmpty =>
      !initialLoading && !_loading && _error == null && _items.isEmpty;
  bool get isLoggedIn => _api.isLoggedIn;

  /// 取一页数据；「全部」模式并发请求两类后按发布时间合并。
  Future<({List<LostFoundItem> items, int total})> _fetchPage(
    int page, {
    required LostFoundType? type,
    required String itemType,
    required String searchText,
    required bool mine,
  }) async {
    if (type != null) {
      final result = await _fetchByType(
        type,
        page,
        itemType: itemType,
        searchText: searchText,
        mine: mine,
      );
      _rememberType(result.items, type);
      return result;
    }
    final results = await Future.wait([
      _fetchByType(
        LostFoundType.found,
        page,
        itemType: itemType,
        searchText: searchText,
        mine: mine,
      ),
      _fetchByType(
        LostFoundType.lost,
        page,
        itemType: itemType,
        searchText: searchText,
        mine: mine,
      ),
    ]);
    _rememberType(results[0].items, LostFoundType.found);
    _rememberType(results[1].items, LostFoundType.lost);
    final merged = <LostFoundItem>[...results[0].items, ...results[1].items]
      ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
    return (items: merged, total: results[0].total + results[1].total);
  }

  Future<({List<LostFoundItem> items, int total})> _fetchByType(
    LostFoundType type,
    int page, {
    required String itemType,
    required String searchText,
    required bool mine,
  }) {
    if (mine) {
      // 「我发布的」走 PC 端全量接口：移动端那套只返回进行中的记录，
      // 已关闭的历史拿不到。它一次给全量，因此不再分页。
      return _api.fetchMyAllLostFound(type: type);
    }
    return _api.fetchLostFoundItems(
      type: type,
      itemType: itemType,
      searchText: searchText,
      pageNumber: page,
      pageSize: pageSize,
    );
  }

  /// 进行中的记录（「我发布的」用）。
  List<LostFoundItem> get activeItems =>
      _items.where((item) => !item.isClosed).toList();

  /// 已结束的记录：已归还 / 已找到，或被作者删除。
  List<LostFoundItem> get closedItems =>
      _items.where((item) => item.isClosed).toList();

  void _rememberType(List<LostFoundItem> items, LostFoundType type) {
    for (final item in items) {
      _typeByWid[item.wid] = type;
    }
  }

  /// 首次进入或筛选变化时调用；[reset] 为 true 时清空旧列表。
  Future<void> load({bool reset = true}) async {
    // 与师生服务平台一致：筛选变化时开启新一轮请求，旧响应按序号丢弃。
    final requestId = ++_requestId;
    _loading = true;
    _loadingMore = false;
    _error = null;
    final type = _type;
    final itemType = _itemType;
    final searchText = _searchText;
    final mine = _mine;
    if (reset) {
      _items.clear();
      _typeByWid.clear();
      _page = 1;
    }
    // 「点了页面但一直停在骨架屏」时，这条记录是唯一能证明"请求到底发没发"
    // 的依据：有开始无 HTTP 记录 = 卡在发请求之前（例如 ehall 换票挂住）。
    final stopwatch = Stopwatch()..start();
    _diag(
      '加载失物招领',
      '第 $_page 页，类型=${type?.code ?? '全部'}，类别=$itemType，'
          '关键词=${searchText.isEmpty ? '无' : searchText}，'
          '范围=${mine ? '我发布的' : '全部内容'}，'
          '登录态=${_api.isLoggedIn ? '有效' : '无'}',
    );
    notifyListeners();
    try {
      final result = await _fetchPage(
        _page,
        type: type,
        itemType: itemType,
        searchText: searchText,
        mine: mine,
      );
      if (requestId != _requestId) return;
      _total = result.total;
      _items
        ..clear()
        ..addAll(result.items);
    } catch (error) {
      if (requestId != _requestId) return;
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (requestId == _requestId) {
        _loading = false;
        // 失败也算「跑过一次」：否则错误态会被 initialLoading 一直盖成骨架。
        _everLoaded = true;
        final error = _error;
        _diag(
          '加载失物招领结束',
          '耗时 ${stopwatch.elapsedMilliseconds}ms，'
              '${_items.length} 条 / 共 $_total 条'
              '${error == null ? '' : '，失败：$error'}',
          isError: error != null,
        );
        notifyListeners();
      }
    }
  }

  /// 写一条诊断记录（诊断日志关闭时是空操作）。
  void _diag(String step, String detail, {bool isError = false}) {
    _api.diagnostics?.add(step: step, detail: detail, isError: isError);
  }

  /// 滚到底部加载下一页。
  Future<void> loadMore() async {
    if (_loading || _loadingMore || !hasMore) return;
    final requestId = _requestId;
    final type = _type;
    final itemType = _itemType;
    final searchText = _searchText;
    final mine = _mine;
    _loadingMore = true;
    notifyListeners();
    try {
      final nextPage = _page + 1;
      final result = await _fetchPage(
        nextPage,
        type: type,
        itemType: itemType,
        searchText: searchText,
        mine: mine,
      );
      if (requestId != _requestId) return;
      _page = nextPage;
      _total = result.total;
      final existing = {for (final item in _items) item.wid};
      _items.addAll(result.items.where((item) => !existing.contains(item.wid)));
    } catch (error) {
      if (requestId != _requestId) return;
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (requestId == _requestId) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  /// 切换到「我发布的」，只按类型分页，类别与关键词不参与。
  void setMine(bool value) {
    if (_mine == value) return;
    _mine = value;
    _items.clear();
    _total = 0;
    _page = 1;
    _error = null;
    notifyListeners();
    load();
  }

  /// 关闭（删除）一条自己发布的记录。
  /// 把已关闭的记录重新置为进行中，并刷新列表。
  Future<void> reactivate(LostFoundDetail detail, LostFoundType type) async {
    await _api.reactivateLostFound(type: type, detail: detail);
    await load(reset: true);
  }

  Future<void> closeItem(LostFoundItem item) async {
    await _api.removeLostFoundItem(
      item.wid,
      isLost: typeOf(item) == LostFoundType.lost,
      ownerId: item.ownerId,
    );
    _items.removeWhere((entry) => entry.wid == item.wid);
    if (_total > 0) _total -= 1;
    notifyListeners();
  }

  void setType(LostFoundType? value) {
    if (_type == value) return;
    _type = value;
    _items.clear();
    _total = 0;
    _page = 1;
    _error = null;
    notifyListeners();
    load();
  }

  void setItemType(String value) {
    if (_itemType == value) return;
    _itemType = value;
    _items.clear();
    _total = 0;
    _page = 1;
    _error = null;
    notifyListeners();
    load();
  }

  void setSearchText(String value) {
    if (_searchText == value) return;
    _searchText = value;
    notifyListeners();
  }

  Future<void> applySearch() => load();

  Future<LostFoundDetail?> fetchDetail(String wid, LostFoundType type) =>
      _api.fetchLostFoundDetail(wid, type: type);

  final Map<String, Future<Uint8List?>> _thumbnailCache = {};

  /// 列表缩略图；按图片 token 缓存 Future，滚动重建不会重复下载。
  Future<Uint8List?> thumbnailOf(LostFoundItem item) {
    final token = item.imageToken;
    if (token == null || token.isEmpty) return Future.value(null);
    return _thumbnailCache.putIfAbsent(
      token,
      () => _api.fetchLostFoundThumbnail(token),
    );
  }

  /// 详情原图；每次详情加载只请求一次。
  Future<Uint8List?> originalImageOf(LostFoundDetail detail) {
    final token = detail.imageToken;
    if (token == null || token.isEmpty) return Future.value(null);
    return _api.fetchLostFoundOriginalImage(token);
  }

  /// 发布表单预填用：学号、姓名、手机号（原值，可能带 `86-` 前缀）。
  Future<({String id, String name, String phone})> fetchUser() =>
      _api.fetchEhallUser();

  /// 上传配图，返回可写入 WPZP 的 token。
  Future<String> uploadImage(Uint8List bytes, String filename) =>
      _api.uploadLostFoundImage(bytes: bytes, filename: filename);

  /// 发布一条记录，返回新记录的 WID。
  Future<String> publish({
    required LostFoundType type,
    required String title,
    required String description,
    required String categoryCode,
    required String contactName,
    required String contactPhone,
    required String contactType,
    String pickupPlace = '线下联系自取',
    String? imageToken,
    String? wid,
    String? ownerId,
  }) => _api.publishLostFound(
    type: type,
    title: title,
    description: description,
    categoryCode: categoryCode,
    contactName: contactName,
    contactPhone: contactPhone,
    contactType: contactType,
    pickupPlace: pickupPlace,
    imageToken: imageToken,
    wid: wid,
    ownerId: ownerId,
  );
}
