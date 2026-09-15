import '../models/free_classroom_entry.dart';
import '../services/njust_jwc_service.dart';

class ClassroomRepository {
  ClassroomRepository(this._service);
  final NjustJwcService _service;
  Future<List<FreeClassroomEntry>> fetch({
    required String semesterName,
    required String campusCode,
    required int week,
    required int weekday,
  }) => _service.fetchFreeClassrooms(
    semesterName: semesterName,
    campusCode: campusCode,
    week: week,
    weekday: weekday,
  );
}
