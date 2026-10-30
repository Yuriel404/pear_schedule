import '../widgets/app_text.dart';
import '../widgets/app_preference.dart';
import '../widgets/app_selectable_text.dart';
import '../widgets/app_messages.dart';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons, Colors;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../app/app_colors.dart';
import '../services/device_model_service.dart';
import '../viewmodels/login_view_model.dart';

class QrLoginPanel extends StatefulWidget {
  const QrLoginPanel({
    super.key,
    required this.viewModel,
    required this.onSwitchToPassword,
  });

  final LoginViewModel viewModel;

  /// 底部「密码登录」：切回账密表单。
  final VoidCallback onSwitchToPassword;

  @override
  State<QrLoginPanel> createState() => _QrLoginPanelState();
}

class _QrLoginPanelState extends State<QrLoginPanel> {
  String? _link;

  /// 链接生成时刻：剪贴板里的「生成时间」固定用它，重复复制不会变。
  DateTime? _generatedAt;
  String _deviceModel = '这台设备';
  String _status = '';
  Timer? _timer;
  bool _busy = false;
  bool _expired = false;
  int _elapsedSeconds = 0;

  /// 当前进行到第几步（0 起步），驱动步骤清单的图标与文字状态。
  int _step = 0;

  /// 用户取消了系统分享：此时给出手动粘贴的兜底提示。
  bool _shareCancelled = false;

  /// 发起授权时的公网 IP 与归属地：写进安全提醒，便于用户判断是否本人操作。
  String? _clientIp;
  String? _ipLocation;

