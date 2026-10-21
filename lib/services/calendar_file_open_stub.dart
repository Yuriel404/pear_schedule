/// Web 等没有本地文件 API 的平台：不尝试打开，交给分享 / 下载。
Future<bool> tryOpenIcsFile(String content, String fileName) async => false;
