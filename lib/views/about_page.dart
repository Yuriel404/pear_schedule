import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/deferred_navigation.dart';
import '../models/app_credits.dart';
import '../repositories/credits_repository.dart';
import '../viewmodels/about_view_model.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/cached_network_image.dart';
import '../widgets/update_prompt.dart';
// 更新日志、诊断日志、网络诊断、反馈群都只在点进去时用得到，统一延迟加载，
// 首屏不为它们付体积（Web 端会被切到独立 chunk）。
import 'changelog_page.dart' deferred as changelog_page;
import 'diagnostic_page.dart' deferred as diagnostic_page;
import 'feedback_group_page.dart' deferred as feedback_group_page;
import 'network_diagnostic_page.dart' deferred as network_diagnostic_page;

/// 「关于」：整页展示的应用信息、更新入口与致谢名单。
///
/// 此前它是个弹窗：内容塞在 420 宽、58% 屏高的框里，赞助码 + 版本 + 四个按钮 +
/// 更新日志 + 感谢名单全挤在一列滚动，更新日志还折叠着并自带第二层滚动。想看完
/// 最新一版说明，得先滚过赞助码；返回时弹窗还会连账号页一起关掉。
///
/// 现在按成熟应用的做法分成两层：
/// - 这一页只做"概要 + 入口"：应用图标、版本、检查更新、几个二级入口，致谢名单；
/// - 更新日志挪到独立一页（[changelog_page.ChangelogPage]），默认折叠，按版本展开。
///
/// 页面本身不持有业务状态：更新检查的结果都读 [AboutViewModel]，所以从这里返回
/// 再进来，结论仍然在。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final AboutViewModel _about = AppScope.of(context).about;

  /// 本机版本，形如 `v1.2.2-10126`。异步取，未取到前该行留空占位。
  String? _localVersion;
  bool _versionRequested = false;

  static const _appName = '梨课程';
  static const _tagline = '非官方 · 南理工课程表工具';
  static const _sponsorImageUrl = 'assets/images/sponsor_card.jpg';
  static const _feedbackUrl = 'https://m.njust.store';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_versionRequested) return;
    _versionRequested = true;
    unawaited(_loadLocalVersion());
  }

  Future<void> _loadLocalVersion() async {
    final version = await _about.localVersion();
    if (!mounted) return;
    setState(() => _localVersion = version);
  }

  AppDependencies get _dependencies => AppScope.of(context);

  /// 用户主动检查更新：查到有更新才拉更新弹窗，没有更新就把结论留在本页。
  Future<void> _checkForUpdate() async {
    _dependencies.diagnostics.addAction('检查更新', detail: _localVersion ?? '');
    final update = await _about.checkForUpdate();
    if (!mounted || update == null) return;
    await showAppUpdatePrompt(context, update, trigger: '关于  检查更新');
  }

  void _openChangelog() {
    _dependencies.diagnostics.addAction('打开更新日志');
    unawaited(
      pushDeferredPage(
        context,
        load: changelog_page.loadLibrary,
        path: '/about/changelog',
        builder: () =>
            changelog_page.ChangelogPage(currentVersion: _localVersion),
      ),
    );
  }

  void _openDiagnostics() {
    _dependencies.diagnostics.addAction('打开诊断日志');
    unawaited(
      pushDeferredPage(
        context,
        load: diagnostic_page.loadLibrary,
        path: '/diagnostic',
        builder: () => diagnostic_page.DiagnosticPage(),
      ),
    );
  }

  void _openNetworkDiagnostics() {
    _dependencies.diagnostics.addAction('打开网络诊断');
    unawaited(
      pushDeferredPage(
        context,
        load: network_diagnostic_page.loadLibrary,
        path: '/network-diagnostic',
        builder: () => network_diagnostic_page.NetworkDiagnosticPage(),
      ),
    );
  }

  void _openFeedbackGroup() {
    _dependencies.diagnostics.addAction('打开反馈群');
    unawaited(
      pushDeferredPage(
        context,
        load: feedback_group_page.loadLibrary,
        path: '/feedback-group',
        builder: () => feedback_group_page.FeedbackGroupPage(),
      ),
    );
  }

  void _openWebsite() {
    _dependencies.diagnostics.addAction('打开官网', detail: _feedbackUrl);
    unawaited(_dependencies.links.open(_feedbackUrl));
  }

  /// 开源许可交给 Flutter 自带的 LicensePage：构建期 `LicenseRegistry` 已经把
  /// 所有依赖的 LICENSE 汇总进 NOTICES，自己再维护一份列表只会与它漂移。
  void _openLicenses() {
    _dependencies.diagnostics.addAction('打开开源许可');
    showLicensePage(
      context: context,
      applicationName: _appName,
      applicationVersion: _localVersion,
      applicationLegalese: '本应用代码版权归作者所有；'
          '此处列出的是随包分发的第三方组件许可证。',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('关于'),
        backgroundColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: _about,
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xxl + bottomSafePadding(context),
            ),
            children: [
              _AboutHero(version: _localVersion, tagline: _tagline),
              const SizedBox(height: AppSpacing.xxl),
              _buildApplicationGroup(context),
              const SizedBox(height: AppSpacing.md),
              _buildSupportGroup(context),
              if (_about.updateMessage?.isNotEmpty ?? false)
                _UpdateMessage(message: _about.updateMessage!),
              const SizedBox(height: AppSpacing.xxxl),
              _SponsorSection(imageUrl: _sponsorImageUrl),
              const SizedBox(height: AppSpacing.xxxl),
              const _CreditsSection(),
              const SizedBox(height: AppSpacing.xxxl),
              const _AboutFooter(),
            ],
          );
        },
      ),
    );
  }

  /// 「应用」组：更新相关与许可。
  Widget _buildApplicationGroup(BuildContext context) {
    final about = _about;
    return _ActionGroup(
      rows: [
        // Web 端没有可安装的包（更新靠刷新页面），这一行只会给出"无法安装"的
        // 死路，按原有约定隐藏。
        if (about.shouldShowApkUpdate)
          _ActionRow(
            icon: Icons.system_update_alt_rounded,
            title: '检查更新',
            subtitle: about.isCheckingUpdate ? '正在获取远端版本…' : null,
            trailing: _buildUpdateTrailing(context),
            trailingIcon: null,
            onTap: about.isCheckingUpdate ? null : _checkForUpdate,
          ),
        _ActionRow(
          icon: Icons.history_rounded,
          title: '更新日志',
          trailing: _LocalVersionText(version: _localVersion),
          onTap: _openChangelog,
        ),
        _ActionRow(
          icon: Icons.workspaces_outline,
          title: '开源许可',
          onTap: _openLicenses,
        ),
      ],
    );
  }

  /// 检查更新行的右侧：检测中转圈，检测过显示远端指针，其余情况留空。
  Widget? _buildUpdateTrailing(BuildContext context) {
    if (_about.isCheckingUpdate) {
      return SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: AppColors.accentDeep(context),
        ),
      );
    }
    final remote = _about.remoteVersionLabel;
    if (remote == null) return null;
    return Text(
      '远端 $remote',
      style: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 12,
      ),
    );
  }

  /// 「帮助与反馈」组：反馈入口在前，排障工具在后。
  Widget _buildSupportGroup(BuildContext context) {
    return _ActionGroup(
      rows: [
        _ActionRow(
          icon: Icons.forum_outlined,
          title: '反馈群',
          onTap: _openFeedbackGroup,
        ),
        _ActionRow(
          icon: Icons.language_rounded,
          title: '官方网站',
          trailing: Text(
            Uri.parse(_feedbackUrl).host,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          trailingIcon: Icons.open_in_new_rounded,
          onTap: _openWebsite,
        ),
        _ActionRow(
          icon: Icons.bug_report_outlined,
          title: '诊断日志',
          onTap: _openDiagnostics,
        ),
        _ActionRow(
          icon: Icons.wifi_tethering_rounded,
          title: '网络诊断',
          onTap: _openNetworkDiagnostics,
        ),
      ],
    );
  }
}

