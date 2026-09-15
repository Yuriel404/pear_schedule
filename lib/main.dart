import 'package:flutter/material.dart';

import 'app/app.dart';
import 'services/web_proxy_bootstrap.dart';

export 'app/app.dart' show MyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ensureWebProxyReady();
  runApp(const MyApp());
}
