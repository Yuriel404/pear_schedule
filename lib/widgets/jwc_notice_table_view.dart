import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import '../models/jwc_notice_content.dart';

/// 通知正文中的原生表格。
///
/// 普通表格使用 Flutter `Table`；带 `colspan/rowspan` 的表格用固定列宽的
/// `Stack` 网格布局，支持横向滚动和合并单元格。单元格文字按实际可用宽度
/// 自动换行，长表格不会挤在屏幕宽度内。
class JwcNoticeTableView extends StatelessWidget {
  const JwcNoticeTableView({super.key, required this.table});

  final JwcNoticeTable table;

  @override
  Widget build(BuildContext context) {
    if (table.rows.isEmpty || table.columnCount == 0) {
      return const SizedBox.shrink();
    }
    final baseStyle = AppType.caption.copyWith(
      color: AppColors.textPrimary(context),
      height: 1.45,
    );
    final headerStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);

    final tableWidget = table.hasSpans
        ? _buildMergedTable(context, baseStyle, headerStyle)
        : _buildPlainTable(context, baseStyle, headerStyle);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: tableWidget,
      ),
    );
  }

  Widget _buildPlainTable(
    BuildContext context,
    TextStyle baseStyle,
    TextStyle headerStyle,
  ) {
    final widths = List<double>.filled(table.columnCount, 76);
    for (final row in table.rows) {
      for (var column = 0; column < row.cells.length; column++) {
        if (column >= widths.length) break;
        widths[column] = math.max(
          widths[column],
          _estimatedColumnWidth(row.cells[column].text),
        );
      }
    }

    final borderColor = AppColors.divider(context);
    final headerBackground = AppColors.cardSoft(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Table(
        border: TableBorder.all(color: borderColor, width: 0.7),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          for (var column = 0; column < widths.length; column++)
            column: FixedColumnWidth(widths[column]),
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
                    context,
                    column < row.cells.length ? row.cells[column] : null,
                    baseStyle,
                    headerStyle,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildCell(
    BuildContext context,
    JwcNoticeTableCell? cell,
    TextStyle baseStyle,
    TextStyle headerStyle,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      alignment: Alignment.centerLeft,
      child: Text(
        cell?.text ?? '',
        style: (cell?.header ?? false) ? headerStyle : baseStyle,
      ),
    );
  }

  Widget _buildMergedTable(
    BuildContext context,
    TextStyle baseStyle,
    TextStyle headerStyle,
  ) {
    final widths = List<double>.filled(table.columnCount, 76);
    for (final placement in table.placements) {
      final estimated = _estimatedColumnWidth(placement.cell.text);
      if (placement.cell.colspan == 1) {
        widths[placement.column] = math.max(
          widths[placement.column],
          estimated,
        );
      } else {
        final share = (estimated / placement.cell.colspan).clamp(76.0, 240.0);
        for (
          var column = placement.column;
          column < placement.column + placement.cell.colspan &&
              column < table.columnCount;
          column++
        ) {
          widths[column] = math.max(widths[column], share);
        }
      }
    }

    final rowHeights = List<double>.filled(table.rows.length, 40);
    final textScaler = MediaQuery.textScalerOf(context);
    for (final placement in table.placements) {
      if (placement.cell.rowspan != 1) continue;
      final width = _span(widths, placement.column, placement.cell.colspan);
      final height =
          _measureTextHeight(
            placement.cell.text,
            math.max(24, width - 16),
            placement.cell.header ? headerStyle : baseStyle,
            textScaler,
          ) +
          16;
      rowHeights[placement.row] = math.max(rowHeights[placement.row], height);
    }
    for (final placement in table.placements) {
      if (placement.cell.rowspan == 1) continue;
      final width = _span(widths, placement.column, placement.cell.colspan);
      final height =
          _measureTextHeight(
            placement.cell.text,
            math.max(24, width - 16),
            placement.cell.header ? headerStyle : baseStyle,
            textScaler,
          ) +
          16;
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
      borderRadius: BorderRadius.circular(8),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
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

  double _estimatedColumnWidth(String text) {
    final units = text.runes.length;
    return (76 + units * 7.5).clamp(76.0, 240.0);
  }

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
