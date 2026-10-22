/// 非 Web 平台没有浏览器下载语义：返回 false，由调用方走分享/保存路径。
Future<bool> downloadFile(
  List<int> bytes, {
  required String fileName,
  String mimeType = 'application/octet-stream',
}) async {
  return false;
}
