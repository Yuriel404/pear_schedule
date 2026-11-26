import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/zxzx_consult.dart';
import '../services/njust_jwc_service.dart';
import 'view_model.dart';

/// 主页的三个分区。
enum ZxzxSection { browse, mine }

/// 师生服务平台（在线咨询）的状态。
///
/// 三个分区各自持有列表、分页与加载状态；咨询区 / 类型字典在首次进入时
/// 拉一次，浏览过滤与提问表单共用。写操作（提问 / 追问 / 删除）只涉及
/// 学生本人可用的接口。
class ZxzxConsultViewModel extends ViewModel {
  ZxzxConsultViewModel(this._api) : super(const []);

  final NjustJwcService _api;

  static const int pageSize = 10;

  ZxzxSection _section = ZxzxSection.browse;

  // 咨询区 / 类型字典（浏览过滤与提问表单共用）。
  List<ZxzxZone> _zones = const [];
  List<ZxzxConsultType> _types = const [];

  // 咨询浏览。
  final List<ZxzxConsultItem> _items = <ZxzxConsultItem>[];
  ZxzxZone? _zone;
  String _searchText = '';
  int _browseTotal = 0;
  int _browsePage = 1;
  bool _loading = false;
  int _browseRequestId = 0;
  Future<void>? _dictionaryLoad;

  /// 是否已经跑过一次加载。
  ///
  /// 首次进页面时 [load] 是在 postFrame 里发起的，那一帧 `_loading` 还是
  /// false，界面会先闪出「没有找到相关咨询」再变。用这个标记把它挡住。
  bool _everLoaded = false;
  bool _loadingMore = false;
  String? _error;

  // 我的咨询。
  final List<ZxzxConsultItem> _mineItems = <ZxzxConsultItem>[];
  int _mineTotal = 0;
  int _minePage = 1;
  bool _mineLoading = false;
  bool _mineLoadingMore = false;
  String? _mineError;
  bool _mineLoaded = false;

  ZxzxSection get section => _section;
  List<ZxzxZone> get zones => _zones;
  List<ZxzxConsultType> get types => _types;
  ZxzxZone? get zone => _zone;
  String get searchText => _searchText;
  bool get isLoggedIn => _api.isLoggedIn;

  /// 任一分区在加载中（刷新按钮据此禁用）。
  bool get busy => _loading || _mineLoading;

  /// 把异常转成给用户看的文案（去掉 Exception: 前缀）。
  String messageOf(Object error) => _message(error);

  List<ZxzxConsultItem> get items => List.unmodifiable(_items);
  int get browseTotal => _browseTotal;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  String? get error => _error;
  bool get hasMore => _items.length < _browseTotal;

  /// 首次加载尚未返回：界面应显示转圈而不是空态。
  bool get initialLoading => !_everLoaded && _items.isEmpty;
  bool get isBrowseEmpty => !_loading && _error == null && _items.isEmpty;

  List<ZxzxConsultItem> get mineItems => List.unmodifiable(_mineItems);
  int get mineTotal => _mineTotal;
  bool get mineLoading => _mineLoading;
  bool get mineLoadingMore => _mineLoadingMore;
  String? get mineError => _mineError;
  bool get mineHasMore => _mineItems.length < _mineTotal;
  bool get isMineEmpty =>
      !_mineLoading && _mineError == null && _mineItems.isEmpty;

