import 'package:flutter/foundation.dart';

abstract class Repository extends ChangeNotifier {
  bool _disposed = false;
  bool get isDisposed => _disposed;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
