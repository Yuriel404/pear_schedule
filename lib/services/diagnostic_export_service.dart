import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

/// 诊断日志导出。
///
/// 报告动辄几 KB 到上百 KB，塞进剪贴板既难粘贴也容易被截断，
/// 因此统一导出为 txt 文件后交给系统分享（微信用「文件」发送即可）。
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

  /// 把文本作为 txt 附件交给系统分享。
  ///
  /// [XFile.fromData] 由 share_plus 在分享前落盘为临时文件，
  /// 因此无需自行申请存储权限；Web 上不可用时会自动降级为下载文件。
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
