import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/remote_notice.dart';
import 'package:njust_schedule/models/semester_date_catalog.dart';

void main() {
  test('仓库保留可发布的公告源文件', () {
    final file = File('release/notice.json');
    expect(file.existsSync(), isTrue);

    final items = RemoteNotice.tryParseList(
      jsonDecode(file.readAsStringSync()),
    );
    expect(items, isNotEmpty);
    expect(items.every((item) => item.title.trim().isNotEmpty), isTrue);
  });

  test('仓库保留可解析的云端校历源文件', () {
    final file = File('release/semester_dates.json');
    expect(file.existsSync(), isTrue);

    final catalog = SemesterDateCatalog.tryParse(
      jsonDecode(file.readAsStringSync()),
    );
    expect(catalog, isNotNull);
    expect(catalog!.dateOf('2026-2027-1'), DateTime(2026, 8, 24));
  });
}
