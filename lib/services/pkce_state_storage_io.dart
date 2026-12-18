import 'package:shared_preferences/shared_preferences.dart';

// 原生端的 PKCE 暂存：本机偏好存储。
//
// 授权跳转由系统浏览器完成，系统可能在回调前回收 App 进程；只放内存会让
// 冷启动回来时拿不到 verifier。回调完成或退出登录时立即删除，避免长期留存。

Future<void> writePkceState(String key, String value) async {
  final preferences = await SharedPreferences.getInstance();
  await preferences.setString(key, value);
}

Future<String?> readPkceState(String key) async {
  final preferences = await SharedPreferences.getInstance();
  return preferences.getString(key);
}

Future<void> removePkceState(String key) async {
  final preferences = await SharedPreferences.getInstance();
  await preferences.remove(key);
}
