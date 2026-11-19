import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/semester_start_date_sync.dart';

void main() {
  final date = DateTime(2026, 9, 7);

  String? text({
    bool syncEnabled = true,
    bool noticeEnabled = true,
    bool hasDate = true,
  }) {
    return syncReadyNoticeText(
      syncEnabled: syncEnabled,
      noticeEnabled: noticeEnabled,
      semester: '2026-2027-1',
      startDate: hasDate ? date : null,
      sourceLabel: '云端同步',
    );
  }

  test('自动提示：学期号、具体日期与来源都要带上', () {
    // 光说「已读取课表与开学日期」用户不知道是哪一学期、哪一天，
    // 核对时还得再翻设置页：三项信息缺一不可。
    final notice = text();
    expect(notice, isNotNull);
    expect(notice, contains('2026-2027-1'));
    expect(notice, contains('2026-09-07'));
    expect(notice, contains('云端同步'));
  });

  test('用户点过「不再提醒」（或关掉设置开关）后：不再产出提示', () {
    // 提示条上的「不再提醒」与设置页「同步完成提示」写的是同一个偏好。
    // 返回 null 时调用点不会 showSnackBar——这正是「关闭后不再显示」的落点。
    expect(text(noticeEnabled: false), isNull);
  });

  test('同步总开关关闭、或本地没有开学日期：同样不产出提示', () {
    // 既有抑制条件不受本次改动影响：同步关闭时整条同步不工作，
    // 没有日期时说不清具体值（该场景由 missing / 弹窗路径负责）。
    expect(text(syncEnabled: false), isNull);
    expect(text(hasDate: false), isNull);
  });

  test('提示条到点自动消失：带按钮也不能常驻', () {
    // 坑：Flutter 3.4x 起 `SnackBar.persist` 默认取 `action != null`，
    // 于是带「不再提醒」的这条提示**永不自动消失**，一直挂在屏幕底部
    // （用户实测：提示「已读取 2026-2027-1 学期课表和开学日期」不会自己走）。
    // 「设置 → 同步完成提示」开关只能让它下次不再弹，对已经在屏幕上这条无效。
    final snackBar = buildSyncNoticeSnackBar(
      text: '已读取 2026-2027-1 学期课表和开学日期 2026-08-24（云端同步）',
      duration: const Duration(seconds: 5),
      action: SnackBarAction(label: '不再提醒', onPressed: () {}),
    );
    expect(snackBar.persist, isFalse);
    expect(snackBar.duration, const Duration(seconds: 5));
  });

  group('缺失提示的弹出条件', () {
    test('手动路径始终弹：开关关着也要有回显', () {
      // 设置页点「同步开学日期」、切换学期都走手动路径。用户手点下去
      // 却什么都没有的话，会以为功能坏了。
      expect(
        shouldShowMissingNotice(manual: true, noticeEnabled: false),
        isTrue,
      );
      expect(
        shouldShowMissingNotice(manual: true, noticeEnabled: true),
        isTrue,
      );
    });

    test('自动路径尊重开关：点过「不再提示」就不再打扰', () {
      expect(
        shouldShowMissingNotice(manual: false, noticeEnabled: false),
        isFalse,
      );
      expect(
        shouldShowMissingNotice(manual: false, noticeEnabled: true),
        isTrue,
      );
    });
  });
}
