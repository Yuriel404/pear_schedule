import '../services/network_diagnostic.dart';
import 'view_model.dart';

/// 「网络诊断」页面的状态：检测目标、进行中的轮次与最近一次结果。
///
/// 只负责编排探测并暴露状态，不做任何业务判断；结论完全来自
/// [NetworkDiagnosticService]。同一时间只允许一轮检测在跑。
class NetworkDiagnosticViewModel extends ViewModel {
  NetworkDiagnosticViewModel({
    NetworkDiagnosticService? service,
    List<NetworkDiagnosticTarget>? targets,
  }) : _service = service ?? NetworkDiagnosticService(),
       targets = targets ?? kNetworkDiagnosticTargets,
       super(const []);

  final NetworkDiagnosticService _service;

  /// 参与检测的目标（默认是梨课程依赖的四个服务）。
  final List<NetworkDiagnosticTarget> targets;

  List<NetworkDiagnosticResult> _results = const [];
  bool _running = false;
  DateTime? _finishedAt;
  String _activeHost = '';

  bool get isRunning => _running;
  bool get hasResults => _results.isNotEmpty;
  List<NetworkDiagnosticResult> get results => List.unmodifiable(_results);

  /// 最近一次检测完成的时间。
  DateTime? get finishedAt => _finishedAt;

  /// 正在检测的目标域名；为空表示当前没有检测在跑。
  String get activeHost => _activeHost;

  NetworkDiagnosticOverall get overall => _running
      ? NetworkDiagnosticOverall.running
      : summarizeNetworkDiagnostic(_results);

  /// 执行一轮检测。已在检测中时直接返回，避免重复发起。
  Future<void> run() async {
    if (_running) return;
    _running = true;
    _results = const [];
    _finishedAt = null;
    _activeHost = '';
    updateState(() {});

    try {
      final results = await _service.diagnoseAll(
        targets,
        onStart: (target) {
          _activeHost = target.host;
          updateState(() {});
        },
      );
      _results = results;
      _finishedAt = DateTime.now();
    } finally {
      _running = false;
      _activeHost = '';
      updateState(() {});
    }
  }
}
