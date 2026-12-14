import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/app/app_scope.dart';
import 'package:njust_schedule/data/agenda_database.dart';
import 'package:njust_schedule/services/preferences_service.dart';
import 'package:njust_schedule/views/zxzx_consult_ask_page.dart';

class _MemoryStorage implements PreferencesService {
  final Map<String, Object?> values = {};

  @override
  Future<PreferencesService> open() async => this;
  @override
  String? getString(String key) => values[key] as String?;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  double? getDouble(String key) => (values[key] as num?)?.toDouble();
  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

void main() {
  testWidgets('提问页移除说明文案，隐私提示进入输入框，字段名与提交栏统一', (tester) async {
    final dependencies = AppDependencies(
      storage: _MemoryStorage(),
      agendaDatabase: AgendaDatabase(NativeDatabase.memory()),
    );
    addTearDown(dependencies.dispose);
    await dependencies.settingsRepository.restore();
    await dependencies.agenda.ready;
    await tester.pumpWidget(
      AppScope(
        dependencies: dependencies,
        child: const MaterialApp(home: ZxzxConsultAskPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('向学校各部门提问，问题与答复全校可见'), findsNothing);
    expect(find.textContaining('提交后可在「我的咨询」里查看或删除'), findsNothing);
    expect(find.textContaining('咨询内容默认全校公开'), findsNothing);
    expect(find.text('内容可能会被公开，切勿上传或发布隐私内容'), findsOneWidget);
    expect(find.text('联系方式（不会公开展示）'), findsOneWidget);
    expect(find.text('部门与类型'), findsOneWidget);
    expect(find.text('提交'), findsOneWidget);
  });
}
