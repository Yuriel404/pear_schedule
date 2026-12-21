import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 阅读并确认长文本的返回值。
///
/// [accepted] 为 false 表示用户拒绝（或直接返回），调用方应退出功能入口。
class ConsentDocumentResult {
  const ConsentDocumentResult({
    required this.accepted,
    this.dontRemind = false,
  });

  final bool accepted;
  final bool dontRemind;
}

/// 以全屏路由页展示一份长文本并确认。
///
/// 默认要求滚动到底才能同意；传入 [acceptWait] 时改为等待该时长后解锁，
/// 等待期间正文仍可自由滚动阅读。适合免责声明、管理办法、隐私政策这类
/// 正文动辄上千字的文档。
///
/// **不要用 Dialog 承载**：全屏弹窗既拿不到标题栏与页面转场，系统返回
/// 键也容易被 `PopScope` 吞掉，用户按返回毫无反应。
///
/// 语义仍是模态的——路由用 `fullscreenDialog: true` 推入，AppBar 显示关闭按钮，
/// 返回或关闭都等价于「不同意」，返回值 `null`。
Future<ConsentDocumentResult?> showConsentDocumentPage(
  BuildContext context, {
  required String title,
  required String content,
  Duration? acceptWait,
  String? subtitle,
  String appBarTitle = '免责声明',
  String acceptLabel = '同意并继续',
  String declineLabel = '不同意并退出',
  bool allowDontRemind = false,
  String dontRemindTitle = '不再提醒',
  String? dontRemindDescription,
  String? footerLinkLabel,
  VoidCallback? onFooterLinkTap,
  bool readOnly = false,
  bool showHeader = true,
}) {
  return Navigator.of(context).push<ConsentDocumentResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ConsentDocumentPage(
        title: title,
        subtitle: subtitle,
        appBarTitle: appBarTitle,
        content: content,
        acceptWait: acceptWait,
        acceptLabel: acceptLabel,
        declineLabel: declineLabel,
        allowDontRemind: allowDontRemind,
        dontRemindTitle: dontRemindTitle,
        dontRemindDescription: dontRemindDescription,
        footerLinkLabel: footerLinkLabel,
        onFooterLinkTap: onFooterLinkTap,
        readOnly: readOnly,
        showHeader: showHeader,
      ),
    ),
  );
}

class ConsentDocumentPage extends StatefulWidget {
  const ConsentDocumentPage({
    super.key,
    required this.title,
    required this.content,
    this.acceptWait,
    this.subtitle,
    this.appBarTitle = '免责声明',
    this.acceptLabel = '同意并继续',
    this.declineLabel = '不同意并退出',
    this.allowDontRemind = false,
    this.dontRemindTitle = '不再提醒',
    this.dontRemindDescription,
    this.footerLinkLabel,
    this.onFooterLinkTap,
    this.readOnly = false,
    this.showHeader = true,
  });

  /// 正文大标题（导航栏只放短标题，避免长标题被省略号截断）。
  final String title;
  final String? subtitle;

  /// 导航栏标题。
  final String appBarTitle;
  final String content;

  /// 同意按钮解锁前的最短等待时长；为空时保持「滚动到底」的既有要求。
  final Duration? acceptWait;
  final String acceptLabel;
  final String declineLabel;
  final bool allowDontRemind;
  final String dontRemindTitle;
  final String? dontRemindDescription;

  /// 底部可选的行内入口（例如「查看《隐私政策》」）；为空时只显示同意/拒绝。
  ///
  /// 协议正文里的链接如果做成可点击的富文本，页面就必须把正文改成
  /// Widget tree；在正文末尾再放一个固定入口，既保持长文本可选中，也不会
  /// 因为链接埋在滚动区底部而找不到。
  final String? footerLinkLabel;
  final VoidCallback? onFooterLinkTap;

  /// 只读查看模式：不出现「同意/拒绝」与阅读进度，底部只有一个关闭按钮。
  /// 设置页查看已发布条款时用它，避免把「查看文档」误做成一次授权。
  final bool readOnly;

  /// 是否渲染正文上方的大标题。正文首段已经带文档标题时关掉它，
  /// 避免「导航栏标题 + 正文大标题」两层同义重复。
  final bool showHeader;

  @override
  State<ConsentDocumentPage> createState() => _ConsentDocumentPageState();
}

class _ConsentDocumentPageState extends State<ConsentDocumentPage> {
  final ScrollController _scroll = ScrollController();
  late final ValueNotifier<_AcceptGate> _acceptGate;
  Timer? _acceptTimer;
  Timer? _countdownTimer;
  bool _dontRemind = false;

  @override
  void initState() {
    super.initState();
    final acceptWait = widget.acceptWait;
    if (acceptWait == null) {
      _acceptGate = ValueNotifier(const _AcceptGate.scroll(ready: false));
      _scroll.addListener(_updateReadingProgress);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _updateReadingProgress(),
      );
      return;
    }

