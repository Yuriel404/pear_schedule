import 'view_model.dart';
import '../repositories/settings_repository.dart';

class SettingsViewModel extends ViewModel {
  SettingsViewModel(this._settings) : super([_settings]);
  final SettingsRepository _settings;
  Future<void> Function() get clearSemesterStartDate =>
      _settings.clearSemesterStartDate;
  double get scheduleBackgroundOpacity => _settings.scheduleBackgroundOpacity;
  DateTime? get semesterStartDate => _settings.semesterStartDate;
  Future<void> Function(double) get setScheduleBackgroundOpacity =>
      _settings.setScheduleBackgroundOpacity;
  Future<void> Function(DateTime) get setSemesterStartDate =>
      _settings.setSemesterStartDate;
  bool get showSectionStartTime => _settings.showSectionStartTime;
  bool get showSectionEndTime => _settings.showSectionEndTime;
  bool get overlapOffsetEnabled => _settings.overlapOffsetEnabled;
  bool get showNoteStar => _settings.showNoteStar;
  bool get hideJiangyinInSchedule => _settings.hideJiangyinInSchedule;
  bool get showBuildingHintInDetail => _settings.showBuildingHintInDetail;
  Future<void> Function(bool) get setShowNoteStar =>
      _settings.setShowNoteStar;
  Future<void> Function(bool) get setHideJiangyinInSchedule =>
      _settings.setHideJiangyinInSchedule;
  Future<void> Function(bool) get setShowBuildingHintInDetail =>
      _settings.setShowBuildingHintInDetail;
  Future<void> Function(bool) get setShowSectionStartTime =>
      _settings.setShowSectionStartTime;
  Future<void> Function(bool) get setShowSectionEndTime =>
      _settings.setShowSectionEndTime;
  Future<void> Function(bool) get setOverlapOffsetEnabled =>
      _settings.setOverlapOffsetEnabled;
}
