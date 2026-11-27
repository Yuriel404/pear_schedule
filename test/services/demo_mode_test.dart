import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/lost_found_item.dart';
import 'package:njust_schedule/repositories/account_repository.dart';
import 'package:njust_schedule/repositories/exams_repository.dart';
import 'package:njust_schedule/repositories/schedule_repository.dart';
import 'package:njust_schedule/repositories/scores_repository.dart';
import 'package:njust_schedule/services/course_outline_service.dart';
import 'package:njust_schedule/services/demo_session.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/services/official_course_outline_service.dart';
import 'package:njust_schedule/services/preferences_service.dart';

void main() {
  group('本地演示账号', () {
    test('demo / demo 只在本地建立会话，不调用真实登录流程', () async {
      final demo = DemoSession(now: () => DateTime(2026, 11, 15, 10));
      final service = _CountingService(demo);
      final storage = _MemoryStorage();
      storage.values['saved_username'] = '923000001';
      storage.values['saved_password'] = 'encrypted-real-password';

      final account = LocalAccountRepository(
        service,
        storage,
        demoSession: demo,
      );
      final ok = await account.login(
        username: 'demo',
        password: 'demo',
        isGraduateAccount: false,
      );

      expect(ok, isTrue);
      expect(account.isLoggedIn, isTrue);
      expect(account.isDemoSession, isTrue);
      expect(account.savedUsername, DemoSession.username);
      expect(account.lastLoginStudentId, DemoSession.studentId);
      expect(service.loginCalls, 0);
      expect(storage.values['saved_username'], '923000001');
      expect(storage.values['saved_password'], 'encrypted-real-password');

      await account.logout();
      expect(account.isDemoSession, isFalse);
      expect(account.isLoggedIn, isFalse);
      expect(storage.values['saved_username'], '923000001');
      expect(storage.values['saved_password'], 'encrypted-real-password');
    });

    test('演示教务数据覆盖课表、成绩、考试与查询入口', () async {
      final demo = DemoSession(now: () => DateTime(2026, 11, 15, 10));
      demo.activate();
      final service = NjustJwcService(demoSession: demo);

      final schedule = await service.fetchSchedule();
      expect(schedule.studentName, DemoSession.studentName);
      expect(schedule.courses.length, greaterThanOrEqualTo(8));
      expect(schedule.courseTeachers, isNotEmpty);

      final scores = await service.fetchScores();
      expect(scores.length, greaterThanOrEqualTo(8));
      expect(await service.fetchBestCetScore(), isNotNull);

      final exams = await service.fetchExams(semesterName: demo.semesterName);
      expect(exams.length, greaterThanOrEqualTo(3));
      expect(
        await service.fetchSemesterStartDateFromJxzl(
          semesterName: demo.semesterName,
        ),
        demo.semesterStartDate,
      );

      expect(
        await service.fetchClassroomBuildings(campusCode: '01'),
        isNotEmpty,
      );
      expect(
        await service.fetchFreeClassrooms(
          semesterName: demo.semesterName,
          campusCode: '01',
          week: 10,
          weekday: 1,
        ),
        isNotEmpty,
      );
      expect(
        await service.fetchClassroomSchedule(
          semesterName: demo.semesterName,
          campusCode: '01',
          buildingId: 'e2',
          week: 10,
        ),
        isNotEmpty,
      );
      expect((await service.fetchTeacherDirectory()).teachers, isNotEmpty);
      expect(
        await service.fetchTeacherSchedule(
          semesterName: demo.semesterName,
          teacherId: 'demo-wang',
        ),
        isNotEmpty,
      );
      expect(
        (await service.fetchCourseLocationFilterOptions()).isEmpty,
        isFalse,
      );
      expect(
        await service.fetchCourseLocations(
          semesterName: demo.semesterName,
          keyword: '数据结构',
        ),
        isNotEmpty,
      );
      expect(await service.fetchEhall2PersonalData(), hasLength(4));
      expect(
        (await service.fetchLostFoundItems(type: LostFoundType.found)).items,
        isNotEmpty,
      );
      expect(await service.fetchConsultTypes(), isNotEmpty);
      expect((await service.fetchConsultingList()).items, isNotEmpty);
    });

    test('演示课程大纲同时提供镜像与官方样式数据', () async {
      final demo = DemoSession(now: () => DateTime(2026, 11, 15, 10));
      demo.activate();

      final mirror = await CourseOutlineService(
        demoSession: demo,
      ).fetch('11620301');
      expect(mirror.name, '数据结构');
      expect(mirror.hasOutline, isTrue);
      expect(mirror.chapters, isNotEmpty);
      expect(mirror.isOfficial, isFalse);

      final official = await OfficialCourseOutlineService(
        NjustJwcService(demoSession: demo),
        demo,
      ).fetch(mirror);
      expect(official, isNotNull);
      expect(official!.isOfficial, isTrue);
      expect(official.name, mirror.name);
    });

    test('演示刷新不改写真实课表、成绩与考试缓存', () async {
      final demo = DemoSession(now: () => DateTime(2026, 11, 15, 10));
      demo.activate();
      final service = NjustJwcService(demoSession: demo);
      final storage = _MemoryStorage()
        ..values['online_courses'] = '[{"title":"真实缓存"}]'
        ..values['score_entries'] = '[{"courseName":"真实成绩"}]'
        ..values['exam_entries'] = '[{"courseName":"真实考试"}]';

      final schedule = LocalScheduleRepository(
        service,
        storage,
        demoSession: demo,
      );
      final scores = LocalScoresRepository(service, storage, demoSession: demo);
      final exams = LocalExamsRepository(service, storage, demoSession: demo);

      await schedule.refresh();
      await scores.refresh(isGraduateAccount: false);
      await exams.refresh(
        semesterName: demo.semesterName,
        isGraduateAccount: false,
      );

      expect(schedule.scheduleCourses, isNotEmpty);
      expect(scores.scores, isNotEmpty);
      expect(exams.exams, isNotEmpty);
      expect(storage.values['online_courses'], '[{"title":"真实缓存"}]');
      expect(storage.values['score_entries'], '[{"courseName":"真实成绩"}]');
      expect(storage.values['exam_entries'], '[{"courseName":"真实考试"}]');
    });
  });
}

class _CountingService extends NjustJwcService {
  _CountingService(DemoSession demo) : super(demoSession: demo);

  int loginCalls = 0;

  @override
  Future<bool> login({
    required String username,
    required String password,
    String captcha = '',
    required bool isGraduateAccount,
    bool continueSingleSession = false,
    bool forceFreshAuth = false,
  }) async {
    loginCalls++;
    throw StateError('演示账号不应进入真实登录流程');
  }
}

class _MemoryStorage implements PreferencesService {
  final Map<String, String> values = {};

  @override
  Future<PreferencesService> open() async => this;

  @override
  bool? getBool(String key) => null;

  @override
  double? getDouble(String key) => null;

  @override
  String? getString(String key) => values[key];

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async => true;

  @override
  Future<bool> setDouble(String key, double value) async => true;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }
}
