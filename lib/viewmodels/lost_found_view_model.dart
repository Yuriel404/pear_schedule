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
  final List<LostFoundItem> _items = <LostFoundItem>[];
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  LostFoundType get type => _type;
  String get itemType => _itemType;
  String get searchText => _searchText;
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
      final result = await _api.fetchLostFoundItems(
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
      final result = await _api.fetchLostFoundItems(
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
}