/// 顶部信息区：应用图标 + 名称 + 版本 + 一句定位。
///
/// 居中排版是「关于」页的通行做法（系统设置、微信、各家工具的关于页都这样），
/// 一眼就能确认"我装的是哪个应用、哪一版"。
class _AboutHero extends StatelessWidget {
  const _AboutHero({required this.version, required this.tagline});

  final String? version;
  final String tagline;

  static const double _iconSize = 76;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _AppIcon(size: _iconSize),
        const SizedBox(height: AppSpacing.lg),
        Text(
          '梨课程',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 22,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        // 版本号要等异步取包信息：先占住一行高度，取到后原地替换，避免整块跳动。
        Text(
          version ?? '',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
            height: 1.4,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: AppColors.accentTint(context),
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(
            tagline,
            style: TextStyle(
              color: AppColors.accentDeep(context),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

/// 应用图标：圆角方形 + 一圈发丝描边，不投影。
class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.size});

  final double size;

  static const _assetPath = 'assets/images/app_icon_about.png';
  static const double _radius = 20;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
      ),
      // 描边画在前景：默认背景盖在 decoration 之上会吃掉普通边框。
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_radius),
        child: Image.asset(
          _assetPath,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          // 图标是装饰，读屏软件念"梨课程"就够了，不必再报一遍图片。
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// 一组设置行：同一张卡片里的行用发丝线隔开，行首图标统一对齐。
///
/// 卡片只用底色与圆角和页面区分，不加投影——这一页整体是平面风格。
class _ActionGroup extends StatelessWidget {
  const _ActionGroup({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.card);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          children: [
            for (var index = 0; index < rows.length; index++) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  // 从标题文字的左边缘开始，图标那一列保持连通。
                  indent: AppSpacing.lg + _ActionRow.iconSize + AppSpacing.md,
                  color: AppColors.divider(context),
                ),
              rows[index],
            ],
          ],
        ),
      ),
    );
  }
}

