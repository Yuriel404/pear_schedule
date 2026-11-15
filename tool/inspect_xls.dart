// 一次性探测脚本：打印 xls 全部非空单元格，确认坐标系与文本格式。
// 用法: dart tool/inspect_xls.dart <xls路径>
// ignore_for_file: avoid_print

import 'dart:io';
import 'package:excel2003/excel2003.dart';

void main(List<String> args) {
  final bytes = File(args[0]).readAsBytesSync();
  final reader = XlsReader.fromBytes(bytes);
  reader.open();
  final sheet = reader.sheet(0);
  print('sheet=${sheet.name} rows=${sheet.firstRow}..${sheet.lastRow} '
      'cols=${sheet.firstCol}..${sheet.lastCol}');
  for (var r = sheet.firstRow; r < sheet.lastRow; r++) {
    for (var c = sheet.firstCol; c < sheet.lastCol; c++) {
      final v = sheet.cell(r, c);
      if (v == null) continue;
      final s = v.toString();
      if (s.trim().isEmpty) continue;
      final codeUnits = s.codeUnits.take(4).map((u) => u.toRadixString(16)).join(' ');
      print('[$r,$c] <<<${s.replaceAll('\n', '\\n').replaceAll('\r', '\\r')}>>> codes=$codeUnits');
    }
  }
}
