import '../models/exam_entry.dart';
import '../repositories/course_teacher_repository.dart';
import '../repositories/exams_repository.dart';
import '../repositories/schedule_repository.dart';
import '../services/course_teacher_lookup.dart';
import 'session_actions.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';

class ExamsViewModel extends ViewModel {
  final ExamsRepository _exams;
  final ScheduleRepository _schedule;
  final SessionActions _session;
  final CourseTeacherRepository _courseTeachers;
  ExamsViewModel(
    this._account,
    this._schedule,
    this._exams,
    this._session,
    this._courseTeachers,
  ) : super([_session, _account, _schedule, _exams, _courseTeachers]);
  final AccountRepository _account;
  List<ExamEntry> get exams => _exams.exams;

  /// 某场考试的任课教师。
  ///
  /// 本科教务考试表没有教师列：先按「学期 + 课程号」查课表同步攒下的对照表；
  /// 研究生考试没有课程号，再拿当前学期课表按归一化课程名匹配。都查不到时
  /// 返回 null，界面就不显示教师一行。
  String? teacherOf(ExamEntry exam) => lookupExamTeacher(
    teacherOfCode: _courseTeachers.teacherOf,
    currentSemester: _schedule.semesterName,
    currentCourses: _schedule.onlineCourses,
    exam: exam,
  );
  bool get hasExamsCache => _exams.hasExamsCache;
  bool get isLoggedIn => _account.isLoggedIn;
  bool get isGraduateAccount => _account.isGraduateAccount;
  String? get semesterName => _schedule.semesterName;
  bool get isLoading => _account.isLoading || _session.running;

  /// 用户主动下拉刷新：走全局同步，刷新课表与当前学期考试安排，
  /// 不叠加后台错峰延时；会话过期由请求层静默重登负责。
  Future<void> refresh() => _session.resync(userInitiated: true);
  List<ExamEntry> get sortedExams => sortedExamsAt(DateTime.now());

  /// 未结束的考试在前（按开考时间升序），已结束的考试在后（最近考完的在前）。
  ///
  /// 考过的考试仍保留在列表里供回看，但不应把即将到来的考试挤到屏幕下面。
  List<ExamEntry> sortedExamsAt(DateTime now) {
    final list = [...exams];
    list.sort((a, b) {
      final aPast = a.isPast(now);
      final bPast = b.isPast(now);
      if (aPast != bPast) return aPast ? 1 : -1;
      // 排序用展示时间：用户改过开考时间后，列表要按他改的时间排。
      final byTime = aPast
          ? b.displayExamTime.compareTo(a.displayExamTime)
          : a.displayExamTime.compareTo(b.displayExamTime);
      return byTime != 0 ? byTime : a.title.compareTo(b.title);
    });
    return list;
  }

  /// 新增 / 修改一条自建考试。返回保存后的条目（新增时 id 由仓库生成）。
  Future<ExamEntry> saveCustomExam(ExamEntry exam) =>
      _exams.saveCustomExam(exam);

  Future<void> deleteCustomExam(String id) => _exams.deleteCustomExam(id);

  /// 保存一条教务考试的手动修改。
  Future<void> saveExamOverride(ExamEntry exam) =>
      _exams.saveExamOverride(exam);

  /// 清除手动修改，恢复教务值。
  Future<void> restoreExamAutoValues(ExamEntry exam) =>
      _exams.restoreExamAutoValues(exam);
}
