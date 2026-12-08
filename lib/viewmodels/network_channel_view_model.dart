import '../services/network_channel_probe.dart';
import '../services/njust_jwc_service.dart';
import 'view_model.dart';

/// 「网络连接方式」设置页里通道自检的状态。
///
/// 只负责发起自检并保存最近一次报告；结论全部由
/// [NetworkChannelProbe] 给出。同一时间只允许一轮自检在跑。
class NetworkChannelViewModel extends ViewModel {
  NetworkChannelViewModel(this._api) : super(const []);

  final NjustJwcService _api;

  ChannelProbeReport? _report;
  bool _running = false;

  /// 最近一次自检报告；没测过时为 null。
  ChannelProbeReport? get report => _report;

  bool get isRunning => _running;

  /// 发起一轮自检。已在自检中时直接返回，避免并发点击重复发请求。
  Future<void> run() async {
    if (_running) return;
    _running = true;
    updateState(() {});
    try {
      _report = await _api.probeNetworkChannel();
    } finally {
      _running = false;
      updateState(() {});
    }
  }

  /// 切换通道设置后清掉旧结论：不同设置下测出来的结果不能混着看。
  void clearReport() {
    if (_report == null) return;
    _report = null;
    updateState(() {});
  }
}
