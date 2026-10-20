import 'package:url_launcher/url_launcher.dart';

class ExternalLinkService {
  Future<bool> open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}
