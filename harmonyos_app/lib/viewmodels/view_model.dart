import 'package:flutter/foundation.dart';

abstract class ViewModel extends ChangeNotifier {
  ViewModel(Iterable<Listenable> sources) : _sources = List.of(sources) {
    for (final source in _sources) {
      source.addListener(onDataChanged);
    }
  }
  final List<Listenable> _sources;
  bool _disposed = false;
  bool get isDisposed => _disposed;
  void updateState(VoidCallback action) {
    action();
    notifyListeners();
  }

  void onDataChanged() => notifyListeners();
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final source in _sources) {
      source.removeListener(onDataChanged);
    }
    super.dispose();
  }
}