/// 单行入口：图标 + 标题（可带副标题）+ 右侧状态 + 箭头。
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.trailingIcon = Icons.chevron_right_rounded,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// 右侧状态文字或转圈（版本号、远端版本等）。
  final Widget? trailing;

  /// 右侧箭头；传 null 表示这一行不是"抵达另一页"，不画箭头。
  final IconData? trailingIcon;

  final VoidCallback? onTap;

  static const double iconSize = 32;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          // 上下 12 + 内容 32 = 56 高，超过 48 的最小点按高度。
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          child: Row(
            children: [
              Container(
                width: iconSize,
                height: iconSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // 与「应用中心」的入口图标同一套底板取色：浅色是品牌淡紫，
                  // 深色会自动压暗，不会在深色卡片上变成一块刺眼的白。
                  color: AppColors.appIconBackground(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: AppColors.appIconForeground(context),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                trailing!,
              ],
              if (trailingIcon != null) ...[
                const SizedBox(width: AppSpacing.xxs),
                Icon(
                  trailingIcon,
                  size: 20,
                  color: AppColors.textSecondary(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 入口行右侧的版本号。版本还没取到时留空，不显示占位符。
class _LocalVersionText extends StatelessWidget {
  const _LocalVersionText({required this.version});

  final String? version;

  @override
  Widget build(BuildContext context) {
    final version = this.version;
    if (version == null) return const SizedBox.shrink();
    return Text(
      version,
      style: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 12,
      ),
    );
  }
}

/// 检查更新的结论（已是最新 / 获取失败 / 检测到新版本）。
class _UpdateMessage extends StatelessWidget {
  const _UpdateMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: AppSpacing.sm,
        left: AppSpacing.xs,
        right: AppSpacing.xs,
      ),
      child: Text(
        message,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12.5,
          height: 1.5,
        ),
      ),
    );
  }
}

/// 小节标题：标题 + 一行说明，页面里有两处以上"标题 + 内容"时用它统一间距。
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.description});

  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final description = this.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 16,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }
}

/// 「支持开发」：赞助码。
///
/// 原来它排在弹窗最上面，第一眼看到的是收款码而不是应用信息；放在整页底部，
/// 想看的人自然会看到，不想看的人也不必先滚过它。
class _SponsorSection extends StatelessWidget {
  const _SponsorSection({required this.imageUrl});

  final String imageUrl;

