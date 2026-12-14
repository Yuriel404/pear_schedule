import 'dart:convert';
import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../app/runtime_support.dart';

/// 把 .ics 写入缓存目录，再交给系统「打开方式」。
///
/// 返回 false 表示写入失败、没有可打开日历文件的应用，或平台不支持；
/// 调用方应回退到分享面板，保证至少还能把文件交给 QQ / 微信 / 文件管理。
Future<bool> tryOpenIcsFile(String content, String fileName) async {
  try {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(utf8.encode(content), flush: true);

    // 文件写出来了但没有可用的「打开方式」（Windows）：直接按失败返回，
    // 调用方会退到分享面板。`open_filex` 在 Windows 上是空实现，调下去只会
    // 抛一次 MissingPluginException 再被下面的 catch 吞掉。
    if (!RuntimeSupport.supportsFileOpen) return false;

    var result = await OpenFilex.open(file.path, type: 'text/calendar');
    if (result.type == ResultType.done) return true;

    // 个别 ROM / 文件管理器只认 text/x-vcalendar。
    result = await OpenFilex.open(file.path, type: 'text/x-vcalendar');
    return result.type == ResultType.done;
  } catch (_) {
    return false;
  }
}
