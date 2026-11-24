import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../widgets/bottom_safe_area.dart';
import 'library_page.dart';
import 'study_room_page.dart';

/// i图书馆：把图书馆相关的工具收在一个入口下。
///
/// 原来应用中心只有「馆藏检索」一个卡片，研讨室预约接入后两者都属于图书馆，
/// 合并成一个入口，避免应用中心继续变长。
class ILibraryPage extends StatelessWidget {
  const ILibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final tools = <_LibraryTool>[
      _LibraryTool(
        icon: Icons.local_library_outlined,
        title: '馆藏查询',
        subtitle: '查图书馆有什么书、在哪一层、能不能借',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const LibraryPage())),
      ),
      _LibraryTool(
        icon: Icons.meeting_room_outlined,
        title: '南京研讨室预约',
        subtitle: '预约图书馆研修小间，6 天内可约、单次最长 3 小时',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const StudyRoomPage())),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('i图书馆'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + bottomSafePadding(context),
        ),
        children: [
          // 服务状态提示放在最上面：用户进来第一眼要知道「用不了不一定是
          // 你的问题」，再往下看工具入口。
          const _LibraryServiceNotice(),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
            child: Text(
              '图书馆的常用工具都在这里：查书、订研讨室。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          for (final tool in tools) ...[
            _LibraryToolCard(tool: tool),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// 图书馆后端服务的状态提示。
///
/// 馆藏检索与研讨室预约都直连图书馆自己的系统；那套系统由图书馆维护，
/// 年久失修时会整段不可用。应用这边修不了，只能把「该找谁」提前说清楚，
/// 免得用户以为是自己网络或账号的问题，反复重试。
class _LibraryServiceNotice extends StatelessWidget {
  const _LibraryServiceNotice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 20,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '图书馆系统可能不可用',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: colors.onErrorContainer,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '图书馆系统年久失修，馆藏查询与研讨室预约可能随时失效。'
                  '如遇无法使用的问题，请联系南京理工大学图书馆。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: colors.onErrorContainer,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryTool {
  const _LibraryTool({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _LibraryToolCard extends StatelessWidget {
  const _LibraryToolCard({required this.tool});

  final _LibraryTool tool;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tool.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(tool.icon, color: accent, size: 23),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tool.title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tool.subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
