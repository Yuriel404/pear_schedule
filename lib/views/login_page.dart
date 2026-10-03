import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/ehall2_personal_data.dart';
import '../models/remote_notice.dart';
import '../services/ids_login_failure_hint.dart';
import '../viewmodels/login_view_model.dart';
import '../viewmodels/notice_view_model.dart';
import '../widgets/animated_ellipsis.dart';
import '../widgets/semester_selector.dart';
import '../widgets/semester_start_date_sync.dart';
import '../widgets/update_dialog.dart';
import 'diagnostic_page.dart';
import 'feedback_group_page.dart';
import 'network_diagnostic_page.dart';
import 'scores_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final LoginViewModel viewModel = AppScope.of(context).login;
  late final NoticeViewModel _notices = AppScope.of(context).notices;

  @override
  void initState() {
    super.initState();
    // 每次进入个人页都校验一次「发现新版本」胶囊：它只要可能被看到，
    // 这次显示就得确认它仍然成立（用户装上新版本后立刻消失）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_notices.refreshAvailableUpdate(force: true));
    });
  }

  static const _sponsorCardImageUrl = 'assets/images/sponsor_card.jpg';
  static const _sponsorCardTitle = '赞助支持';
  static const _sponsorCardDescription = '觉得好用的话，可以扫码请作者喝杯咖啡';
  // 本应用自己的官网（反馈群入口也在上面），不是学校主页。
  static const _feedbackUrl = 'https://m.njust.store';
  static const _feedbackText = '进入官网查看更多信息及加入反馈群：';

  /// 点击「发现新版本」胶囊：直接打开更新弹窗。
  ///
  /// 启动时的自动弹窗展示过后 [NoticeViewModel.pendingUpdate] 已被清空，
  /// 这里用 [NoticeViewModel.availableUpdate] 兜底，保证「立即更新」可用；
  /// 弹窗关闭后照常记下「这一版已提示过」，避免下次启动再自动弹一遍。
  Future<void> _openUpdateDialog(RemoteUpdate update) async {
    AppScope.of(context).diagnostics.addAction('打开更新弹窗', detail: '右上角胶囊');
    _notices.pendingUpdate ??= update;
    await showUpdateDialog(
      context,
      update: update,
      onInstall: _notices.canInstall ? _notices.installPendingUpdate : null,
      downloadProgress: _notices.downloadProgress,
    );
    if (!mounted) return;
    await _notices.markUpdateShown();
  }

  Future<void> _showAboutDialog(BuildContext context) async {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    final about = AppScope.of(context).about;
    final localVersion = await about.localVersion();
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return ListenableBuilder(
          listenable: about,
          builder: (dialogContext, child) {
            return AlertDialog(
              backgroundColor: AppColors.card(dialogContext),
              titlePadding: const EdgeInsets.fromLTRB(24, 22, 12, 0),
              contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      '关于',
                      style: TextStyle(
                        color: textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: Icon(Icons.close_rounded, color: textSecondary),
                  ),
                ],
              ),
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 420,
                  maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.58,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _AboutSponsorCard(
                        title: _sponsorCardTitle,
                        description: _sponsorCardDescription,
                        imageUrl: _sponsorCardImageUrl,
                      ),
                      const SizedBox(height: 12),
                      _AboutSection(title: '当前版本', items: [localVersion]),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (about.shouldShowApkUpdate)
                            FilledButton.icon(
                              onPressed:
                                  about.isCheckingUpdate ||
                                      about.isDownloadingUpdate
                                  ? null
                                  : () {
                                      AppScope.of(
                                        dialogContext,
                                      ).diagnostics.addAction(
                                        '检测版本更新',
                                        detail: localVersion,
                                      );
                                      about.checkAndInstall(localVersion);
                                    },
                              icon:
                                  about.isCheckingUpdate ||
                                      about.isDownloadingUpdate
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.system_update_alt_rounded),
                              label: Text(
                                about.isCheckingUpdate
                                    ? '检测中...'
                                    : about.isDownloadingUpdate
                                    ? '下载中...'
                                    : '检测版本更新',
                              ),
                            ),
                          // 诊断日志不常显，入口放在「关于」里，需要时再查看/导出。
                          OutlinedButton.icon(
                            onPressed: () {
                              AppScope.of(
                                dialogContext,
                              ).diagnostics.addAction('打开诊断日志');
                              Navigator.of(dialogContext).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const DiagnosticPage(),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.bug_report_outlined,
                              size: 18,
                            ),
                            label: const Text('诊断日志'),
                          ),
                          // 网络诊断也是排障工具，与「诊断日志」并列。
                          OutlinedButton.icon(
                            onPressed: () {
                              AppScope.of(
                                dialogContext,
                              ).diagnostics.addAction('打开网络诊断');
                              Navigator.of(dialogContext).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const NetworkDiagnosticPage(),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.wifi_tethering_rounded,
                              size: 18,
                            ),
                            label: const Text('网络诊断'),
                          ),
                          // 反馈群：给出群号与加群链接，遇到问题能直接找到作者。
                          OutlinedButton.icon(
                            onPressed: () {
                              AppScope.of(
                                dialogContext,
                              ).diagnostics.addAction('打开反馈交流群');
                              Navigator.of(dialogContext).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const FeedbackGroupPage(),
                                ),
                              );
                            },
                            icon: const Icon(Icons.forum_outlined, size: 18),
                            label: const Text('反馈交流群'),
                          ),
                        ],
                      ),
                      if (about.isDownloadingUpdate) ...[
                        const SizedBox(height: 10),
                        ValueListenableBuilder<double?>(
                          valueListenable: about.downloadProgress,
                          builder: (context, value, _) => value == null
                              ? const LinearProgressIndicator(minHeight: 3)
                              : LinearProgressIndicator(
                                  value: value.clamp(0.0, 1.0),
                                  minHeight: 3,
                                ),
                        ),
                      ],
                      if (about.updateMessage?.isNotEmpty ?? false) ...[
                        const SizedBox(height: 10),
                        Text(
                          about.updateMessage!,
                          style: TextStyle(color: textSecondary, height: 1.45),
                        ),
                      ],
                      const SizedBox(height: 12),
                      const _AboutFeedbackLink(
                        text: _feedbackText,
                        url: _feedbackUrl,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        '软件日志',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.7',
                        items: const [
                          '⭐设置页重构：「课表显示」的 8 个选项收敛为 4 个二级页（时间轴与网格、课程卡片、当前时刻指示、地点显示），「主题」与「存储」合并为「外观与存储」，外层一屏扫完。',
                          '⭐设置页全部条目文案精简为「功能清单」式描述，解释性长文移入对应二级页。',
                          '⭐背景图片透明度移入「课表背景」页：与选择、清除、实时预览在同一页面调整，所见即所得。',
                          '⭐主题支持三态切换：浅色 / 暗色 / 跟随系统，系统切换深浅色时全局即时跟随。',
                          '⭐底部提示条样式可切换：浮动小黑条 / 贴底条状。',
                          '⭐课表网格横线、竖线支持分别开关。',
                          '修复了 JY 开头学号的学生无法正常使用的问题。',
                          '修复了重装、换号或退出重登后开学日期同步弹窗不再出现的问题：登录完成并拿到新学期课表后会自动弹出确认。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.6',
                        items: const [
                          '⭐开学日期现在可以直接从教务处教学周历获取：新学期的第 1 周周一不用再自己数，云端校历没有收录的老学期（如 2019-2020-2）也能拿到。',
                          '⭐教务处与云端校历并列为「参考日期」：两个来源一致时一键采用；不一致时会把「教务处系统 / 云端校历 / 当前设置」并列展示差异，由你决定用哪一个。你自己的设置永远优先，不会被静默覆盖。',
                          '⭐设置页新增「查看校历」入口，可直达校历图片对照核对开学日期。',
                          '⭐课表课程支持本地编辑：教务课程也能改名称 / 时间 / 地点（保存为本地覆盖，重同步后依旧生效）；备注改为标签列表，可同时维护全学期备注与多段按周备注，新备注与已有按周备注冲突时会先把后果说明白。',
                          '⭐新增「网络诊断」（关于页）：校园网异常时可分层检查 DNS / TCP / TLS / HTTP；校园网偶发连接被提前关闭时应用会自动重试，不再因为一次网络抖动就报错。',
                          '修复了采用教务处同步回来的早期学期日期（如 2014-09-01）后，「修改开始日期」按钮点了没反应的问题。',
                          '统一了各页面确认弹窗的样式（删除课程、清空设置等）。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.5',
                        items: const [
                          '⭐课程备注升级：现在可为指定周次（支持 1,3-5,7-12 范围写法）单独设置备注；有备注的课程卡片右上角显示星标，课程详情中清晰标注「第 x 周备注」；设置备注时新增覆盖提示，避免同周次重复设置被覆盖。',
                          '⭐设置页新增「课表显示」分组：可开关小节起止时间、重叠课程错位、备注星标等。',
                          '⭐课程详情新增课程号、学分信息，弹窗改为高度自适应。',
                          '⭐空闲教室查询：校区更名为「钟山校区」，并自动记住上次选择的校区与教学楼。',
                          '⭐状态栏样式跟随主题，浅色主题使用深色状态栏图标。',
                          '⭐体育课等带分组名课程显示「课程名 - 分组名」；学号输入满 12 位或失焦时自动查询验证码，登录与冷启动体验整体优化。',
                          '关于页的版本号现在会同时显示版本名与构建号（例如 v1.1.5-10105）。',
                          '⚠️更换了应用签名：从 1.1.3 及更早版本升级，请先卸载旧版再安装本版；1.1.4 可直接更新。',
                          '⭐校园工具（校历、地图）优化：支持下拉刷新重新加载；长按图片可保存到系统相册；图片会缓存到本地，重复查看不再重复下载，并按显示尺寸解码以降低内存占用。',
                          '⭐新增诊断功能：登录或同步出错时，可在关于页一键导出包含操作记录与网络报文的诊断日志文件，通过系统分享直接发给作者排障。',
                          '修复了学期切换的问题。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.4',
                        items: const [
                          '⭐本科生与研究生统一改用统一身份认证系统登录，本科教务同步改用 HTTPS 连接。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.3',
                        items: const ['⭐添加了空闲教室查询功能 (仅限本科生)'],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.2',
                        items: const [
                          '⭐现在长按课程表空白区域可以快捷添加自定义课程了。',
                          '⭐现在考试信息会展示在课表中了。',
                          '更新登录界面，修复了 JY 开头学号不能登录的 BUG。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.1',
                        items: const [
                          '支持博士生登录。',
                          '修改本科成绩自动选择逻辑（去除了通用英语）。',
                          '修改部分文本。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.1.0',
                        items: const [
                          '⭐现在软件支持研究生账号登录了。',
                          '现在支持在课表页面隐藏自己的学号了。',
                          '添加了常用链接入口。',
                          '添加了校历和校园地图图片入口。',
                          '添加了学期课程总览的功能。',
                          '修复了重修成绩被原先成绩覆盖的 BUG。',
                          '优化显示逻辑，现在课程卡片颜色不容易重复了。',
                          '优化显示逻辑，现在每张课程卡片拥有自己的边框了。',
                          '优化显示逻辑，现在时间上重叠的课程会显示角标了。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.0.2+rc1',
                        items: const [
                          '修复 ImagePicker 权限的 BUG。',
                          '修复透明度相关逻辑的 BUG。',
                          '修复有些课程小节错位的 BUG。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.0.2',
                        items: const [
                          '⭐支持缓存，离线仍可查看课表成绩考试信息。',
                          '⭐添加校历设置，设置学期起始时间即可自动跳转周次和显示周次日历。',
                          '添加背景图片透明度调整。',
                          '现在所有课程都支持添加备注了。',
                          '修复了成绩中会有重复课程的 BUG。',
                          '修复了课表在调课后显示错误的 BUG。',
                          '优化显示逻辑，现在课程卡片在详情页之外也会显示课程地点了。',
                          '优化显示逻辑，现在课程卡片会更完整地显示课程名称。',
                          '优化显示逻辑，现在课程卡片会随着暗色模式切换颜色。',
                          '优化显示逻辑，现在当日课程会得到高亮。',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.0.1',
                        items: const [
                          '⭐添加考试时间地点查询功能。',
                          '⭐添加不同学期课程查询功能。',
                          '添加自定义背景功能。',
                          '添加自定义课程添加功能。',
                          '添加关于按钮。',
                          '优化显示逻辑，提供明暗主题切换。',
                          '优化显示逻辑，同一学期成绩现在会合并。',
                          '优化显示逻辑，现在未登录会自动跳转到个人界面',
                        ],
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: 'v1.0.0',
                        items: const ['添加课表查询功能。', '添加成绩查询功能。'],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '感谢列表 (排名不分先后)',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AboutSection(
                        title: '技术支持',
                        items: const ['404 Not Found', '时雨', 'GINKA', 'Light'],
                      ),
                      const SizedBox(height: 14),
                      _AboutSection(
                        title: '开发赞助',
                        items: const [
                          'Zealous',
                          '长河落日',
                          '秋日私语',
                          '猫猫虫喵',
                          '金枪鱼船',
                          'MoLeiii',
                          'doma',
                          'kafuyuno',
                          'Thanatos',
                          '杜言她',
                          '汤圆圆儿',
                          '仿生硝基会梦到电子苯环吗',
                          'lyee',
                          '超级喜欢玉米粥',
                          'K-Vainglory',
                          'Giraaaffe',
                          '鼎',
                          '成枝',
                          '草东街上的万能青年',
                          '垚落',
                          '叮叮当',
                          '朔',
                          '绘屿浮',
                          '나는 당신을 영원히 사랑합니다',
                        ],
                      ),
                      const SizedBox(height: 14),
                      _AboutSection(
                        title: '软件测试',
                        items: const [
                          '404 Not Found',
                          'GINKA',
                          'Light',
                          'Null',
                        ],
                      ),
                      const SizedBox(height: 14),
                      _AboutSection(
                        title: '测试数据提供',
                        items: const [
                          '404 Not Found',
                          'KAM1',
                          '11',
                          '鼎',
                          'wlt',
                          '虫讴',
                          '冉星',
                          'LaurenceLiry',
                        ],
                      ),
                      const SizedBox(height: 14),
                      _AboutSection(title: '软件图标', items: const ['吱吱']),
                      const SizedBox(height: 14),
                      _AboutSection(
                        title: '宣传推广',
                        items: const [
                          '404 Not Found',
                          '长河落日',
                          'Light',
                          'Hiryuu Concordea Tei',
                          'Giraaaffe',
                          '我是冷少你记住',
                          '简单就好',
                          '渝',
                          '微热冷水茶',
                          '安瑜瑾',
                          '皇帝',
                          'No1sette',
                          '星星说',
                          '商成钰',
                          '秋日私语',
                          '薄情',
                          'ommo',
                          '春夏秋冬',
                          '残月的余响',
                          '梦千，等一回',
                          '尼古丁·真·刘二',
                          'っ',
                          '《銀槍》～Cries, beyondTheWRECK',
                          '杜言她',
                          '梁译儒',
                          '汤圆圆儿',
                          '山野都有雾灯',
                          '秦小雨',
                          'Z',
                          '...',
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDeep,
                  ),
                  child: const Text('知道了'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        final headerColor = Theme.of(context).colorScheme.onSurface;
        // 内容高度随账号状态动态变化：已登录时除基本信息外还有一卡通/校园网/
        // 图书馆/邮箱条目（异步加载完成后才出现），未登录时还有验证码与排查
        // 提示。不可滚动的话，矮屏或小字体设置下底部按钮会被挤出可视区，
        // 表现为「按钮被遮挡、点不到」，因此这里必须用滚动容器。
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      viewModel.isLoggedIn ? '账号' : '登录',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: headerColor,
                          ),
                    ),
                  ),
                  // 有可用更新时，右上角多出一枚「发现新版本」胶囊：
                  // 点击直接打开更新弹窗；装上新版本前一直显示。
                  ListenableBuilder(
                    listenable: _notices,
                    builder: (context, _) {
                      final update = _notices.availableUpdate;
                      if (update == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: _UpdateCapsule(
                          onTap: () => _openUpdateDialog(update),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: '关于',
                    onPressed: () => _showAboutDialog(context),
                    icon: Icon(Icons.info_outline_rounded, color: headerColor),
                  ),
                  IconButton(
                    tooltip: viewModel.themeMode == 'dark'
                        ? '切换到浅色主题'
                        : '切换到暗色主题',
                    onPressed: viewModel.toggleTheme,
                    icon: Icon(
                      viewModel.themeMode == 'dark'
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      color: headerColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                viewModel.isLoggedIn
                    ? '已登录，可在这里查看成绩、重新同步或退出登录。'
                    : '登录教务系统以同步课表。',
              ),
              const SizedBox(height: 20),
              const LoginCard(),
            ],
          ),
        );
      },
    );
  }
}

/// 「发现新版本」胶囊：有可用更新时出现在个人页右上角。
///
/// 柔和的浅紫底 + 主色字，只做视觉提示不制造紧迫感；点击直接打开更新弹窗，
/// 用户装上新版本前会一直显示（下次启动检查时本机版本追上远端即消失）。
class _UpdateCapsule extends StatelessWidget {
  const _UpdateCapsule({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryDeep.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.system_update_alt_rounded,
                size: 15,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(width: 5),
              Text(
                '发现新版本',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDeep,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items) ...[
            Text(
              item,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                height: 1.45,
                fontSize: 10,
              ),
            ),
            if (item != items.last) const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

/// 「关于」里的官网 / 反馈群入口，整行可点击。
class _AboutFeedbackLink extends StatelessWidget {
  const _AboutFeedbackLink({required this.text, required this.url});

  final String text;
  final String url;

  Future<void> _open(BuildContext context) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction('打开官网/反馈群链接', detail: url);
    final ok = await dependencies.links.open(url);
    if (!context.mounted || ok) return;
    dependencies.diagnostics.addAction(
      '打开官网/反馈群链接 · 失败',
      detail: url,
      isError: true,
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('链接打开失败：$url')));
  }

  @override
  Widget build(BuildContext context) {
    final linkColor = AppColors.isDark(context)
        ? AppColors.primary
        : AppColors.primaryDeep;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.cardSoft(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: linkColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.open_in_new_rounded, size: 16, color: linkColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: AppColors.textSecondary(context),
                    ),
                    children: [
                      TextSpan(text: text),
                      TextSpan(
                        text: url,
                        style: TextStyle(
                          color: linkColor,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: linkColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutSponsorCard extends StatelessWidget {
  const _AboutSponsorCard({
    required this.title,
    required this.description,
    required this.imageUrl,
  });

  final String title;
  final String description;
  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    final normalizedImageUrl = imageUrl.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              height: 1.45,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 12),
          if (normalizedImageUrl.isEmpty)
            _AboutSponsorImageFrame(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '在代码中填写赞助图片路径后会显示在这里。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 11,
                    height: 1.45,
                  ),
                ),
              ),
            )
          else
            _AboutSponsorImageFrame(
              child: normalizedImageUrl.startsWith('http')
                  ? Image.network(
                      normalizedImageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return const _AboutSponsorImageError(
                          message: '赞助图片加载失败，请检查图片链接。',
                        );
                      },
                    )
                  : Image.asset(
                      normalizedImageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return const _AboutSponsorImageError(
                          message: '赞助图片加载失败，请检查资源路径。',
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }
}

class _AboutSponsorImageFrame extends StatelessWidget {
  const _AboutSponsorImageFrame({required this.child});

  static const _sponsorImageAspectRatio = 1.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.maxFinite,
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider(context)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: _sponsorImageAspectRatio,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _AboutSponsorImageError extends StatelessWidget {
  const _AboutSponsorImageError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: 11,
          height: 1.45,
        ),
      ),
    );
  }
}

class LoginCard extends StatefulWidget {
  const LoginCard({super.key});

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  late final LoginViewModel viewModel = AppScope.of(context).login;

  final _usernameController = TextEditingController();
  final _usernameFocusNode = FocusNode();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();
  bool _didRestoreInputs = false;
  String? _restoredIdentity;
  bool _isRestoringInputs = false;
  bool _restoreInputsScheduled = false;
  bool get _isGraduateInput =>
      viewModel.isGraduateStudent(_usernameController.text);

  /// 统一身份认证入口，说明文字里可点击直接打开。
  static const _idsPortalUrl = 'https://ids.njust.edu.cn';

  String get _usernameLabel => '学号';

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(_handleUsernameChanged);
    _usernameFocusNode.addListener(_handleUsernameFocusChanged);
  }

  @override
  void dispose() {
    viewModel.cancelInputChecks();
    _usernameController.removeListener(_handleUsernameChanged);
    _usernameFocusNode.removeListener(_handleUsernameFocusChanged);
    _usernameController.dispose();
    _usernameFocusNode.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  /// 学号框失焦时兜底查一次：有些键盘收起不触发输入事件，
  /// 这里保证“满 12 位但还没查过”的学号不会漏掉验证码判断。
  void _handleUsernameFocusChanged() {
    if (!_usernameFocusNode.hasFocus) {
      viewModel.checkLoginCaptchaIfComplete(_usernameController.text);
    }
  }

  void _handleUsernameChanged() {
    if (_isRestoringInputs) return;
    _captchaController.clear();
    viewModel.loginInputChanged(_usernameController.text);
  }

  Future<void> _openIdsPortal() => _openExternalUrl(_idsPortalUrl, '打开统一身份认证');

  /// 打开外部链接（统一身份认证主页 / 偏好设置页等），失败时给出提示。
  Future<void> _openExternalUrl(String url, String actionLabel) async {
    final dependencies = AppScope.of(context);
    dependencies.diagnostics.addAction(actionLabel, detail: url);
    final ok = await dependencies.links.open(url);
    if (!mounted || ok) return;
    dependencies.diagnostics.addAction(
      '$actionLabel · 失败',
      detail: url,
      isError: true,
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('链接打开失败，请检查是否可用浏览器')));
  }

  void _scheduleRestoreInputsFromStore() {
    final savedUsername = viewModel.savedUsername ?? '';
    final savedPassword = viewModel.savedPassword ?? '';
    final identity =
        '$savedUsername|$savedPassword|${viewModel.savedIsGraduateAccount}';
    final needsRestore = viewModel.hasSavedCredentials
        ? !_didRestoreInputs || _restoredIdentity != identity
        : _didRestoreInputs && !viewModel.isLoggedIn;
    if (_restoreInputsScheduled || !needsRestore) {
      return;
    }
    _restoreInputsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreInputsScheduled = false;
      if (!mounted) {
        return;
      }
      _restoreInputsFromStore();
    });
  }

  void _restoreInputsFromStore() {
    if (!viewModel.hasSavedCredentials) {
      if (_didRestoreInputs && !viewModel.isLoggedIn) {
        _isRestoringInputs = true;
        _usernameController.clear();
        _passwordController.clear();
        _captchaController.clear();
        _isRestoringInputs = false;
        _didRestoreInputs = false;
        _restoredIdentity = null;
        setState(() {});
      }
      return;
    }
    final savedUsername = viewModel.savedUsername ?? '';
    final savedPassword = viewModel.savedPassword ?? '';
    final identity =
        '$savedUsername|$savedPassword|${viewModel.savedIsGraduateAccount}';
    if (_didRestoreInputs && _restoredIdentity == identity) {
      return;
    }
    _isRestoringInputs = true;
    _usernameController.text = savedUsername;
    _passwordController.text = savedPassword;
    _isRestoringInputs = false;
    _didRestoreInputs = true;
    _restoredIdentity = identity;
    setState(() {});
  }

  Future<void> _submit() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final ok = await viewModel.loginAndSync(
      username: username,
      password: password,
      captcha: _captchaController.text.trim(),
    );
    if (!mounted) {
      return;
    }

    _captchaController.clear();

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? (_isGraduateInput ? '登录成功，已同步课表' : '登录成功，已同步课表与成绩')
                : (viewModel.lastError ?? '登录失败'),
          ),
        ),
      );
  }

  /// 切换学期：开学日期清零，然后以「用户主动」级别与云端对一遍。
  ///
  /// 学期开始日期是全局单值、只属于当前学期，因此切换学期即清零，
  /// 避免旧学期的日期被带进新学期算错周次。清零后的状态是确定的：
  /// 云端/教务处有该学期的日期 → 直接弹窗让学生确认采用；
  /// 都没有 → 友好提示可以稍后手动设置。
  /// 只有真正换了学期才清零：同一学期重复选择、或切换失败时不动本地。
  ///
  /// 注意：等待拉取新课表期间，登录面板可能被 RootPage 整体销毁（拿到
  /// 课表后自动跳到课表页）。因此依赖注入对象在 await 前先取好，后续
  /// 清零、同步与提示都不再依赖本页面存活；提示由全局 ScaffoldMessenger
  /// 承载（见 syncSemesterStartDate）。
  Future<void> _selectSemester(String value) async {
    final dependencies = AppScope.of(context);
    final previous = viewModel.semesterName;
    await viewModel.selectSemester(value);
    // 以教务返回的实际学期为准：切换失败时不要拿学生点的那个值去问。
    final current = dependencies.schedule.semesterName ?? value;
    if (previous != null && previous != current) {
      await dependencies.settings.clearSemesterStartDate();
      await dependencies.semesterSync.forgetDecisions(current);
    }
    // manual: true = 用户主动操作（L1）：强制重拉 + 强制重审，必有反馈。
    // 这里有意跨 async 传 context：等待期间本页面可能被 RootPage 销毁
    // （自动跳到课表页），syncSemesterStartDate 只把它当「可选的弹窗
    // 挂载点」，提示走预取的全局 ScaffoldMessenger，页面销毁不影响。
    await syncSemesterStartDate(
      // ignore: use_build_context_synchronously
      context,
      semester: current,
      manual: true,
      dependencies: dependencies,
    );
  }

  Future<void> _openScoresPage() async {
    AppScope.of(context).diagnostics.addAction('打开成绩页');
    AppScope.of(context).diagnostics.addAction('打开成绩页');
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ScoresPage()));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) {
        _scheduleRestoreInputsFromStore();

        return Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow(context),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (viewModel.isLoggedIn)
                _LoggedInPanel(
                  username: viewModel.savedUsername ?? '',
                  studentName: viewModel.studentName,
                  semesterName: viewModel.semesterName,
                  semesterNames: viewModel.semesterNames,
                  scoreCount: viewModel.scores.length,
                  isGraduateAccount: viewModel.isGraduateAccount,
                  isLoading: viewModel.isLoading,
                  errorText: viewModel.lastError,
                  onRefresh: viewModel.resync,
                  onSelectSemester: _selectSemester,
                  onOpenScores: _openScoresPage,
                  onLogout: viewModel.logout,
                )
              else ...[
                _InputField(
                  label: _usernameLabel,
                  controller: _usernameController,
                  focusNode: _usernameFocusNode,
                ),
                if (viewModel.isStudentIdIncomplete) ...[
                  const SizedBox(height: 6),
                  Text(
                    '学号可能不完整',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _InputField(
                  label: '统一身份认证密码',
                  obscure: true,
                  controller: _passwordController,
                ),
                if (viewModel.needsLoginCaptcha) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.cardSoft(context),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _InputField(
                            label: '验证码',
                            controller: _captchaController,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: viewModel.isLoading
                                ? null
                                : () {
                                    _captchaController.clear();
                                    viewModel.refreshLoginCaptcha(
                                      _usernameController.text,
                                    );
                                  },
                            child: SizedBox(
                              width: 132,
                              height: 56,
                              child: Image.memory(
                                viewModel.loginCaptchaImageBytes!,
                                fit: BoxFit.contain,
                                alignment: Alignment.centerRight,
                                filterQuality: FilterQuality.medium,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: viewModel.isLoading ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryDeep,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: viewModel.isLoading
                        ? AnimatedEllipsis(
                            text: viewModel.hasSavedCredentials ? '恢复中' : '同步中',
                          )
                        : const Text('登录'),
                  ),
                ),
                const SizedBox(height: 8),
                _IdsPortalHint(url: _idsPortalUrl, onOpen: _openIdsPortal),
              ],
              if (viewModel.lastError?.isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                SelectableText(
                  viewModel.lastError!,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Color(0xFFB42318),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                // 疑似「账号密码错误 / 账户未激活」时，引导用户检查 IDS 账户
                // 状态与「单浏览器登录」偏好；纯静态提醒，应用不代为操作。
                if (viewModel.showIdsLoginFailureHint) ...[
                  const SizedBox(height: 10),
                  _IdsFailureReminders(
                    onOpenHome: () => _openExternalUrl(
                      IdsLoginFailureHint.idsHomeUrl,
                      '打开统一身份认证（排查账户状态）',
                    ),
                    onOpenPreferences: () => _openExternalUrl(
                      IdsLoginFailureHint.preferencesUrl,
                      '打开统一身份认证偏好设置页',
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LoggedInPanel extends StatelessWidget {
  const _LoggedInPanel({
    required this.username,
    required this.studentName,
    required this.semesterName,
    required this.semesterNames,
    required this.scoreCount,
    required this.isGraduateAccount,
    required this.isLoading,
    required this.errorText,
    required this.onRefresh,
    required this.onSelectSemester,
    required this.onOpenScores,
    required this.onLogout,
  });

  final String username;
  final String? studentName;
  final String? semesterName;
  final List<String> semesterNames;
  final int scoreCount;
  final bool isGraduateAccount;
  final bool isLoading;
  final String? errorText;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String semesterName) onSelectSemester;
  final Future<void> Function() onOpenScores;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.verified_user_rounded,
                color: AppColors.primaryDeep,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '已登录',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    studentName?.isNotEmpty == true ? studentName! : username,
                    style: TextStyle(fontSize: 14, color: textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        // 不再单列「账号」：顶部已展示姓名与学号，重复一栏没有信息量。
        _InfoTile(label: '类型', value: isGraduateAccount ? '研究生' : '本科生'),
        if (!isGraduateAccount)
          _SelectInfoTile(
            label: '当前学期',
            values: semesterNames,
            selected: semesterName,
            enabled: !isLoading,
            onChanged: onSelectSemester,
          ),
        _InfoTile(label: '成绩数量', value: '$scoreCount 条'),
        if (errorText?.isNotEmpty ?? false) ...[
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SelectableText(
                  errorText!,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Color(0xFFB42318),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: errorText!));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(const SnackBar(content: Text('错误信息已复制')));
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('复制'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFB42318),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          Text(
            '日志默认关闭：在「关于 → 诊断日志」打开记录后复现问题，即可导出完整请求与响应',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
        const _PersonalDataSection(),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: isLoading ? null : onRefresh,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryDeep,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: isLoading
                ? const AnimatedEllipsis(text: '同步中')
                : Text(isGraduateAccount ? '重新同步课表' : '重新同步课表与成绩'),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onOpenScores,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('查看成绩'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: isLoading
                    ? null
                    : () {
                        AppScope.of(context).diagnostics.addAction('退出登录');
                        onLogout();
                      },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  foregroundColor: AppColors.primaryDeep,
                ),
                child: const Text('退出登录'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// ehall2「新个人数据」区块：一卡通 / 校园网 / 图书馆 / 邮箱。
///
/// 登录跳转链已持有 ehall2 会话 Cookie，这里只做两个只读查询（页面配置 +
/// 各条目明细）；任何失败都整块隐藏，不影响个人信息展示。
/// Web 端受浏览器跨域限制无法直连 ehall2，不展示。
class _PersonalDataSection extends StatefulWidget {
  const _PersonalDataSection();

  @override
  State<_PersonalDataSection> createState() => _PersonalDataSectionState();
}

class _PersonalDataSectionState extends State<_PersonalDataSection> {
  List<Ehall2PersonalDataItem>? _items;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return;
    // 首帧后加载：进个人页即静默刷新一次（页面随 tab 切换重建，天然去重）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final items = await AppScope.of(context).login.fetchEhall2PersonalData();
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {
      if (!mounted) return;
      setState(() => _items = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    // 加载中或没有可用数据（未登录/失败/被平台限制）时不占位、不报错。
    if (kIsWeb || items == null || items.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i += 2)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _PersonalDataTile(
                      item: items[i],
                      onTap: items[i].wid == '4'
                          ? () => _showEmailDialog(context, items[i])
                          : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < items.length
                        ? _PersonalDataTile(
                            item: items[i + 1],
                            onTap: items[i + 1].wid == '4'
                                ? () => _showEmailDialog(context, items[i + 1])
                                : null,
                          )
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 邮箱条目点击弹窗：引导自助开户或直接登录学校邮箱。
  ///
  /// 无论是否已绑定都可打开——未绑定时是申请/绑定指引，已绑定时也能
  /// 从这里一键跳转登录邮箱。所有跳转都是系统浏览器打开外部页面，
  /// 申请与绑定操作本身仍需用户在学校页面完成。
  Future<void> _showEmailDialog(
    BuildContext context,
    Ehall2PersonalDataItem item,
  ) async {
    final dependencies = AppScope.of(context);
    Future<void> open(String url, String action) async {
      // 在 await 之前捕获，避免跨异步间隙使用 BuildContext。
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      dependencies.diagnostics.addAction(action, detail: url);
      navigator.pop();
      final ok = await dependencies.links.open(url);
      if (ok) return;
      dependencies.diagnostics.addAction(
        '$action · 失败',
        detail: url,
        isError: true,
      );
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('链接打开失败，请检查是否可用浏览器')));
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _EmailDialog(
        item: item,
        onOpenPortal: () =>
            open(Ehall2PersonalDataItem.ehall2PortalUrl, '打开智慧理工服务门户（邮箱开户）'),
        onOpenMailbox: () =>
            open(Ehall2PersonalDataItem.schoolMailUrl, '打开学校邮箱登录页'),
        onOpenAccountSecurity: () => open(
          Ehall2PersonalDataItem.accountSecurityUrl,
          '打开统一身份认证账号安全页（绑定邮箱）',
        ),
      ),
    );
  }
}

class _PersonalDataTile extends StatelessWidget {
  const _PersonalDataTile({required this.item, this.onTap});

  final Ehall2PersonalDataItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // opaque：整个条目区域（含文字间的空白）都可点，否则只有文字本身
      // 能命中，点击体验很差。
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Ehall2PersonalDataItem.displayIcon(item.wid),
                size: 15,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  item.displayTitle,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            item.displayMainInfo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (item.displaySubInfo.isNotEmpty)
            Text(
              item.displaySubInfo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 邮箱条目点击弹窗：引导自助开户或直接登录学校邮箱。
class _EmailDialog extends StatelessWidget {
  const _EmailDialog({
    required this.item,
    this.onOpenPortal,
    this.onOpenMailbox,
    this.onOpenAccountSecurity,
  });

  final Ehall2PersonalDataItem item;
  final VoidCallback? onOpenPortal;
  final VoidCallback? onOpenMailbox;
  final VoidCallback? onOpenAccountSecurity;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return AlertDialog(
      backgroundColor: AppColors.card(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 12, 24, 16),
      title: Row(
        children: [
          Icon(
            Icons.mail_outline_rounded,
            size: 20,
            color: AppColors.primaryDeep,
          ),
          const SizedBox(width: 8),
          Text(
            '邮箱',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.isMailBound
                ? '已绑定 ${item.extraInfo}${item.mainInfo.isEmpty ? '' : '，${item.mainInfo}'}。'
                : '尚未绑定学校邮箱。绑定后，个人页这里会显示未读邮件提醒。',
            style: TextStyle(fontSize: 14, height: 1.45, color: textSecondary),
          ),
          const SizedBox(height: 12),
          // 已绑定时不再显示「去绑定」——绑定动作已无意义，只留申请与登录入口；
          // 未绑定时三个入口全列出，到底该绑定、该申请还是直接登录由用户自行判断，
          // 应用只提供直达链接。
          if (!item.isMailBound) ...[
            _EmailDialogOption(
              icon: Icons.link_rounded,
              title: '去绑定',
              description: '在统一身份认证「账号安全」中绑定邮箱。',
              onTap: onOpenAccountSecurity,
            ),
            const SizedBox(height: 10),
          ],
          _EmailDialogOption(
            icon: Icons.app_registration_rounded,
            title: '去申请 edu.cn 邮箱',
            description: '打开智慧理工服务门户，搜索「邮箱开户」自助申请。',
            onTap: onOpenPortal,
          ),
          const SizedBox(height: 10),
          _EmailDialogOption(
            icon: Icons.open_in_new_rounded,
            title: '登录学校邮箱',
            description: '已有邮箱？直接打开 mail.njust.edu.cn 登录查看。',
            onTap: onOpenMailbox,
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: textSecondary),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

/// 弹窗里的可点击选项行：图标 + 标题 + 一句说明。
class _EmailDialogOption extends StatelessWidget {
  const _EmailDialogOption({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardSoft(context),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryDeep),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.textSecondary(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectInfoTile extends StatelessWidget {
  const _SelectInfoTile({
    required this.label,
    required this.values,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final List<String> values;
  final String? selected;
  final bool enabled;
  final Future<void> Function(String value) onChanged;

  @override
  Widget build(BuildContext context) {
    // 当前生效学期可能来自缓存或服务端回退值，未必出现在列表中，
    // 补齐后才能正确回显，避免下拉框显示为空。
    final options = <String>[...values];
    final current = selected?.trim() ?? '';
    if (current.isNotEmpty && !options.contains(current)) {
      options.insert(0, current);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 22,
              child: options.isEmpty
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '暂无学期列表',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : SemesterSelector(
                      value: options,
                      selected: current.isEmpty ? null : current,
                      onChanged: enabled
                          ? (semesterName) {
                              onChanged(semesterName);
                            }
                          : null,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InputField extends StatefulWidget {
  const _InputField({
    required this.label,
    required this.controller,
    this.obscure = false,
    this.focusNode,
  });

  final String label;
  final TextEditingController controller;
  final bool obscure;
  final FocusNode? focusNode;

  @override
  State<_InputField> createState() => _InputFieldState();
}

class _InputFieldState extends State<_InputField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: widget.obscure && _obscured,
      decoration: InputDecoration(
        labelText: widget.label,
        filled: true,
        fillColor: AppColors.cardSoft(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        suffixIcon: widget.obscure
            ? IconButton(
                tooltip: _obscured ? '显示密码' : '隐藏密码',
                onPressed: () {
                  setState(() {
                    _obscured = !_obscured;
                  });
                  AppScope.of(
                    context,
                  ).diagnostics.addAction(_obscured ? '隐藏密码' : '显示密码');
                },
                color: AppColors.textSecondary(context),
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                ),
              )
            : null,
      ),
    );
  }
}

/// 登录失败（疑似「账号密码错误 / 账户未激活」）时的排查提醒。
///
/// 只做静态引导：提示用户自行前往 IDS 检查账户状态与「单浏览器登录」偏好，
/// 应用不访问偏好设置、也不代为修改任何设置（隐私边界，见
/// [IdsLoginFailureHint] 的说明）。
class _IdsFailureReminders extends StatelessWidget {
  const _IdsFailureReminders({
    required this.onOpenHome,
    required this.onOpenPreferences,
  });

  final VoidCallback onOpenHome;
  final VoidCallback onOpenPreferences;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final linkColor = isDark ? AppColors.primary : AppColors.primaryDeep;
    final accent = const Color(0xFFB45309);
    final baseStyle = TextStyle(
      fontSize: 12,
      height: 1.5,
      color: AppColors.textSecondary(context),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFFFF7E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFF0D9A6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_outlined, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                '排查建议',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(text: '1. 请在 '),
                _linkSpan('ids.njust.edu.cn', linkColor, onOpenHome),
                const TextSpan(text: ' 登录检查账户是否可用（已激活、未冻结、未锁定）。'),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(
                  text:
                      '2. 请前往统一身份认证「个人中心 → 偏好设置」，检查是否'
                      '开启了「只能在一个浏览器上登录，只保留最新登录页面，'
                      '其余将退出登录」选项；若已开启，请自行取消勾选后再试：',
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: onOpenPreferences,
            child: Text(
              IdsLoginFailureHint.preferencesUrl,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: linkColor,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static WidgetSpan _linkSpan(String text, Color color, VoidCallback onTap) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: GestureDetector(
        onTap: onTap,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: color,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }
}

/// 登录说明：统一身份认证的网址可点击直接打开。
class _IdsPortalHint extends StatelessWidget {
  const _IdsPortalHint({required this.url, required this.onOpen});

  final String url;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final linkColor = AppColors.isDark(context)
        ? AppColors.primary
        : AppColors.primaryDeep;
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: AppColors.textSecondary(context),
        ),
        children: [
          const TextSpan(text: '请使用统一身份认证（'),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: onOpen,
              child: Text(
                url,
                style: TextStyle(
                  fontSize: 12,
                  color: linkColor,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: linkColor,
                ),
              ),
            ),
          ),
          const TextSpan(text: '）的账号密码。学号以 9 开头为本科生（JY 开头的学号同样按本科生处理），其余为研究生。'),
        ],
      ),
    );
  }
}
