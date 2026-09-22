import 'package:flutter/material.dart';

import 'app/app.dart';

export 'app/app.dart' show MyApp;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Web 代理由网络层在首次请求时初始化，不阻塞本地页面。
  runApp(const MyApp());
}
