import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_typography.dart';
import '../models/jwc_notice_content.dart';

/// 通知正文中的原生表格。
///
/// 普通表格使用 Flutter `Table`；带 `colspan/rowspan` 的表格用固定列宽的
/// `Stack` 网格布局，支持合并单元格。表格优先按可用宽度自适应，只有列数
/// 多到无法在屏幕宽度内保持可读时才启用横向滚动。
class JwcNoticeTableView extends StatelessWidget {
  const JwcNoticeTableView({super.key, required this.table});

  final JwcNoticeTable table;

  @override
  Widget build(BuildContext context) {
    if (table.rows.isEmpty || table.columnCount == 0) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 600.0;
        final baseStyle = AppType.caption.copyWith(
          color: AppColors.textPrimary(context),
          height: 1.4,
          fontSize: table.columnCount > 6 ? 11 : 12,
        );
        final headerStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
        final minimumColumnWidth = table.columnCount <= 4
            ? 64.0
            : table.columnCount <= 6
            ? 48.0
            : 36.0;
        final shouldFit = table.columnCount * minimumColumnWidth <= available;

        final content = table.hasSpans
            ? _buildMergedTable(
                context,
                available,
                shouldFit,
                baseStyle,
                headerStyle,
              )
            : _buildPlainTable(
                context,
                available,
                shouldFit,
                baseStyle,
                headerStyle,
              );

        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: shouldFit
              ? content
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: content,
                ),
        );
      },
    );
  }

  Widget _buildPlainTable(
    BuildContext context,
    double available,
    bool shouldFit,
    TextStyle baseStyle,
    TextStyle headerStyle,
  ) {
    final lengths = List<int>.filled(table.columnCount, 1);
    for (final row in table.rows) {
      for (var column = 0; column < row.cells.length; column++) {
        if (column >= lengths.length) break;
        lengths[column] = math.max(
          lengths[column],
          row.cells[column].text.runes.length,
        );
      }
    }
    final weights = [for (final length in lengths) _textWeight(length)];
    final preferredWidths = [
      for (final length in lengths) _preferredWidth(length),
    ];
    final borderColor = AppColors.divider(context);
    final headerBackground = AppColors.cardSoft(context);
    final cellPadding = table.columnCount > 6
        ? 4.0
        : table.columnCount > 5
        ? 6.0
        : 8.0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.small),
      child: Table(
        border: TableBorder.all(color: borderColor, width: 0.7),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          for (var column = 0; column < table.columnCount; column++)
            column: shouldFit
                ? FlexColumnWidth(weights[column])
                : FixedColumnWidth(preferredWidths[column]),
        },
        children: [
          for (final row in table.rows)
            TableRow(
              decoration: row.cells.any((cell) => cell.header)
                  ? BoxDecoration(color: headerBackground)
                  : null,
              children: [
                for (var column = 0; column < table.columnCount; column++)
                  _buildCell(
                    column < row.cells.length ? row.cells[column] : null,
                    baseStyle,
                    headerStyle,
                    cellPadding,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildCell(
    JwcNoticeTableCell? cell,
    TextStyle baseStyle,
    TextStyle headerStyle,
    double padding,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: padding, vertical: padding),
      alignment: Alignment.centerLeft,
      child: Text(
        cell?.text ?? '',
        style: (cell?.header ?? false) ? headerStyle : baseStyle,
      ),
    );
  }

  Widget _buildMergedTable(
    BuildContext context,
    double available,
    bool shouldFit,
    TextStyle baseStyle,
    TextStyle headerStyle,
  ) {
    final lengths = List<int>.filled(table.columnCount, 1);
    for (final placement in table.placements) {
      final units = placement.cell.text.runes.length;
      if (placement.cell.colspan == 1) {
        lengths[placement.column] = math.max(lengths[placement.column], units);
      } else {
        final perColumn = math.max(3, (units / placement.cell.colspan).ceil());
        for (
          var column = placement.column;
          column < placement.column + placement.cell.colspan &&
              column < table.columnCount;
          column++
        ) {
          lengths[column] = math.max(lengths[column], perColumn);
        }
      }
    }
    final weights = [for (final length in lengths) _textWeight(length)];
    final preferredWidths = [
      for (final length in lengths) _preferredWidth(length),
    ];
    final widths = <double>[];
    if (shouldFit) {
      final totalWeight = weights.fold<double>(0, (sum, w) => sum + w);
      for (final weight in weights) {
        widths.add(available * weight / totalWeight);
      }
    } else {
      widths.addAll(preferredWidths);
    }

    final rowHeights = List<double>.filled(table.rows.length, 40);
    final textScaler = MediaQuery.textScalerOf(context);
    final cellPadding = table.columnCount > 6
        ? 4.0
        : table.columnCount > 5
        ? 6.0
        : 8.0;
    for (final placement in table.placements) {
      if (placement.cell.rowspan != 1) continue;
      final width = _span(widths, placement.column, placement.cell.colspan);
      final height =
          _measureTextHeight(
            placement.cell.text,
            math.max(16, width - cellPadding * 2),
            placement.cell.header ? headerStyle : baseStyle,
            textScaler,
          ) +
          cellPadding * 2;
      rowHeights[placement.row] = math.max(rowHeights[placement.row], height);
    }
    for (final placement in table.placements) {
      if (placement.cell.rowspan == 1) continue;
      final width = _span(widths, placement.column, placement.cell.colspan);
      final height =
          _measureTextHeight(
            placement.cell.text,
            math.max(16, width - cellPadding * 2),
            placement.cell.header ? headerStyle : baseStyle,
            textScaler,
          ) +
          cellPadding * 2;
      final current = _span(rowHeights, placement.row, placement.cell.rowspan);
      if (height > current) {
        rowHeights[placement.row + placement.cell.rowspan - 1] +=
            height - current;
      }
    }

    final totalWidth = widths.fold<double>(0, (sum, width) => sum + width);
    final totalHeight = rowHeights.fold<double>(
      0,
      (sum, height) => sum + height,
    );
    final borderColor = AppColors.divider(context);
    final headerBackground = AppColors.cardSoft(context);
    final cardBackground = AppColors.card(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.small),
      child: SizedBox(
        width: totalWidth,
        height: totalHeight,
        child: Stack(
          children: [
            for (final placement in table.placements)
              Positioned(
                left: _span(widths, 0, placement.column),
                top: _span(rowHeights, 0, placement.row),
                width: _span(widths, placement.column, placement.cell.colspan),
                height: _span(
                  rowHeights,
                  placement.row,
                  placement.cell.rowspan,
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: cellPadding,
                    vertical: cellPadding,
                  ),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: placement.cell.header
                        ? headerBackground
                        : cardBackground,
                    border: Border.all(color: borderColor, width: 0.7),
                  ),
                  child: Text(
                    placement.cell.text,
                    style: placement.cell.header ? headerStyle : baseStyle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  double _textWeight(int units) => (0.8 + units * 0.12).clamp(1.0, 3.5);

  double _preferredWidth(int units) => (72 + units * 7.5).clamp(76.0, 240.0);

  double _span(List<double> values, int start, int count) {
    var total = 0.0;
    for (var i = start; i < start + count && i < values.length; i++) {
      total += values[i];
    }
    return total;
  }

  double _measureTextHeight(
    String text,
    double maxWidth,
    TextStyle style,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: null,
    )..layout(maxWidth: maxWidth);
    return painter.height;
  }
}