    final immediate = acceptWait <= Duration.zero;
    final totalSeconds = immediate ? 0 : _secondsRoundedUp(acceptWait);
    _acceptGate = ValueNotifier(
      _AcceptGate.timed(ready: immediate, remainingSeconds: totalSeconds),
    );
    if (!immediate) _startAcceptCountdown(acceptWait, totalSeconds);
  }

  static int _secondsRoundedUp(Duration duration) =>
      (duration.inMicroseconds / Duration.microsecondsPerSecond).ceil();

  void _startAcceptCountdown(Duration wait, int totalSeconds) {
    // 每秒只更新展示文案；解锁由独立的等待计时器在准确时长后完成。
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = totalSeconds - timer.tick;
      if (remaining <= 0) {
        timer.cancel();
        return;
      }
      _acceptGate.value = _AcceptGate.timed(
        ready: false,
        remainingSeconds: remaining,
      );
    });
    _acceptTimer = Timer(wait, () {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      _acceptTimer = null;
      _acceptGate.value = const _AcceptGate.timed(
        ready: true,
        remainingSeconds: 0,
      );
    });
  }

  void _updateReadingProgress() {
    if (!mounted || !_scroll.hasClients) return;
    final gate = _acceptGate.value;
    if (gate.timed || gate.ready) return;
    final position = _scroll.position;
    final maxExtent = position.maxScrollExtent;

    // 已经读到底后不再因为向上回看而重新禁用：用户完成了阅读，权限应保留。
    if (maxExtent <= 0 || position.pixels >= maxExtent - 12) {
      _acceptGate.value = const _AcceptGate.scroll(ready: true);
    }
  }

  @override
  void dispose() {
    _acceptTimer?.cancel();
    _countdownTimer?.cancel();
    _scroll.dispose();
    _acceptGate.dispose();
    super.dispose();
  }

  void _finish(bool accepted) {
    Navigator.of(context).pop(
      ConsentDocumentResult(
        accepted: accepted,
        dontRemind: accepted && _dontRemind,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _parseConsentBlocks(widget.content);
    return Scaffold(
      backgroundColor: AppColors.scheduleGridBackground(context),
      appBar: AppBar(title: Text(widget.appBarTitle)),
      body: Column(
        children: [
          // 等待时长属于整页的阅读状态，固定在页面顶部展示；
          // 按钮区只负责「能不能点」，不再混入倒计时文案。
          ValueListenableBuilder<_AcceptGate>(
            valueListenable: _acceptGate,
            builder: (context, gate, _) {
              if (!gate.timed || gate.ready) return const SizedBox.shrink();
              return _AcceptCountdownBanner(seconds: gate.remainingSeconds);
            },
          ),
          if (widget.showHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
              child: _Header(title: widget.title, subtitle: widget.subtitle),
            )
          else
            const SizedBox(height: 6),
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _updateReadingProgress(),
                );
                return false;
              },
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: SelectionArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var index = 0; index < blocks.length; index++)
                              _ConsentBlockView(
                                block: blocks[index],
                                isLast: index == blocks.length - 1,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.readOnly)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppColors.divider(context)),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _finish(true),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      child: Text(widget.acceptLabel),
                    ),
                  ),
                ),
              ),
            )
          else
            _Footer(
              acceptGate: _acceptGate,
              allowDontRemind: widget.allowDontRemind,
              dontRemind: _dontRemind,
              dontRemindTitle: widget.dontRemindTitle,
              dontRemindDescription: widget.dontRemindDescription,
              footerLinkLabel: widget.footerLinkLabel,
              onFooterLinkTap: widget.onFooterLinkTap,
              acceptLabel: widget.acceptLabel,
              declineLabel: widget.declineLabel,
              onDontRemindChanged: (value) {
                setState(() => _dontRemind = value);
              },
              onDecline: () => _finish(false),
              onAccept: () => _finish(true),
            ),
        ],
      ),
    );
  }
}

/// 同意按钮的解锁状态。
///
/// [timed] 为 true 时按钮由等待时长解锁，[remainingSeconds] 是倒计时；
/// 为 false 时沿用「滚动到底」规则。
class _AcceptGate {
  const _AcceptGate.scroll({required this.ready})
    : timed = false,
      remainingSeconds = 0;

  const _AcceptGate.timed({required this.ready, required this.remainingSeconds})
    : timed = true;

  final bool ready;
  final bool timed;
  final int remainingSeconds;
}

