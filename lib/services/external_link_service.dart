import 'package:url_launcher/url_launcher.dart';

class ExternalLinkService {
  /// 打开外部链接；[webOnlyWindowName] 只在 Web 端生效，传 `_blank` 即新标签页。
  Future<bool> open(Uri uri, {String? webOnlyWindowName}) => launchUrl(
    uri,
    mode: LaunchMode.externalApplication,
    webOnlyWindowName: webOnlyWindowName,
  );
}
