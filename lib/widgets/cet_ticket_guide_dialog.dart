import 'package:flutter/material.dart';

import '../app/app_colors.dart';

/// 四六级准考证打印流程导览。
///
/// CET 报名站的「快速打印准考证」入口已停用，只给一个首页链接用户会找不到
/// 打印按钮。这里用编号步骤说明从首页进报名、登录后查看报名信息再打印的完整
/// 路径，底部按钮直接打开报名站首页。
///
/// 返回 `true` 表示用户点了「打开报名网站」，由调用方执行真正的跳转（这样
/// 跳转仍走统一的 links 服务和诊断埋点）。
Future<bool> showCetTicketGuideDialog(BuildContext context) async {
  final openSite = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => const _CetTicketGuideDialog(),
  );
  return openSite ?? false;
}

class _CetTicketGuideDialog extends StatelessWidget {
  const _CetTicketGuideDialog();

  static const _steps = <String>[
    '在报名网站首页点击「进入报名」',
    '选择报考省份，输入身份证号与登录密码',
    '点击「登录」进入报名系统',
    '尚未报名：完成报名；已报名：点击「查看报名信息」',
    '在报名信息页点击「打印」按钮，下载并打印准考证',
  ];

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
            Icons.print_rounded,
            size: 22,
            color: AppColors.accentDeep(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '四六级准考证打印',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: AppColors.accentDeep(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '官方已停用「快速查询准考证」，准考证需在报名网站内从报名信息页打印。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < _steps.length; i++)
              _GuideStep(
                index: i + 1,
                text: _steps[i],
                isLast: i == _steps.length - 1,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: textSecondary),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accentButtonSurface(context),
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('打开报名网站'),
        ),
      ],
    );
  }
}

/// 单个步骤：左侧编号圆点 + 连接线，右侧说明文字。
class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.index,
    required this.text,
    required this.isLast,
  });

  final int index;
  final String text;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.accentDeep(context),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$index',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: AppColors.divider(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