  /// 首次进入或筛选变化时调用；[reset] 为 true 时清空旧列表。
  Future<void> load({bool reset = true}) async {
    // 筛选条件可能在请求途中被用户改掉。每次都启动一轮新请求，并用序号
    // 丢弃旧响应，不能因为上一轮还 loading 就忽略这次条件。
    final requestId = ++_browseRequestId;
    _loading = true;
    _loadingMore = false;
    _error = null;
    final zoneId = _zone?.wid ?? 'ALL';
    final search = _searchText;
    if (reset) {
      _items.clear();
      _browsePage = 1;
      // 字典失败不阻塞列表：咨询区过滤退化成「全部」，提问页里再兜底。
      //
      // 但要**串行**等待：字典与列表并发时，三个请求会同时撞上会话失效、
      // 同时去换票，而 CAS 的 ST 只能用一次，并发换票必然互相打断。
      await _ensureDictionaries();
    }
    if (requestId != _browseRequestId) return;
    final stopwatch = Stopwatch()..start();
    // 字典在 reset 时是串行前置步骤：它挂住的话列表请求根本发不出去，
    // 页面却已经因为 _loading=true 停在骨架屏。这条记录能把这个区别说清楚。
    _diag(
      '加载师生服务平台',
      '第 $_browsePage 页，咨询区=$zoneId，'
          '关键词=${search.isEmpty ? '无' : search}，'
          '字典=${_zones.length} 区 / ${_types.length} 类，'
          '登录态=${_api.isLoggedIn ? '有效' : '无'}',
    );
    notifyListeners();
    try {
      final result = await _api.fetchConsultingList(
        zone: zoneId,
        search: search,
        pageNumber: _browsePage,
        pageSize: pageSize,
      );
      if (requestId != _browseRequestId) return;
      _browseTotal = result.total;
      _items
        ..clear()
        ..addAll(result.items);
    } catch (error) {
      if (requestId != _browseRequestId) return;
      _error = _message(error);
    } finally {
      if (requestId == _browseRequestId) {
        _loading = false;
        // 失败也算「跑过一次」：否则错误态会被 initialLoading 一直盖成转圈。
        _everLoaded = true;
        final error = _error;
        _diag(
          '加载师生服务平台结束',
          '耗时 ${stopwatch.elapsedMilliseconds}ms，'
              '${_items.length} 条 / 共 $_browseTotal 条'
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
    final requestId = _browseRequestId;
    final zoneId = _zone?.wid ?? 'ALL';
    final search = _searchText;
    _loadingMore = true;
    notifyListeners();
    try {
      final nextPage = _browsePage + 1;
      final result = await _api.fetchConsultingList(
        zone: zoneId,
        search: search,
        pageNumber: nextPage,
        pageSize: pageSize,
      );
      if (requestId != _browseRequestId) return;
      _browsePage = nextPage;
      _browseTotal = result.total;
      final existing = {for (final item in _items) item.wid};
      _items.addAll(result.items.where((item) => !existing.contains(item.wid)));
    } catch (error) {
      if (requestId != _browseRequestId) return;
      _error = _message(error);
    } finally {
      if (requestId == _browseRequestId) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  /// 切换分区；「我的咨询」在首次进入时才拉取。
  void setSection(ZxzxSection value) {
    if (_section == value) return;
    _section = value;
    notifyListeners();
    switch (value) {
      case ZxzxSection.browse:
        if (_items.isEmpty && _error == null) load();
      case ZxzxSection.mine:
        if (!_mineLoaded) _loadMine();
    }
  }

  void setZone(ZxzxZone? value) {
    if (identical(_zone, value)) return;
    _zone = value;
    _items.clear();
    _browseTotal = 0;
    _browsePage = 1;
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

  /// 拉取咨询区 / 类型字典；提问页在字典缺失时用它重试。
  Future<void> reloadDictionaries() async {
    try {
      // 串行而非并发：两者都要经过同一个 ehall 会话，并发会在会话失效时
      // 各换一张 ST，后一张必然把前一张作废。
      final zones = await _api.fetchConsultZones();
      final types = await _api.fetchConsultTypes();
      _zones = zones;
      _types = types;
      notifyListeners();
    } catch (error) {
      // 保留空字典：浏览页隐藏咨询区过滤，提问页提示用户稍后再试。
      // 但失败必须留痕：之前这里完全静默，字典拉不到时页面看起来只是"少了个筛选"。
      _diag(
        '咨询区字典加载失败',
        '保留空字典继续；${_message(error)}',
        isError: true,
      );
    }
  }

  /// 浏览页只在字典为空时加载；筛选变化不应重新请求两份字典。
  Future<void> _ensureDictionaries() {
    if (_zones.isNotEmpty && _types.isNotEmpty) {
      return Future<void>.value();
    }
    final active = _dictionaryLoad;
    if (active != null) return active;
    late final Future<void> future;
    final stopwatch = Stopwatch()..start();
    _diag('加载咨询区字典', '开始拉咨询区与咨询类型（串行，先于列表请求）');
    future = reloadDictionaries().whenComplete(() {
      if (identical(_dictionaryLoad, future)) _dictionaryLoad = null;
      _diag(
        '加载咨询区字典结束',
        '耗时 ${stopwatch.elapsedMilliseconds}ms，'
            '${_zones.length} 个区 / ${_types.length} 个类型',
      );
    });
    _dictionaryLoad = future;
    return future;
  }

  // ---------------------------------------------------------------------------
  // 我的咨询
  // ---------------------------------------------------------------------------

  Future<void> _loadMine({bool reset = true}) async {
    if (_mineLoading) return;
    _mineLoading = true;
    _mineError = null;
    if (reset) {
      _mineItems.clear();
      _minePage = 1;
    }
    notifyListeners();
    try {
      final result = await _api.fetchMyConsultingList(
        pageNumber: _minePage,
        pageSize: pageSize,
      );
      _mineTotal = result.total;
      _mineLoaded = true;
      _mineItems
        ..clear()
        ..addAll(result.items);
    } catch (error) {
      _mineError = _message(error);
    } finally {
      _mineLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMineMore() async {
    if (_mineLoading || _mineLoadingMore || !mineHasMore) return;
    _mineLoadingMore = true;
    notifyListeners();
    try {
      final nextPage = _minePage + 1;
      final result = await _api.fetchMyConsultingList(
        pageNumber: nextPage,
        pageSize: pageSize,
      );
      _minePage = nextPage;
      _mineTotal = result.total;
      final existing = {for (final item in _mineItems) item.wid};
      _mineItems.addAll(
        result.items.where((item) => !existing.contains(item.wid)),
      );
    } catch (error) {
      _mineError = _message(error);
    } finally {
      _mineLoadingMore = false;
      notifyListeners();
    }
  }

  /// 发布 / 删除 / 追问之后刷新「我的咨询」。
  Future<void> refreshMine() => _loadMine();

  /// 删除自己的一条咨询。
  Future<void> removeMine(ZxzxConsultItem item) async {
    await _api.removeConsult(item.wid);
    _mineItems.removeWhere((entry) => entry.wid == item.wid);
    if (_mineTotal > 0) _mineTotal -= 1;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 写操作与图片
  // ---------------------------------------------------------------------------

  /// 发布一条咨询。多张配图共用一个客户端生成的 fileToken，全部上传成功
  /// 后再发布；发布失败时已传的临时图不影响重试（重试会重新上传）。
  Future<void> ask({
    required String title,
    required String content,
    required String zoneId,
    required String typeId,
    String phone = '',
    String complaintRequest = '',
    List<(Uint8List, String)> images = const [],
  }) async {
    var imageToken = '';
    if (images.isNotEmpty) {
      imageToken = _newFileToken();
      for (final (bytes, filename) in images) {
        await _api.uploadConsultImage(
          bytes: bytes,
          filename: filename,
          fileToken: imageToken,
        );
      }
    }
    await _api.createConsult(
      title: title,
      content: content,
      zoneId: zoneId,
      typeId: typeId,
      phone: phone,
      complaintRequest: complaintRequest,
      imageToken: imageToken,
    );
  }

  /// 提问表单预填用：学号、姓名、手机号。
  Future<({String id, String name, String phone})> fetchUser() =>
      _api.fetchEhallUser();

  /// 咨询详情。
  ///
  /// **优先用列表里的数据**：PC 端列表每条都带 `HFFINAL` / `HFFINALSTR`
  /// （部门最终回复正文）与 `HFRXMFINAL` / `HFSJFINAL`，信息是完整的；
  /// 而移动端详情接口（唯一保留的移动端接口）返回的 `HF` 常为 null，
  /// 只能给出「有没有回复」的元数据，正文是空的。
  ///
  /// 列表里找不到（比如深链接直接进详情）才回退到移动端详情接口。
  Future<ZxzxConsultDetail?> fetchDetail(String wid) async {
    for (final item in [..._items, ..._mineItems]) {
      if (item.wid != wid) continue;
      // 列表行缺问题正文时不要用它拼详情：个别接口只给标题，直接返回会
      // 让详情页只剩一个空壳。交给下面的详情接口补全。
      if (item.content.isEmpty) break;
      return ZxzxConsultDetail(
        item: item,
        replies: [
          if (item.replyContent.isNotEmpty)
            ZxzxReply(
              replier: item.replier,
              replierId: item.replierId,
              repliedAt: item.repliedAt,
              content: item.replyContent,
              // 标题行显示部门，署名行显示「姓名（工号）」。
              zoneName: item.zoneName,
            ),
        ],
      );
    }
    return _api.fetchConsultDetail(wid);
  }

  /// 详情页回复正文缺失时的补全（规范 §3.2 的 search 定向检索）。
  ///
  /// 「我的咨询」回退到移动端备用通道后，行内没有回复字段，详情只有
  /// 回复人 / 时间这类元数据；正文只能用 PC 列表的「咨询区 + 标题」
  /// 定向检索补。取不到返回 null（界面显示引导文案，不算错误）。
  Future<ZxzxReply?> resolveReplyText(ZxzxConsultItem item) async {
    final reply = await _api.fetchConsultReplyText(
      wid: item.wid,
      title: item.title,
      zoneId: item.zoneId,
    );
    if (reply == null) return null;
    return ZxzxReply(
      replier: reply.replier,
      // PC 定向检索的行自带 HFR/ HFRFINAL（工号）；检索结果缺省时回退
      // 到列表项上的工号。
      replierId: reply.replierId.isNotEmpty ? reply.replierId : item.replierId,
      repliedAt: reply.repliedAt,
      content: reply.content,
      // 标题行显示部门（与列表回复卡一致）。
      zoneName: item.zoneName,
    );
  }

  final Map<String, Future<List<Uint8List?>>> _imageCache = {};
  static const int _imageCacheLimit = 8;

  Future<List<Uint8List?>> _cachedImages(
    String key,
    Future<List<Uint8List?>> Function() load,
  ) {
    final cached = _imageCache[key];
    if (cached != null) return cached;
    final future = load();
    _imageCache[key] = future;
    while (_imageCache.length > _imageCacheLimit) {
      _imageCache.remove(_imageCache.keys.first);
    }
    return future;
  }

  final Map<String, Future<List<String>>> _imageUrlCache = {};

  /// Web 端只让附件列表的小型 JSON 请求经过代理，图片本体返回学校直链，
  /// 由浏览器直接加载。图片文件端点本身不要求教务会话，可避免 Base64
  /// 图片穿过代理造成额外带宽。
  Future<List<String>> directImageUrlsOf(String? token) {
    if (token == null || token.isEmpty) return Future.value(const []);
    final cached = _imageUrlCache[token];
    if (cached != null) return cached;
    final future = () async {
      final attachments = await _api.fetchConsultAttachments(token);
      final images = attachments
          .where((attachment) => attachment.isImage)
          .toList(growable: false);
      final sources = images.isNotEmpty ? images : attachments;
      return [
        for (final image in sources)
          if ((image.middleUrl.isNotEmpty ? image.middleUrl : image.fileUrl)
              case final path when path.isNotEmpty)
            Uri.parse('https://ehall.njust.edu.cn').resolve(path).toString(),
      ];
    }();
    _imageUrlCache[token] = future;
    while (_imageUrlCache.length > _imageCacheLimit) {
      _imageUrlCache.remove(_imageUrlCache.keys.first);
    }
    return future;
  }

  /// 原生端详情配图（原图，最多 3 张）；按图片令牌缓存。
  Future<List<Uint8List?>> originalImagesOf(String? token) {
    if (token == null || token.isEmpty) return Future.value(const []);
    return _cachedImages(token, () async {
      try {
        final attachments = await _api.fetchConsultAttachments(token);
        final images = <Uint8List?>[];
        for (final attachment in attachments) {
          if (!attachment.isImage) continue;
          images.add(await _api.fetchConsultImage(attachment.fileUrl));
        }
        if (images.isEmpty && attachments.isNotEmpty) {
          images.add(await _api.fetchConsultImage(attachments.first.fileUrl));
        }
        return images;
      } catch (_) {
        return const <Uint8List?>[];
      }
    });
  }

  /// 客户端自生成的附件令牌：只要在本次上传里唯一即可，服务端不签发。
  String _newFileToken() {
    final now = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = math.Random().nextInt(0x7fffffff).toRadixString(36);
    return 'pear$now$rand';
  }

  static String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');
}
