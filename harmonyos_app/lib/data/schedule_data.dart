import 'package:flutter/material.dart';

import '../models/course_block_data.dart';

const scheduleDays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

const scheduleTimes = [
  '08:00',
  '08:50',
  '09:40',
  '10:40',
  '11:30',
  '14:00',
  '14:50',
  '15:50',
  '16:40',
  '17:30',
  '19:00',
  '19:50',
  '20:40',
  '网课',
];

const scheduleEndTimes = [
  '08:45',
  '09:35',
  '10:25',
  '11:25',
  '12:15',
  '14:45',
  '15:35',
  '16:35',
  '17:25',
  '18:15',
  '19:45',
  '20:35',
  '21:25',
  '网课',
];

final scheduleCourses = [
  CourseBlockData(
    title: '高等数学',
    location: '教三-201',
    teacher: '刘老师',
    dayIndex: 0,
    startSection: 0,
    sectionCount: 2,
    color: const Color(0xFF8FD3C7),
    activeWeeks: weekRange(1, 18),
  ),
  CourseBlockData(
    title: '大学英语',
    location: '教一-407',
    teacher: 'Wang',
    dayIndex: 1,
    startSection: 2,
    sectionCount: 2,
    color: const Color(0xFFF6C177),
    activeWeeks: weekRange(1, 16),
  ),
  CourseBlockData(
    title: '数据结构',
    location: '教二-315',
    teacher: '周老师',
    dayIndex: 2,
    startSection: 4,
    sectionCount: 2,
    color: const Color(0xFF8DB6F7),
    activeWeeks: mergeWeeks([weekRange(5, 9), weekRange(11, 18)]),
  ),
  CourseBlockData(
    title: '大学物理',
    location: '理科楼-104',
    teacher: '陈老师',
    dayIndex: 3,
    startSection: 0,
    sectionCount: 3,
    color: const Color(0xFFA9D18E),
    activeWeeks: weekRange(1, 12),
  ),
  CourseBlockData(
    title: '工程制图',
    location: '机电楼-208',
    teacher: '马老师',
    dayIndex: 4,
    startSection: 6,
    sectionCount: 2,
    color: const Color(0xFFB39DDB),
    activeWeeks: weekRange(2, 14, step: 2),
  ),
  CourseBlockData(
    title: 'Python 实验',
    location: '实验中心 B306',
    teacher: '赵老师',
    dayIndex: 5,
    startSection: 4,
    sectionCount: 3,
    color: const Color(0xFFF4A7A7),
    activeWeeks: mergeWeeks([weekRange(9, 12), weekRange(14, 16)]),
  ),
  CourseBlockData(
    title: '班会',
    location: '辅导员办公室',
    teacher: '辅导员',
    dayIndex: 6,
    startSection: 8,
    sectionCount: 2,
    color: const Color(0xFF9CC5E7),
    activeWeeks: weekRange(1, 25),
  ),
];

List<int> weekRange(int start, int end, {int step = 1}) {
  return [for (var week = start; week <= end; week += step) week];
}

List<int> mergeWeeks(List<List<int>> groups) {
  final merged = groups.expand((group) => group).toSet().toList()..sort();
  return merged;
}
