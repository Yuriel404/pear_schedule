import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// 课程类别映射库：教务课程号 → 类别名。
///
/// 数据来自 `assets/course_categories.json`，由
/// `tool/build_course_categories.py` 从课程大纲站
/// （`https://kcdg.njust.store/index.json`）的「在用」课程生成。
///
/// 为什么不用关键词猜：教务的课名五花八门，「球」能命中「地球科学」，
/// 「设计」既可能是专业课也可能是课程设计。映射库用课程号（教务里唯一且
/// 稳定）直接查，查不到才退回关键词规则，学期报告里的「课程成分」才不会
/// 凭字面瞎猜。
///
/// 加载失败（asset 缺失、格式变了）时返回 [empty]，调用方继续用内置规则，
/// 不影响页面可用。
///
/// 注意：本类服务于**学期报告**（本地 asset 映射），与
/// `models/course_category_catalog.dart` 的同名类不是一份数据——后者解析远端
/// `xxk.json`，供选课页使用。两者仅靠 import 路径区分，改动时先确认 import。
class CourseCategoryCatalog {
  const CourseCategoryCatalog._({
    required List<String> categories,
    required Map<String, int> byCode,
    required Map<String, int> byDepartment,
  }) : _categories = categories,
       _byCode = byCode,
       _byDepartment = byDepartment;

  /// 空库：所有查询都返回 null，调用方退回关键词规则。
  static const empty = CourseCategoryCatalog._(
    categories: <String>[],
    byCode: <String, int>{},
    byDepartment: <String, int>{},
  );

  final List<String> _categories;

  /// 课程号 → `_categories` 下标。
  final Map<String, int> _byCode;

  /// 院系名 → `_categories` 下标（课程号查不到时的第二选择）。
  final Map<String, int> _byDepartment;

  static CourseCategoryCatalog? _cached;

  /// 映射库加载或清空时递增，供界面在异步加载完成后重建。
  ///
  /// 课表、单日视图这类页面会在映射库就绪前先画一帧（只按课名兜底判断），
  /// 加载完成后靠这个通知刷新体育课标记。
  static final ValueNotifier<int> _revision = ValueNotifier<int>(0);
  static ValueListenable<int> get revision => _revision;

  /// 已加载的映射库；尚未加载或加载失败（空库）时为 null。
  static CourseCategoryCatalog? get current => _cached;

  /// 类别顺序，下标与 [categoryOf] 返回值对应。
  List<String> get categories => _categories;

  bool get isEmpty => _byCode.isEmpty && _byDepartment.isEmpty;

  /// 按课程号查类别；查不到返回 null。
  String? categoryOfCode(String? code) {
    final key = code?.trim() ?? '';
    if (key.isEmpty) return null;
    final index = _byCode[key];
    if (index == null || index < 0 || index >= _categories.length) {
      return null;
    }
    return _categories[index];
  }

  /// 按开课院系查类别；查不到返回 null。
  String? categoryOfDepartment(String? department) {
    final key = department?.trim() ?? '';
    if (key.isEmpty) return null;
    final index = _byDepartment[key];
    if (index == null || index < 0 || index >= _categories.length) {
      return null;
    }
    return _categories[index];
  }

  /// 读取 asset 并缓存。多次调用只解析一次。
  ///
  /// 解析失败不抛异常：学期报告是本地功能，映射库坏了也应该照常出结果，
  /// 只是类别退回关键词规则。
  static Future<CourseCategoryCatalog> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    try {
      final text = await rootBundle.loadString('assets/course_categories.json');
      final catalog = parse(text);
      _cached = catalog;
      _revision.value++;
      return catalog;
    } catch (error) {
      debugPrint('[course-category] 课程类别映射库加载失败，退回关键词规则：$error');
      _cached = empty;
      _revision.value++;
      return empty;
    }
  }

  /// 解析 JSON 文本。单独暴露出来便于测试。
  @visibleForTesting
  static CourseCategoryCatalog parse(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return empty;

    final rawCategories = decoded['categories'];
    if (rawCategories is! List) return empty;
    final categories = <String>[
      for (final item in rawCategories) item?.toString() ?? '',
    ];
    if (categories.isEmpty) return empty;

    Map<String, int> readIndexMap(Object? raw) {
      if (raw is! Map) return const <String, int>{};
      final result = <String, int>{};
      raw.forEach((key, value) {
        final index = value is int ? value : int.tryParse('$value');
        if (index == null) return;
        if (index < 0 || index >= categories.length) return;
        final name = '$key'.trim();
        if (name.isEmpty) return;
        result[name] = index;
      });
      return result;
    }

    return CourseCategoryCatalog._(
      categories: categories,
      byCode: readIndexMap(decoded['courses']),
      byDepartment: readIndexMap(decoded['departments']),
    );
  }

  /// 测试用：清掉缓存，避免不同用例互相影响。
  @visibleForTesting
  static void resetCache() {
    _cached = null;
    _revision.value++;
  }
}