  /// 离屏卡片：分享时把它截图成 PNG。
  final GlobalKey _cardKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_loadDeviceModel());
  }

  Future<void> _loadDeviceModel() async {
    final model = await DeviceModelService.model();
    if (!mounted) return;
    setState(() => _deviceModel = model);
  }

  Future<void> _requestLink() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _expired = false;
      _shareCancelled = false;
      _step = 0;
      _status = '正在向教务申请授权码…';
    });
    final uuid = await widget.viewModel.startQrLogin();
    if (!mounted) return;
    if (uuid == null) {
      setState(() {
        _busy = false;
        _status = '获取失败，请稍后重试';
      });
      return;
    }
    _generatedAt = DateTime.now();
    // IP 与归属地只用于安全提醒：拿不到就不写，绝不阻塞分享。
    // 必须先取到再拼链接——确认页要把它们显示出来。
    _clientIp = await widget.viewModel.fetchClientIp();
    final ip = _clientIp;
    _ipLocation = ip == null
        ? null
        : await widget.viewModel.fetchIpLocation(ip);
    if (!mounted) return;
    final link = _shareLink(uuid);
    final text = _clipboardText(link);
    // 剪贴板作为保底：分享失败或被取消时用户仍能自己粘贴。
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _link = link;
      _step = 1;
      _status = '已复制链接';
    });
    _startPolling();
    // 直接拉起系统分享，省去用户退到微信、找传输助手、再粘贴。
    await _shareCard(text);
  }

  /// 分享登录卡片（二维码 + 全部说明）；拿不到二维码时退回纯文本。
  Future<void> _shareCard(String text) async {
    try {
      // 卡片是随 setState 才入树的：等一帧再留一点余量，确保已经画完。
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        await _shareText(text);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        await _shareText(text);
        return;
      }
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              data.buffer.asUint8List(),
              name: '梨课程免密登录.png',
              mimeType: 'image/png',
            ),
          ],
          text: text,
          subject: '梨课程免密登录',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.dismissed) {
        setState(() => _shareCancelled = true);
      }
    } catch (_) {
      if (!mounted) return;
      await _shareText(text);
    }
  }

  /// 分享出去的就是 CAS 官方的扫码确认页。
  ///
  /// 曾经在这外面套过一层自建静态页（`course.njust.store/login-auth.html`）：
  /// 用 URL 参数展示发起设备与有效期，再用前端 HMAC 签名防篡改。那层已经去掉——
  /// 密钥写死在公开页面里等于没有，还多一个「代码发了、页面没发」的部署依赖，
  /// 也让用户在非学校域名上点「确认登录」。官方链接本身就会要求已登录的统一
  /// 身份认证账号确认，多包一层只是多一个故障点。
  String _shareLink(String uuid) => widget.viewModel.qrLoginLink(uuid);

  /// 拉起系统分享面板（微信用「发送给朋友 → 文件传输助手」即可）。
  Future<void> _shareText(String text) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: '梨课程免密登录',
          // iPad 必须有锚点矩形，否则系统分享会崩。
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (!mounted) return;
      if (result.status == ShareResultStatus.dismissed) {
        setState(() => _shareCancelled = true);
      }
    } catch (_) {
      // 分享不可用（桌面 / Web / 无可用目标）：内容已经在剪贴板里，给出手动粘贴提示。
      if (!mounted) return;
      setState(() => _shareCancelled = true);
    }
  }

  /// 复制到剪贴板的完整说明：链接、生成时间、有效期与设备核对提醒。
  ///
  /// 用户多半会把链接粘到微信里再点开，所以必须写清「是谁在登录哪台设备」，
  /// 否则被转发后对方无从判断。
  String _clipboardText(String link) {
    String two(int value) => value.toString().padLeft(2, '0');
    // 固定按 UTC+8 展示：设备时区不一致时，用户对不上「什么时候生成的」。
    final utc8 = (_generatedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final stamp =
        '${utc8.year}-${two(utc8.month)}-${two(utc8.day)} '
        '${two(utc8.hour)}:${two(utc8.minute)}:${two(utc8.second)}'
        '（UTC+8）';
    return '请用微信扫一扫打开下面的链接，按提示确认登录：\n\n'
        '$link\n'
        '-------\n\n'
        '生成时间：$stamp\n\n'
        '链接约 2 分钟内有效，请尽快访问。\n\n'
        '${_clientIp == null && _ipLocation == null ? '' : '本次授权申请自：${_ipLocation ?? '未知地区'}${_clientIp == null ? '' : '（IP $_clientIp）'}\n\n'}'
        '安全提醒\n\n'
        '打开链接将授权您的 南京理工大学统一身份认证账号 登录到'
        '「$_deviceModel」设备上的梨课程 APP 中。请确认确属您本人操作。'
        '若链接由他人发送给您，或设备名称与你的实际设备不符，'
        '请勿点击，以免账号被他人盗用。';
  }

  void _startPolling() {
    _timer?.cancel();
    _elapsedSeconds = 0;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted || _expired) return;
      _elapsedSeconds += 2;
      // 教务侧的授权码约 2 分钟失效（实测 65 秒仍有效、195 秒已返回 3），
      // 本地超时对齐到 120 秒，避免用户对着一条已经作废的链接干等。
      if (_elapsedSeconds > 120) {
        _markExpired();
        return;
      }
      final status = await widget.viewModel.pollQrLoginStatus();
      if (!mounted || _expired) return;
      switch (status) {
        case 1:
          _timer?.cancel();
          setState(() {
            _step = 3;
            _status = '已确认，正在提交授权…';
          });
          final ok = await widget.viewModel.loginWithQrCode();
          if (!mounted) return;
          if (ok) {
            // 登录成功后 isLoggedIn 变真，整张卡片会切到账号面板，
            // 这里只补一句结果提示。
            AppMessages.of(context)..show('登录成功，已同步课表与成绩');
          } else {
            setState(() => _status = widget.viewModel.lastError ?? '登录失败，请重试');
          }
        case 2:
          setState(() {
            _step = 2;
            _status = '已扫描，等待你点击「确认登录」';
          });
        case 3:
          _markExpired();
      }
    });
  }

  void _markExpired() {
    _timer?.cancel();
    widget.viewModel.cancelQrLogin();
    if (!mounted) return;
    setState(() {
      _expired = true;
      _step = 0;
      _status = '授权码已失效，请重新获取';
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.viewModel.cancelQrLogin();
    super.dispose();
  }

  static const _qrSteps = [
    '点击「获取链接」并发送给「文件传输助手」',
    '在微信「文件传输助手」对话框中打开链接',
    '点击页面上的「确认登录」',
    '返回梨课程，自动完成登录',
  ];

  /// 第 [index] 步的状态：0 未开始、1 当前、2 已完成。
  ///
  /// 第 2、3 步合成一个阶段：粘贴与点击是连续动作，App 感知不到中间事件，
  /// 硬拆会让第 2 步永远不推进。
  int _stateOf(int index) {
    switch (_step) {
      case 0:
        return index == 0 ? 1 : 0;
      case 1:
        if (index == 0) return 2;
        return index <= 2 ? 1 : 0;
      case 2:
        return index <= 2 ? 2 : 1;
      default:
        return 2;
    }
  }

  Widget _buildStepRow(int index, Color textSecondary) {
    final state = _stateOf(index);
    return AppPreference(
      title: _qrSteps[index],
      insideMargin: const EdgeInsets.symmetric(vertical: 8),
      startAction: Icon(
        state == 2 ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
        color: state == 0
            ? textSecondary
            : MiuixTheme.of(context).colors.primary,
        size: 20,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textSecondary = AppColors.textSecondary(context);
    // 固定高度 + 固定底栏：按钮和「或」永远贴在卡片底部，
    // 上面的状态、链接再长也不会把按钮推得上下跳。
    return SizedBox(
      height: 360,
      child: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        '免密登录',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 6),
                      AppText(
                        '在手机上打开链接并点击确认，无需输入密码。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (var index = 0; index < _qrSteps.length; index++)
                        _buildStepRow(index, textSecondary),
                      if (_status.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        AppText(
                          _status,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_shareCancelled) ...[
                        const SizedBox(height: 4),
                        AppText(
                          '分享失败？请手动粘贴到文件传输助手并点击链接',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_link != null) ...[
                        const SizedBox(height: 8),
                        AppSelectableText(
                          _link!,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                      if (_ipLocation != null || _clientIp != null) ...[
                        const SizedBox(height: 6),
                        AppText(
                          '本次授权申请自：${_ipLocation ?? '未知地区'}'
                          '${_clientIp == null ? '' : '（IP $_clientIp）'}',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: MiuixButton(
                  onPressed: _busy ? null : () => unawaited(_requestLink()),
                  colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                  child: AppText(
                    _link == null ? '获取链接' : (_expired ? '重新获取' : '再次分享'),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 1,
                      child: Center(
                        child: MiuixHorizontalDivider(
                          thickness: 1,
                          color: AppColors.divider(context),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: AppText(
                      '或',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ),
                  Expanded(
                    child: SizedBox(
                      height: 1,
                      child: Center(
                        child: MiuixHorizontalDivider(
                          thickness: 1,
                          color: AppColors.divider(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Center(
                child: MiuixButton(
                  onPressed: widget.viewModel.isLoading
                      ? null
                      : widget.onSwitchToPassword,
                  minWidth: 0,
                  minHeight: 36,
                  insideMargin: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.password_rounded, size: 18),
                      const SizedBox(width: 6),
                      const AppText('密码登录'),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // 离屏卡片：放在屏幕外，仅用于截图成 PNG 分享，不参与可见布局。
          if (_link != null)
            Positioned(
              left: -1400,
              top: 0,
              child: RepaintBoundary(
                key: _cardKey,
                child: _QrShareCard(
                  link: _link!,
                  deviceModel: _deviceModel,
                  generatedAt: _generatedAt,
                  location: _ipLocation,
                  clientIp: _clientIp,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分享用的登录卡片：二维码 + 链接 + 时间 + 归属地 + 安全提醒。
///
/// 微信只会取图片、丢掉文本，所以卡片必须自带全部信息。
class _QrShareCard extends StatelessWidget {
  const _QrShareCard({
    required this.link,
    required this.deviceModel,
    required this.generatedAt,
    this.location,
    this.clientIp,
  });

  final String link;
  final String deviceModel;
  final DateTime? generatedAt;
  final String? location;
  final String? clientIp;

  @override
  Widget build(BuildContext context) {
    String two(int value) => value.toString().padLeft(2, '0');
    final t = (generatedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final stamp =
        '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}（UTC+8）';
    final secondary = TextStyle(
      fontSize: 10,
      height: 1.5,
      color: const Color(0xFF5A6270),
    );
    return Container(
      width: 320,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 品牌色头部：这张图会被转发到微信里，第一眼要看得出是「梨课程」的
          // 授权页，而不是一张来路不明的二维码。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF6D5BD0), Color(0xFF9184EA)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppText(
                  '梨课程 · 扫码登录',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                AppText(
                  '用微信扫一扫，在手机上确认登录',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE6E3F2)),
                    ),
                    // 本地生成二维码：不额外请求教务，也不受 Referer / Cookie 影响。
                    child: QrImageView(
                      data: link,
                      size: 176,
                      backgroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: AppText(
                    '扫不出来时，可在微信里打开下方链接',
                    textAlign: TextAlign.center,
                    style: secondary,
                  ),
                ),
                const SizedBox(height: 8),
                AppText(link, style: secondary),
                const SizedBox(height: 10),
                Container(height: 0.6, color: const Color(0xFFE6E3F2)),
                const SizedBox(height: 10),
                AppText('生成时间：$stamp', style: secondary),
                AppText('链接约 2 分钟内有效，请尽快访问。', style: secondary),
                if (location != null || clientIp != null)
                  AppText(
                    '本次授权申请自：${location ?? '未知地区'}'
                    '${clientIp == null ? '' : '（IP $clientIp）'}',
                    style: secondary,
                  ),
                const SizedBox(height: 10),
                const AppText(
                  '安全提醒',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                    color: Color(0xFF1F2430),
                  ),
                ),
                const SizedBox(height: 2),
                AppText(
                  '打开链接将授权您的 南京理工大学统一身份认证账号 登录到'
                  '「$deviceModel」设备上的梨课程 APP 中。请确认确属您本人操作。'
                  '若链接由他人发送给您，或设备名称与你的实际设备不符，'
                  '请勿点击，以免账号被他人盗用。',
                  style: secondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
