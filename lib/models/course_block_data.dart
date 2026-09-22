import 'package:flutter/material.dart';

enum CourseDataSource { remote, custom, exam }

class CourseBlockData {
  const CourseBlockData({
    this.id = '',
    this.source = CourseDataSource.remote,
    required this.title,
    this.note = '',
    required this.location,
    required this.teacher,
    this.courseCode = '',
    this.credit = '',
    required this.dayIndex,
    required this.startSection,
    required this.sectionCount,
    required this.color,
    required this.activeWeeks,
  });

  final String id;
  final CourseDataSource source;
  final String title;
  final String note;
  final String location;
  final String teacher;
  /// 教务课程号，例如 21420102；自定义课程/考试为空。
  final String courseCode;
  /// 学分，例如 0.5；自定义课程/考试为空。
  final String credit;
  final int dayIndex;
  final int startSection;
  final int sectionCount;
  final Color color;
  final List<int> activeWeeks;

  int get endSection => startSection + sectionCount;

  String get sourceLabel {
    switch (source) {
      case CourseDataSource.custom:
        return '自定义课程';
      case CourseDataSource.exam:
        return '考试';
      case CourseDataSource.remote:
        return '';
    }
  }

  bool overlapsWith(CourseBlockData other) {
    if (dayIndex != other.dayIndex) {
      return false;
    }
    return startSection < other.endSection && other.startSection < endSection;
  }

  CourseBlockData copyWith({
    String? id,
    CourseDataSource? source,
    String? title,
    String? note,
    String? location,
    String? teacher,
    String? courseCode,
    String? credit,
    int? dayIndex,
    int? startSection,
    int? sectionCount,
    Color? color,
    List<int>? activeWeeks,
  }) {
    return CourseBlockData(
      id: id ?? this.id,
      source: source ?? this.source,
      title: title ?? this.title,
      note: note ?? this.note,
      location: location ?? this.location,
      teacher: teacher ?? this.teacher,
      courseCode: courseCode ?? this.courseCode,
      credit: credit ?? this.credit,
      dayIndex: dayIndex ?? this.dayIndex,
      startSection: startSection ?? this.startSection,
      sectionCount: sectionCount ?? this.sectionCount,
      color: color ?? this.color,
      activeWeeks: activeWeeks ?? this.activeWeeks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source': source.name,
      'title': title,
      'note': note,
      'location': location,
      'teacher': teacher,
      'courseCode': courseCode,
      'credit': credit,
      'dayIndex': dayIndex,
      'startSection': startSection,
      'sectionCount': sectionCount,
      'color': color.toARGB32(),
      'activeWeeks': activeWeeks,
    };
  }

  factory CourseBlockData.fromJson(Map<String, dynamic> json) {
    return CourseBlockData(
      id: json['id']?.toString() ?? '',
      source: CourseDataSource.values.firstWhere(
        (value) => value.name == json['source']?.toString(),
        orElse: () => CourseDataSource.remote,
      ),
      title: json['title']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      teacher: json['teacher']?.toString() ?? '',
      courseCode: json['courseCode']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
      dayIndex: (json['dayIndex'] as num?)?.toInt() ?? 0,
      startSection: (json['startSection'] as num?)?.toInt() ?? 0,
      sectionCount: (json['sectionCount'] as num?)?.toInt() ?? 1,
      color: Color((json['color'] as num?)?.toInt() ?? 0xFF9A8AE6),
      activeWeeks: (json['activeWeeks'] as List<dynamic>? ?? const [])
          .map((value) => (value as num).toInt())
          .toList(),
    );
  }
}
