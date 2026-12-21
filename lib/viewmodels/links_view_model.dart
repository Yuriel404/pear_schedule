import '../repositories/links_repository.dart';

class LinksViewModel {
  LinksViewModel(this._links);
  final LinksRepository _links;
  Future<bool> open(String url, {String? webOnlyWindowName}) =>
      _links.open(url, webOnlyWindowName: webOnlyWindowName);
}
