import 'dart:typed_data';

import '../models/lost_found_item.dart';
import '../services/njust_jwc_service.dart';
import 'view_model.dart';

/// 失物招领列表的状态：类型 / 类别筛选、关键词、分页与加载更多。
class LostFoundViewModel extends ViewModel {
  LostFoundViewModel(this._api) : super(const []);

  final NjustJwcService _api;

  static const int pageSize = 10;

  LostFoundType _type = LostFoundType.found;
  String _itemType = 'all';
  String _searchText = '';
  bool _mine = false;
  final List<LostFoundItem> _items = <LostFoundItem>[];
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  LostFoundType get type => _type;
  String get itemType => _itemType;
  String get searchText => _searchText;
  bool get mine => _mine;
  List<LostFoundItem> get items => List.unmodifiable(_items);
  int get total => _total;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  String? get error => _error;
  bool get hasMore => _items.length < _total;
  bool get isEmpty => !_loading && _error == null && _items.isEmpty;
  bool get isLoggedIn => _api.isLoggedIn;

  /// 首次进入或筛选变化时调用；[reset] 为 true 时清空旧列表。
  Future<void> load({bool reset = true}) async {
    if (_loading) return;
    _loading = true;
    _error = null;
    if (reset) {
      _items.clear();
      _page = 1;
    }
    notifyListeners();
    try {
      final result = _mine
          ? await _api.fetchMyLostFoundItems(
              type: _type,
              pageNumber: _page,
              pageSize: pageSize,
            )
          : await _api.fetchLostFoundItems(
              type: _type,
              itemType: _itemType,
              searchText: _searchText,
              pageNumber: _page,
              pageSize: pageSize,
            );
      _total = result.total;
      _items
        ..clear()
        ..addAll(result.items);
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 滚到底部加载下一页。
  Future<void> loadMore() async {
    if (_loading || _loadingMore || !hasMore) return;
    _loadingMore = true;
    notifyListeners();
    try {
      final nextPage = _page + 1;
      final result = _mine
          ? await _api.fetchMyLostFoundItems(
              type: _type,
              pageNumber: nextPage,
              pageSize: pageSize,
            )
          : await _api.fetchLostFoundItems(
              type: _type,
              itemType: _itemType,
              searchText: _searchText,
              pageNumber: nextPage,
              pageSize: pageSize,
            );
      _page = nextPage;
      _total = result.total;
      final existing = {for (final item in _items) item.wid};
      _items.addAll(result.items.where((item) => !existing.contains(item.wid)));
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      _loadingMore = false;
      notifyListeners();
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
  Future<void> closeItem(LostFoundItem item) async {
    await _api.removeLostFoundItem(item.wid);
    _items.removeWhere((entry) => entry.wid == item.wid);
    if (_total > 0) _total -= 1;
    notifyListeners();
  }

  void setType(LostFoundType value) {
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

  /// 发布表单预填用：学号、姓名、带 86- 前缀的手机号。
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
  );
}
