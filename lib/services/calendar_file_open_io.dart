import 'dart:convert';
import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// 把 .ics 写入缓存目录，再交给系统「打开方式」。
///
/// 返回 false 表示写入失败、没有可打开日历文件的应用，或平台不支持；
/// 调用方应回退到分享面板，保证至少还能把文件交给 QQ / 微信 / 文件管理。
Future<bool> tryOpenIcsFile(String content, String fileName) async {
  try {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(utf8.encode(content), flush: true);

    var result = await OpenFilex.open(file.path, type: 'text/calendar');
    if (result.type == ResultType.done) return true;

    // 个别 ROM / 文件管理器只认 text/x-vcalendar。
    result = await OpenFilex.open(file.path, type: 'text/x-vcalendar');
    return result.type == ResultType.done;
  } catch (_) {
    return false;
  }
}
