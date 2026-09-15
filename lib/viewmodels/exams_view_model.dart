import '../repositories/exams_repository.dart';
import '../repositories/schedule_repository.dart';
import 'session_actions.dart';
import '../models/exam_entry.dart';
import 'view_model.dart';
import '../repositories/account_repository.dart';

class ExamsViewModel extends ViewModel {
  final ExamsRepository _exams;
  final ScheduleRepository _schedule;
  final SessionActions _session;
  ExamsViewModel(this._account, this._schedule, this._exams, this._session)
    : super([_session, _account, _schedule, _exams]);
  final AccountRepository _account;
  List<ExamEntry> get exams => _exams.exams;
  bool get hasExamsCache => _exams.hasExamsCache;
  bool get isLoggedIn => _account.isLoggedIn;
  String? get semesterName => _schedule.semesterName;
  bool get isLoading => _account.isLoading || _session.running;
  List<ExamEntry> get sortedExams =>
      [...exams]..sort((a, b) => a.examTime.compareTo(b.examTime));
}
