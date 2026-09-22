import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AppMetadataService {
  Future<String> localVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}-${info.buildNumber}';
  }
  Future<String> remoteVersion() async {
    final response = await http
        .get(
          Uri.parse(
            'https://course-cdn.njust.store/NJUSTSchedule/package_info.json',
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('版本信息获取失败 (${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final version = data['version']?.toString().trim() ?? '';
    if (version.isEmpty) throw Exception('远程版本信息缺少 version 字段');
    return version;
  }
}
