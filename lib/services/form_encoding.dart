/// `application/x-www-form-urlencoded` 的表单编码。
///
/// 不要用 `Uri(queryParameters: fields).query`：Dart 把空字符串当作「无值」，
/// 会输出 `a&b=x`，而标准表单是 `a=&b=x`。少这三个字节的等号，
/// ASP.NET WebForms 会把它判成无效回发，直接返回 200 加空正文
/// （实测实验教学管理系统的课程切换就是这样静默失败的）。
String encodeFormFields(Map<String, String> fields) {
  return encodeFormEntries(fields.entries);
}

/// 允许同名键重复出现的表单编码（如每道评教题各自的 `pj06xh`）。
String encodeFormEntries(Iterable<MapEntry<String, String>> fields) {
  final buffer = StringBuffer();
  var first = true;
  for (final field in fields) {
    if (!first) buffer.write('&');
    first = false;
    buffer
      ..write(Uri.encodeQueryComponent(field.key))
      ..write('=')
      ..write(Uri.encodeQueryComponent(field.value));
  }
  return buffer.toString();
}
