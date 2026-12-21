import '../services/external_link_service.dart';

class LinksRepository {
  LinksRepository(this._service);
  final ExternalLinkService _service;
  Future<bool> open(String url, {String? webOnlyWindowName}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return false;
    try {
      return await _service.open(uri, webOnlyWindowName: webOnlyWindowName);
    } catch (_) {
      return false;
    }
  }
}