  static const double _imageSize = 200;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: '支持开发',
          description: '觉得好用的话，可以扫码请作者喝杯咖啡。',
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.medium),
              child: _buildImage(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildImage(BuildContext context) {
    return Image.asset(
      imageUrl,
      width: _imageSize,
      height: _imageSize,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) =>
          _SponsorPlaceholder(size: _imageSize),
    );
  }
}

/// 赞助图缺失时的占位：与图片同尺寸，避免卡片高度跳变。
class _SponsorPlaceholder extends StatelessWidget {
  const _SponsorPlaceholder({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      color: AppColors.cardSoft(context),
      child: Text(
        '赞助图片暂未配置。',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 12,
          height: 1.45,
        ),
      ),
    );
  }
}

/// 「感谢名单」：云端名单优先，拉不到用内置名单兜底。
///
/// 不等网络：先用内置（或上一次拿到的云端）名单渲染，远端回来后再刷一次，
/// 所以 CDN 挂掉或断网时这一块照常完整。
class _CreditsSection extends StatefulWidget {
  const _CreditsSection();

  @override
  State<_CreditsSection> createState() => _CreditsSectionState();
}

class _CreditsSectionState extends State<_CreditsSection> {
  AppCreditsCatalog _catalog = AppCreditsCatalog.builtIn;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final repository = AppScope.maybeOf(context)?.credits;
    if (repository == null) return;
    // 上次拉到的名单先顶上，避免「内置名单 → 云端名单」的跳变。
    _catalog = repository.cached ?? _catalog;
    unawaited(_load(repository));
  }

  Future<void> _load(CreditsRepository repository) async {
    final catalog = await repository.load();
    if (!mounted || identical(catalog, _catalog)) return;
    setState(() => _catalog = catalog);
  }

  @override
  Widget build(BuildContext context) {
    final sections = _catalog.sections;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '感谢名单', description: '排名不分先后'),
        const SizedBox(height: AppSpacing.md),
        for (var index = 0; index < sections.length; index++) ...[
          if (index > 0) const SizedBox(height: AppSpacing.md),
          _CreditSectionCard(section: sections[index]),
        ],
      ],
    );
  }
}

/// 一组人：标题 + 头像墙。头像可缺省，名字最多两行。
class _CreditSectionCard extends StatelessWidget {
  const _CreditSectionCard({required this.section});

  final CreditSection section;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.md,
            children: [
              for (final member in section.members)
                _CreditMemberTile(member: member),
            ],
          ),
        ],
      ),
    );
  }
}

/// 单个成员：圆形头像 + 名字。没给头像时用名字首字占位。
class _CreditMemberTile extends StatelessWidget {
  const _CreditMemberTile({required this.member});

  static const double _avatarSize = 44;
  static const double _width = 68;

  final CreditMember member;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(
            child: SizedBox(
              width: _avatarSize,
              height: _avatarSize,
              child: _buildAvatar(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            member.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 11,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar(BuildContext context) {
    final url = member.avatarUrl;
    if (url == null) return _buildPlaceholderAvatar(context);
    return CachedNetworkImage(
      url: url,
      fit: BoxFit.cover,
      // 加载中与失败都退回占位圈：头像是装饰，破图比没有更难看。
      placeholder: _buildPlaceholderAvatar(context),
      errorBuilder: (context, error) => _buildPlaceholderAvatar(context),
    );
  }

  Widget _buildPlaceholderAvatar(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      color: AppColors.accentTint(context),
      child: Text(
        _initialOf(member.name),
        style: TextStyle(
          color: AppColors.accentDeep(context),
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// 名字首字；走 runes 取，避免把 emoji / 代理对切成半个字符。
  static String _initialOf(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first);
  }
}

/// 页脚：两句声明。非官方声明与隐私政策里的措辞保持一致。
class _AboutFooter extends StatelessWidget {
  const _AboutFooter();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: 11.5,
      height: 1.6,
    );
    return Column(
      children: [
        Text(
          '本应用为非官方课程表工具，与南京理工大学及其院系不存在隶属或合作关系。',
          textAlign: TextAlign.center,
          style: style,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '代码版权归作者所有，随包分发的第三方组件许可见「开源许可」。',
          textAlign: TextAlign.center,
          style: style,
        ),
      ],
    );
  }
}
