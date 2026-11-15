import 'dart:typed_data';
import 'view_model.dart';
import '../models/background_image_transform.dart';
import '../repositories/settings_repository.dart';

class BackgroundSettingsViewModel extends ViewModel {
  BackgroundSettingsViewModel(this._settings) : super([_settings]);
  final SettingsRepository _settings;
  Future<void> Function() get clearScheduleBackground =>
      _settings.clearScheduleBackground;
  bool get hasScheduleBackground => _settings.hasScheduleBackground;
  Future<void> Function() get pickScheduleBackground =>
      _settings.pickScheduleBackground;
  Future<Uint8List?> Function() get selectScheduleBackgroundImage =>
      _settings.selectScheduleBackgroundImage;
  Future<void> Function(Uint8List?) get setScheduleBackgroundBytes =>
      _settings.setScheduleBackgroundBytes;
  Future<void> Function(BackgroundImageTransform)
  get setScheduleBackgroundTransform =>
      _settings.setScheduleBackgroundTransform;
  Uint8List? get scheduleBackgroundBytes => _settings.scheduleBackgroundBytes;
  BackgroundImageTransform get scheduleBackgroundTransform =>
      _settings.scheduleBackgroundTransform;
  double get scheduleBackgroundOpacity => _settings.scheduleBackgroundOpacity;
  Future<void> Function(double) get setScheduleBackgroundOpacity =>
      _settings.setScheduleBackgroundOpacity;
}
