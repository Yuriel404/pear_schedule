import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'web_file_download.dart' as web_file;

/// 诊断日志导出。
///
/// 报告动辄几 KB 到上百 KB，塞进剪贴板既难粘贴也容易被截断，
/// 因此统一导出为 txt 文件。保存走通用文件保存服务，分享则用本服务生成
/// 同名附件并交给系统分享（微信用「文件」发送即可）。
///
/// Web 端例外：桌面浏览器支持 `navigator.share(files)`，share_plus 会弹
/// Web Share 面板而不是下载；所以 Web 上改为直接下载文件。
class DiagnosticExportService {
  const DiagnosticExportService();

  /// 生成便于区分的文件名，例如 `njust_diagnostic_20260922_204512.txt`。
  static String fileNameFor({
    String prefix = 'njust_diagnostic',
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${time.year}${two(time.month)}${two(time.day)}'
        '_${two(time.hour)}${two(time.minute)}${two(time.second)}';
    return '${prefix}_$stamp.txt';
  }

  /// 把文本作为 txt 文件直接下载（仅 Web 有意义）。
  ///
  /// 桌面 Chrome / Edge 的 `navigator.canShare(files)` 为 true，share_plus 会弹
  /// Web Share 面板；`downloadFallbackEnabled` 只在不能分享时才生效。诊断日志
  /// 在电脑上需要的是「另存为」，所以这里绕过分享，主动触发浏览器下载。
  Future<bool> downloadAsTextFile(String content, {required String fileName}) {
    return web_file.downloadFile(
      utf8.encode(content),
      fileName: fileName,
      mimeType: 'text/plain',
    );
  }

  /// 把文本作为 txt 附件交给系统分享（非 Web 平台）。
  ///
  /// [XFile.fromData] 由 share_plus 在分享前落盘为临时文件，
  /// 因此无需自行申请存储权限；Web 上由 [downloadAsTextFile] 直接下载。
  /// 把分享结果转成给用户看的一句话提示。
  static String describeResult(ShareResult result, String fileName) {
    final status = result.status;
    if (status == ShareResultStatus.success) {
      return '已发送：$fileName';
    }
    if (status == ShareResultStatus.dismissed) {
      return '已取消发送：$fileName（可再次点击重试）';
    }
    return '已生成 $fileName，系统未返回分享结果';
  }

  Future<ShareResult> shareAsTextFile(
    String content, {
    required String fileName,
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
    bool downloadFallbackEnabled = true,
  }) {
    final file = XFile.fromData(
      utf8.encode(content),
      name: fileName,
      mimeType: 'text/plain',
    );
    return SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [fileName],
        subject: subject,
        text: text,
        sharePositionOrigin: sharePositionOrigin,
        downloadFallbackEnabled: downloadFallbackEnabled,
      ),
    );
  }
}

/// 由当前界面推导分享弹窗的锚点（iPad / macOS 必须提供，否则会抛异常）。
Rect? shareOriginOf(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is RenderBox && renderObject.hasSize) {
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }
  return null;
}
