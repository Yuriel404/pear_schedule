import 'package:url_launcher/url_launcher.dart';

/// 在系统浏览器里打开授权页。
Future<bool> openAuthorizationPage(Uri uri) async {
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
