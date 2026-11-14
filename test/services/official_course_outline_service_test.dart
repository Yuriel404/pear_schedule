import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/services/official_course_outline_service.dart';

void main() {
  test('从 kcdg source 提取官方 jx02id', () {
    expect(
      officialOutlineIdFromSource(
        'https://webvpn.njust.edu.cn/path/kcxxAction.do'
        '?method=kcdgView&jx02id=5A1FC66005D2432EAFF9E674E4F06B76',
      ),
      '5A1FC66005D2432EAFF9E674E4F06B76',
    );
    expect(officialOutlineIdFromSource('https://example.test/no-id'), isNull);
    expect(officialOutlineIdFromSource(''), isNull);
  });
}
