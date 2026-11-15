import 'dart:io';

const _defaultSlug = 'likecheng-njust-schedule';

Future<void> main(List<String> arguments) async {
  final slug = _option(arguments, '--slug') ?? _defaultSlug;
  if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(slug)) {
    stderr.writeln('GitHub App slug 格式不正确：$slug');
    exitCode = 2;
    return;
  }

  final uri = Uri.https('github.com', '/apps/$slug');
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'LiKeChengAppVisibilityCheck',
    );
    final response = await request.close();
    final body = await response.transform(SystemEncoding().decoder).join();
    if (response.statusCode == 404) {
      stderr.writeln('GitHub App 不存在：$slug');
      exitCode = 1;
      return;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      stderr.writeln('读取 GitHub App 页面失败：HTTP ${response.statusCode}');
      exitCode = 1;
      return;
    }

    if (RegExp(
      r'is a private\s+GitHub App',
      caseSensitive: false,
    ).hasMatch(body)) {
      stderr
        ..writeln('GitHub App 是 private（Only on this account）。')
        ..writeln('普通用户访问 OAuth authorize 会得到 GitHub 404。')
        ..writeln('请到 GitHub App 设置点击 “Make this GitHub App public”。');
      exitCode = 1;
      return;
    }

    stdout.writeln('GitHub App 可见性正常：$slug');
    stdout.writeln('页面：$uri');
  } finally {
    client.close(force: true);
  }
}

String? _option(List<String> arguments, String name) {
  final prefix = '$name=';
  for (final argument in arguments) {
    if (argument.startsWith(prefix)) {
      return argument.substring(prefix.length).trim();
    }
  }
  return null;
}
