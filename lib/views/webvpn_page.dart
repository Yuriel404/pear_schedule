import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_colors.dart';
import '../services/webvpn_service.dart';

/// 用户自定义的常用服务。
class _CustomEntry {
  const _CustomEntry({required this.title, required this.target});

  final String title;
  final String target;
}

/// WebVPN（资源访问控制系统）：把校内地址转成可在校外打开的代理链接。
///
/// 顶部是使用说明，其次是任意链接的转换入口，再往下是「我的服务」与官方
/// 分组的资源清单；所有入口最终都落到 [WebVpnService.convert] 生成的地址上，
/// 交由系统浏览器打开。
class WebVpnPage extends StatefulWidget {
  const WebVpnPage({super.key});

  @override
  State<WebVpnPage> createState() => _WebVpnPageState();
}

class _WebVpnPageState extends State<WebVpnPage> {
  static const _customKey = 'webvpn_custom_entries';

  final TextEditingController _controller = TextEditingController();
  String? _resultUrl;
  String? _error;
  List<_CustomEntry> _custom = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadCustom());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadCustom() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_customKey) ?? const <String>[];
    final items = <_CustomEntry>[];
    for (final line in raw) {
      final index = line.indexOf('|');
      if (index <= 0 || index == line.length - 1) continue;
      items.add(
        _CustomEntry(
          title: line.substring(0, index),
          target: line.substring(index + 1),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _custom = items);
  }

  Future<void> _persistCustom() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _customKey,
      [for (final entry in _custom) '${entry.title}|${entry.target}'],
    );
  }

  void _convert() {
    final result = WebVpnService.convert(_controller.text);
    setState(() {
      _resultUrl = result;
      _error = result == null ? '请输入有效的网址，例如 jw.njust.edu.cn' : null;
    });
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      _toast('无法打开链接，请确认已安装浏览器');
    }
  }

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    _toast('已复制 WebVPN 链接');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openTarget(String target) async {
    final url = WebVpnService.convert(target);
    if (url == null) {
      _toast('该地址无法转换');
      return;
    }
    await _openUrl(url);
  }

  /// 添加自定义服务：名称必填，网址必须能解析出主机名。
  Future<void> _addCustom() async {
    final titleController = TextEditingController();
    final targetController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('添加常用服务'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: '名称',
                hintText: '例如 学院教务系统',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: targetController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '网址',
                hintText: '例如 jw.njust.edu.cn',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    final title = titleController.text.trim();
    final target = targetController.text.trim();
    titleController.dispose();
    targetController.dispose();
    if (confirmed != true) return;
    if (title.isEmpty || target.isEmpty) {
      _toast('名称和网址都需要填写');
      return;
    }
    if (WebVpnService.normalize(target) == null) {
      _toast('网址格式不正确，请检查后重试');
      return;
    }
    setState(() => _custom = [..._custom, _CustomEntry(title: title, target: target)]);
    await _persistCustom();
  }

  Future<void> _removeCustom(_CustomEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('移除常用服务'),
        content: Text('确定要移除「${entry.title}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(
      () => _custom = [
        for (final item in _custom)
          if (!(item.title == entry.title && item.target == entry.target)) item,
      ],
    );
    await _persistCustom();
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Scaffold(
      appBar: AppBar(title: const Text('WebVPN')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _buildIntro(context, textPrimary, textSecondary),
          const SizedBox(height: 12),
          _buildInputCard(context, textPrimary, textSecondary),
          const SizedBox(height: 12),
          if (_custom.isNotEmpty) ...[
            _groupTitle('我的服务', textPrimary, top: 0),
            for (final entry in _custom)
              _ServiceTile(
                title: entry.title,
                subtitle: entry.target,
                onTap: () => unawaited(_openTarget(entry.target)),
                onLongPress: () => unawaited(_removeCustom(entry)),
              ),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: OutlinedButton.icon(
              onPressed: () => unawaited(_addCustom()),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('添加常用服务'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentDeep(context),
                minimumSize: const Size.fromHeight(40),
              ),
            ),
          ),
          ..._buildServiceGroups(context, textPrimary),
          const SizedBox(height: 12),
          Text(
            '链接由本机按 AES-128-CFB 生成，与 webvpn.njust.edu.cn 的规则一致；'
            '打开后若提示登录，请用统一身份认证账号登录。长按「我的服务」中的条目可移除。',
            style: TextStyle(fontSize: 11, height: 1.5, color: textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildIntro(BuildContext context, Color textPrimary, Color textSecondary) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '关于 WebVPN',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'WebVPN 可以将您的流量转发到南京理工大学校内，帮助您访问校园内网的'
            '服务，如教务处、图书馆、体育部等，也可以帮您访问使用 IP 验证访问权限'
            '的网站（IP 登录），如各类期刊或学术机构等。',
            style: TextStyle(fontSize: 12, height: 1.6, color: textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            '由于系统问题，您点击链接后会跳转到浏览器，WebVPN 可能会要求您完成'
            '初次登录。请在完成登录后，再次点击访问。',
            style: TextStyle(fontSize: 12, height: 1.6, color: textSecondary),
          ),
        ],
      ),
    );
  }

  /// 按 WebVPN 首页的分组顺序渲染；组名只在与上一项不同时出现。
  List<Widget> _buildServiceGroups(BuildContext context, Color textPrimary) {
    final widgets = <Widget>[];
    String? currentGroup;
    for (final entry in webVpnEntries) {
      if (entry.group != currentGroup) {
        currentGroup = entry.group;
        widgets.add(_groupTitle(currentGroup, textPrimary, top: 12));
      }
      widgets.add(
        _ServiceTile(
          title: entry.title,
          subtitle: entry.target,
          onTap: () => unawaited(_openTarget(entry.target)),
        ),
      );
    }
    return widgets;
  }

  Widget _groupTitle(String title, Color color, {required double top}) {
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildInputCard(
    BuildContext context,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '输入你想访问的链接',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            onSubmitted: (_) => _convert(),
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            style: TextStyle(fontSize: 14, color: textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: '例如 jw.njust.edu.cn 或 https://www.cnki.net',
              hintStyle: TextStyle(fontSize: 12.5, color: textSecondary),
              filled: true,
              fillColor: AppColors.cardSoft(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _convert,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentDeep(context),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: const Text('生成 WebVPN 链接'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFB42318)),
            ),
          ],
          if (_resultUrl != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    _resultUrl!,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => unawaited(_copy(_resultUrl!)),
                          child: const Text('复制'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => unawaited(_openUrl(_resultUrl!)),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accentDeep(context),
                          ),
                          child: const Text('打开'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.open_in_new_rounded,
                  size: 16,
                  color: AppColors.textSecondary(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