class _AcceptCountdownBanner extends StatelessWidget {
  const _AcceptCountdownBanner({required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Container(
      width: double.infinity,
      color: AppColors.accentTint(context).withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.timer_outlined, size: 16, color: accent),
          const SizedBox(width: 6),
          Text(
            '$seconds 秒后可继续',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 21,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary(context),
          ),
        ),
        if (subtitle?.trim().isNotEmpty ?? false) ...[
          const SizedBox(height: 5),
          Text(
            subtitle!.trim(),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.acceptGate,
    required this.allowDontRemind,
    required this.dontRemind,
    required this.dontRemindTitle,
    required this.dontRemindDescription,
    required this.footerLinkLabel,
    required this.onFooterLinkTap,
    required this.acceptLabel,
    required this.declineLabel,
    required this.onDontRemindChanged,
    required this.onDecline,
    required this.onAccept,
  });

  final ValueListenable<_AcceptGate> acceptGate;
  final bool allowDontRemind;
  final bool dontRemind;
  final String dontRemindTitle;
  final String? dontRemindDescription;
  final String? footerLinkLabel;
  final VoidCallback? onFooterLinkTap;
  final String acceptLabel;
  final String declineLabel;
  final ValueChanged<bool> onDontRemindChanged;
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider(context))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<_AcceptGate>(
                valueListenable: acceptGate,
                builder: (context, gate, _) {
                  // 计时解锁的倒计时展示在整页顶部；这里只保留需要
                  // 滚动阅读的声明的阅读进度提示。
                  if (gate.timed) return const SizedBox.shrink();
                  final label = gate.ready ? '已阅读完整内容' : '请向下滑动并阅读完整内容';
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: gate.ready
                            ? AppColors.accentDeep(context)
                            : AppColors.textSecondary(context),
                      ),
                    ),
                  );
                },
              ),
              if (footerLinkLabel?.trim().isNotEmpty ?? false)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onFooterLinkTap,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(footerLinkLabel!.trim()),
                  ),
                ),
              if (allowDontRemind) ...[
                const SizedBox(height: 6),
                Material(
                  color: Colors.transparent,
                  child: CheckboxListTile(
                    value: dontRemind,
                    onChanged: (value) => onDontRemindChanged(value ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    title: Text(
                      dontRemindTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: dontRemindDescription?.trim().isNotEmpty ?? false
                        ? Text(
                            dontRemindDescription!.trim(),
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.4,
                              color: AppColors.textSecondary(context),
                            ),
                          )
                        : null,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              ValueListenableBuilder<_AcceptGate>(
                valueListenable: acceptGate,
                builder: (context, gate, _) {
                  return Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: OutlinedButton(
                          onPressed: onDecline,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary(context),
                            side: BorderSide(color: AppColors.divider(context)),
                            minimumSize: const Size(0, 48),
                          ),
                          child: Text(
                            declineLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: FilledButton(
                          onPressed: gate.ready ? onAccept : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          child: Text(
                            acceptLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _ConsentBlockKind { meta, heading, paragraph }

class _ConsentBlock {
  const _ConsentBlock(this.kind, this.text);

  final _ConsentBlockKind kind;
  final String text;
}

/// 段落内的行内强调：`**...**` 渲染为加粗。
///
/// 免责声明里有些句子必须单独突出（例如「不作任何明示或暗示的保证」），
/// 整段加粗会丢掉前后文的语气，所以在行内做。没有 `**` 标记的文本走同一条
/// 路径只是多一个 span，渲染结果与原来的纯 [Text] 完全一致——师生服务平台
/// 那份既有声明不受影响。
List<TextSpan> _consentSpans(String text, TextStyle style) {
  final spans = <TextSpan>[];
  final pattern = RegExp(r'\*\*(.+?)\*\*', dotAll: true);
  var cursor = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, match.start), style: style),
      );
    }
    spans.add(
      TextSpan(
        text: match.group(1),
        style: style.copyWith(fontWeight: FontWeight.w700),
      ),
    );
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: style));
  }
  return spans;
}

List<_ConsentBlock> _parseConsentBlocks(String source) {
  final normalized = source.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];
  return [
    for (final block in normalized.split(RegExp(r'\n\s*\n')))
      if (block.trim().isNotEmpty)
        _ConsentBlock(
          _kindOf(block.trim()),
          block.trim().startsWith('## ')
              ? block.trim().substring(3).trim()
              : block.trim(),
        ),
  ];
}

_ConsentBlockKind _kindOf(String block) {
  if (block.startsWith('## ')) return _ConsentBlockKind.heading;
  if (block.startsWith('版本：') || block.startsWith('生效日期：')) {
    return _ConsentBlockKind.meta;
  }
  if (RegExp(r'^[一二三四五六七八九十]+、').hasMatch(block) ||
      RegExp(r'^第[一二三四五六七八九十百]+条').hasMatch(block)) {
    return _ConsentBlockKind.heading;
  }
  return _ConsentBlockKind.paragraph;
}

class _ConsentBlockView extends StatelessWidget {
  const _ConsentBlockView({required this.block, required this.isLast});

  final _ConsentBlock block;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    if (block.kind == _ConsentBlockKind.meta) {
      final style = TextStyle(
        fontSize: 11.5,
        height: 1.55,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary(context),
      );
      return Padding(
        padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
        child: Text.rich(TextSpan(children: _consentSpans(block.text, style))),
      );
    }
    if (block.kind == _ConsentBlockKind.heading) {
      final style = TextStyle(
        fontSize: 15,
        height: 1.5,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary(context),
      );
      return Padding(
        padding: EdgeInsets.only(top: isLast ? 0 : 18, bottom: 8),
        child: Text.rich(TextSpan(children: _consentSpans(block.text, style))),
      );
    }
    final style = TextStyle(
      fontSize: 13,
      height: 1.75,
      color: AppColors.textPrimary(context),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Text.rich(TextSpan(children: _consentSpans(block.text, style))),
    );
  }
}
