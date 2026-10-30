import 'app_text.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icons;

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../data/release_notes.dart';
import 'markdown_lite.dart';

/// 「软件日志」：默认折叠的发布说明全文。
///
/// 以前这里是把每个版本的要点硬编码成一大列，展开后会把下面的「感谢列表」挤到很
/// 下面，想看贡献者得滚很久。现在默认折叠，展开后在一个限高的可滚动区域里展示
/// RELEASE_NOTES.md 全文（构建前由 `tool/gen_release_notes.dart` 生成）。
class CollapsibleReleaseNotes extends StatefulWidget {
  const CollapsibleReleaseNotes({super.key});

  @override
  State<CollapsibleReleaseNotes> createState() =>
      _CollapsibleReleaseNotesState();
}

class _CollapsibleReleaseNotesState extends State<CollapsibleReleaseNotes> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final textSecondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MiuixPressable(
          borderRadius: BorderRadius.circular(8),
          onPressed: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: AppText(
                    '软件日志',
                    style: AppTypography.headline.copyWith(color: textPrimary),
                  ),
                ),
                AppText(
                  _expanded ? '收起' : '展开',
                  style: TextStyle(color: textSecondary, fontSize: 12),
                ),
                Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 8),
          Container(
            // 限高 + 内部滚动：展开时也不会把「感谢列表」推到看不见的地方。
            constraints: const BoxConstraints(maxHeight: 340),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: RawScrollbar(
              child: SingleChildScrollView(
                child: MarkdownLite(releaseNotesMarkdown, baseSize: 12),
              ),
              thumbColor: MiuixTheme.of(context).colors.onSurfaceVariantSummary,
              radius: const Radius.circular(3),
            ),
          ),
        ],
      ],
    );
  }
}
