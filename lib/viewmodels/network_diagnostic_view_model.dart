import '../models/credential_models.dart';
import '../services/network_diagnostic.dart';
import 'view_model.dart';

/// 凭据链路测试的函数签名，由凭据管理器注入。
typedef NetworkCredentialProbe =
    Future<List<CredentialDiagnosticCheck>> Function();

/// 「网络诊断」页面的状态：检测目标、端口矩阵、凭据链路与最近一次结果。
///
/// 服务可达性、端口开放情况和登录凭据状态分别保存，互不替代结论。
/// 同一时间只允许一轮检测在跑。
class NetworkDiagnosticViewModel extends ViewModel {
  NetworkDiagnosticViewModel({
    NetworkDiagnosticService? service,
    List<NetworkDiagnosticTarget>? targets,
    List<NetworkPortTarget>? portTargets,
    NetworkCredentialProbe? credentialProbe,
  }) : _service = service ?? NetworkDiagnosticService(),
       targets = targets ?? kNetworkDiagnosticTargets,
       portTargets = portTargets ?? kNetworkDiagnosticPortTargets,
       _credentialProbe = credentialProbe,
       super(const []);

  final NetworkDiagnosticService _service;
  final NetworkCredentialProbe? _credentialProbe;

  /// 参与服务可达性检测的目标（默认是梨课程依赖的四个服务）。
  final List<NetworkDiagnosticTarget> targets;

  /// 参与 TCP 端口检测的目标与端口。
  final List<NetworkPortTarget> portTargets;

  List<NetworkDiagnosticResult> _results = const [];
  List<NetworkPortResult> _portResults = const [];
  List<CredentialDiagnosticCheck> _credentialChecks = const [];
  bool _running = false;
  bool _credentialRunning = false;
  DateTime? _finishedAt;
  String _activeHost = '';

  bool get isRunning => _running;
  bool get isCredentialRunning => _credentialRunning;
  bool get hasCredentialTests => _credentialProbe != null;

  /// 服务可达性或凭据测试正在执行时，统一禁用会重复发请求的按钮。
  bool get isBusy => _running || _credentialRunning;
  bool get hasResults => _results.isNotEmpty;
  List<NetworkDiagnosticResult> get results => List.unmodifiable(_results);
  List<NetworkPortResult> get portResults => List.unmodifiable(_portResults);
  List<CredentialDiagnosticCheck> get credentialChecks =>
      List.unmodifiable(_credentialChecks);

  /// 最近一次完整检测完成的时间。
  DateTime? get finishedAt => _finishedAt;

  /// 正在检测的目标；为空表示当前没有检测在跑。
  String get activeHost => _activeHost;

  NetworkDiagnosticOverall get overall => _running
      ? NetworkDiagnosticOverall.running
      : summarizeNetworkDiagnostic(_results);

  /// 执行一轮完整检测：服务可达性 → TCP 端口矩阵 → 凭据链路。
  Future<void> run() async {
    if (isBusy) return;
    _running = true;
    _credentialRunning = _credentialProbe != null;
    _results = const [];
    _portResults = const [];
    _credentialChecks = const [];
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
      updateState(() {});

      final portResults = await _service.diagnosePorts(
        portTargets,
        onStart: (target, port) {
          _activeHost = '${target.host}:$port';
          updateState(() {});
        },
      );
      _portResults = portResults;
      updateState(() {});

      if (_credentialProbe != null) {
        _credentialChecks = await _runCredentialChecks();
      }
      _finishedAt = DateTime.now();
    } finally {
      _running = false;
      _credentialRunning = false;
      _activeHost = '';
      updateState(() {});
    }
  }

  /// 只重新运行 CASTGC / Cookie / ST 测试，不重复探测服务与端口。
  Future<void> runCredentialTests() async {
    if (isBusy || _credentialProbe == null) return;
    _credentialRunning = true;
    _credentialChecks = const [];
    updateState(() {});
    try {
      _credentialChecks = await _runCredentialChecks();
    } finally {
      _credentialRunning = false;
      updateState(() {});
    }
  }

  Future<List<CredentialDiagnosticCheck>> _runCredentialChecks() async {
    try {
      return await _credentialProbe!();
    } catch (error) {
      return [
        CredentialDiagnosticCheck(
          id: 'credential',
          title: '登录凭据',
          status: CredentialDiagnosticStatus.failed,
          summary: '凭据测试执行异常（${error.runtimeType}）',
        ),
      ];
    }
  }
}
