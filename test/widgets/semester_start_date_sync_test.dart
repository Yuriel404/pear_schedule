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
}
