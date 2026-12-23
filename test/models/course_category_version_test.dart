import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/course_category_version.dart';

void main() {
  group('选修分类口径版本', () {
    test('2022 版覆盖 22 ~ 25 级，2026 版覆盖 26 ~ 29 级', () {
      expect(CourseCategoryVersion.forEnrollmentYear(2021), isNull);
      expect(
        CourseCategoryVersion.forEnrollmentYear(2022),
        CourseCategoryVersion.v2022,
      );
      expect(
        CourseCategoryVersion.forEnrollmentYear(2025),
        CourseCategoryVersion.v2022,
      );
      expect(
        CourseCategoryVersion.forEnrollmentYear(2026),
        CourseCategoryVersion.v2026,
      );
      expect(
        CourseCategoryVersion.forEnrollmentYear(2029),
        CourseCategoryVersion.v2026,
      );
      expect(CourseCategoryVersion.forEnrollmentYear(2030), isNull);
    });

    test('本科按学号第 2、3 位推入学年份', () {
      expect(enrollmentYearFromStudentId('922110800724'), 2022);
      expect(enrollmentYearFromStudentId('925110800724'), 2025);
      expect(enrollmentYearFromStudentId('926110800724'), 2026);
      expect(enrollmentYearFromStudentId('JY926110800724'), 2026);
    });

    test('非本科或格式不符不推断年级', () {
      expect(enrollmentYearFromStudentId(null), isNull);
      expect(enrollmentYearFromStudentId(''), isNull);
      expect(enrollmentYearFromStudentId('92'), isNull);
      expect(enrollmentYearFromStudentId('2022110800724'), isNull);
      expect(enrollmentYearFromStudentId('9A2110800724'), isNull);
    });

    test('存档值可往返', () {
      expect(CourseCategoryVersion.v2022.storageValue, '2022');
      expect(CourseCategoryVersion.v2026.storageValue, '2026');
      expect(
        CourseCategoryVersion.fromStorage('2022'),
        CourseCategoryVersion.v2022,
      );
      expect(CourseCategoryVersion.fromStorage('auto'), isNull);
    });
  });
}
