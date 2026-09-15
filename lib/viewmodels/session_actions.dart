import 'package:flutter/foundation.dart';
import '../models/account_type.dart';
import '../repositories/account_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/exams_repository.dart';

class SessionActions extends ChangeNotifier {
  SessionActions(this._account, this._schedule, this._scores, this._exams);
  final AccountRepository _account;
  final ScheduleRepository _schedule;
  final ScoresRepository _scores;
  final ExamsRepository _exams;
  bool _running = false;
  bool get running => _running;
  String? _error;
  String? get error => _error;
  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _setRunning(bool value) {
    _running = value;
    notifyListeners();
  }

  Future<void> restoreCaches() async {
    await _schedule.restore();
    await _scores.restore();
    await _exams.restore();
  }

  Future<bool> _refresh({String? semester, bool refreshScores = true}) async {
    await _schedule.refresh(semesterName: semester);
    if (_schedule.lastError != null) {
      _error = _schedule.lastError;
      _account.invalidateSession(_error);
      return false;
    }
    await _exams.refresh(
      semesterName: _schedule.semesterName ?? '',
      isGraduateAccount: _account.isGraduateAccount,
    );
    if (refreshScores) {
      await _scores.refresh(isGraduateAccount: _account.isGraduateAccount);
    }
    _error = _exams.lastError ?? (refreshScores ? _scores.lastError : null);
    _account.invalidateSession(_exams.lastError);
    if (refreshScores) _account.invalidateSession(_scores.lastError);
    return _error == null;
  }

  Future<bool> loginAndSync({
    required String username,
    required String password,
    String captcha = '',
    bool persistCredentials = true,
  }) async {
    final isGraduateAccount =
        AccountType.fromStudentId(username) == AccountType.graduate;
    if (_running) return false;
    if (username.trim().isEmpty || password.isEmpty) {
      _error = '请输入学号和密码';
      notifyListeners();
      return false;
    }
    _error = null;
    _setRunning(true);
    try {
      final changed =
          _account.savedUsername != username.trim() ||
          _account.isGraduateAccount != isGraduateAccount;
      final ok = await _account.login(
        username: username,
        password: password,
        isGraduateAccount: isGraduateAccount,
        captcha: captcha,
        persistCredentials: persistCredentials,
      );
      if (!ok) {
        _error = _account.lastError;
        return false;
      }
      if (changed) {
        await _schedule.clearRemoteState();
        await _scores.clearRemoteState();
        await _exams.clearRemoteState();
      }
      return await _refresh();
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
      return false;
    } finally {
      _setRunning(false);
    }
  }

  Future<void> resync() async {
    if (_running) return;
    if (!_account.hasSavedCredentials) {
      _error = '本地未保存账号信息，请重新登录';
      notifyListeners();
      return;
    }
    if (_account.isGraduateAccount && _account.isLoggedIn) {
      _error = null;
      _setRunning(true);
      try {
        await _refresh(semester: _schedule.semesterName);
      } finally {
        _setRunning(false);
      }
    } else {
      await loginAndSync(
        username: _account.savedUsername!,
        password: _account.savedPassword!,
        persistCredentials: false,
      );
    }
  }

  Future<void> selectSemester(String value) async {
    if (_running || !_account.isLoggedIn) return;
    if (value == _schedule.semesterName && _schedule.hasLiveData) return;
    _error = null;
    _setRunning(true);
    try {
      // Clear the previous term's exam cache before changing terms.
      await _exams.clearRemoteState();
      await _refresh(semester: value, refreshScores: false);
    } finally {
      _setRunning(false);
    }
  }

  Future<void> logout() async {
    if (_running) return;
    _error = null;
    await _account.logout();
    notifyListeners();
  }
}
