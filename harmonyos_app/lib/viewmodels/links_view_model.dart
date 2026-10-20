import '../repositories/links_repository.dart';

class LinksViewModel {
  LinksViewModel(this._links);
  final LinksRepository _links;
  Future<bool> open(String url) => _links.open(url);
}
