import 'package:flutter/foundation.dart';
import '../models/account_type.dart';
import '../repositories/account_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/scores_repository.dart';
import '../repositories/exams_repository.dart';
import '../services/diagnostic_log.dart';

class SessionActions extends ChangeNotifier {
  SessionActions(
    this._account,
    this._schedule,
    this._scores,
    this._exams, {
    DiagnosticLog? diagnostics,
  }) : _diagnostics = diagnostics;
  final AccountRepository _account;
  final ScheduleRepository _schedule;
  final ScoresRepository _scores;
  final ExamsRepository _exams;
  final DiagnosticLog? _diagnostics;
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
      _recordFailure('同步课表', _schedule.lastError);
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
    _recordFailure('同步考试安排', _exams.lastError);
    _account.invalidateSession(_exams.lastError);
    if (refreshScores) {
      _recordFailure('同步成绩', _scores.lastError);
      _account.invalidateSession(_scores.lastError);
    }
    return _error == null;
  }

  void _recordFailure(String step, String? message) {
    if (message == null || message.isEmpty) return;
    _diagnostics?.add(step: step, detail: message, isError: true);
  }

  String get _accountKindLabel =>
      _account.isGraduateAccount ? '研究生' : '本科生';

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
        _recordFailure('登录（$_accountKindLabel）', _error);
        return false;
      }
      if (changed) {
        await _schedule.clearRemoteState();
        await _scores.clearRemoteState();
        await _exams.clearRemoteState();
      }
      final succeeded = await _refresh();
      if (succeeded) {
        _diagnostics?.add(
          step: '登录并同步（$_accountKindLabel）',
          detail: '成功，当前学期 ${_schedule.semesterName ?? '未知'}',
        );
      }
      return succeeded;
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
      _recordFailure('登录（$_accountKindLabel）', _error);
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
    if (_running) return;
    if (!_account.isLoggedIn) {
      _error = '登录状态已失效，请重新登录';
      _recordFailure('切换学期 → $value', _error);
      notifyListeners();
      return;
    }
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
    if (_error == null) {
      _diagnostics?.add(
        step: '切换学期 → $value',
        detail: '成功，当前学期 ${_schedule.semesterName ?? '未知'}',
      );
    }
  }

  Future<void> logout() async {
    if (_running) return;
    _error = null;
    await _account.logout();
    notifyListeners();
  }
}
