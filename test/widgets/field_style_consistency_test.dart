import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 输入框/选择框的圆角、填充、描边、提示字号只允许在 `lib/widgets/app_field.dart`
/// 与主题里定义。页面上再写一份 `OutlineInputBorder` / `fillColor` / `hintStyle`
/// 就会重新出现「同一次安装里两个页面长得不一样」的问题。
///
/// 选择框共用 `AppDropdownField`（见 `app_field.dart`），页面不需要自己包
/// `InputDecorator + DropdownButton` 的外观。
void main() {
  test('页面不手写输入框与选择框的外观', () {
    final offenders = <String>[];
    final pattern = RegExp(
      r'OutlineInputBorder\s*\(|fillColor\s*:|hintStyle\s*:|floatingLabelStyle\s*:',
    );
    final roots = [Directory('lib/views'), Directory('lib/widgets')];
    for (final root in roots) {
      if (!root.existsSync()) continue;
      for (final entity in root.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (normalized.endsWith('lib/widgets/app_field.dart')) continue;
        final source = entity.readAsStringSync();
        if (pattern.hasMatch(source)) offenders.add(entity.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '输入框外观必须走 appFieldDecoration / AppTextField / AppDropdownField，'
          '请删除页面里手写的 OutlineInputBorder、fillColor、hintStyle。',
    );
  });
}
