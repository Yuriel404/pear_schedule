/// 非 IO 平台（Web）桩实现：详情页不会在 Web 打开，附件也走不到这里。
Future<bool> openJwcAttachmentNatively({
  required String url,
  required String fileName,
  void Function(double? progress)? onProgress,
}) async {
  onProgress?.call(null);
  return false;
}
