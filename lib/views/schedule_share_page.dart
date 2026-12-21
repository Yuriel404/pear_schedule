import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../app/app_typography.dart';
import '../app/course_color_shading.dart';
import '../app/runtime_support.dart';
import '../data/schedule_data.dart';
import '../models/room.dart';
import '../models/schedule_snapshot.dart';
import '../repositories/account_repository.dart';
import '../services/ble_transfer_service.dart';
import '../services/peer_schedule_service.dart';
import '../services/room_service.dart';
import '../services/share_service_base.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';
import '../widgets/common_free_grid.dart';

/// 房间操作中的忙碌状态。按钮据此只在自己的动作上显示进度。
enum _RoomAction { create, join, refresh, upload, leave, kick }

/// 课表协作：几个人一起找共同空闲。
///
/// 主路径是房间：发起人建一个 8 位数字房间号和 4 位访问密码，其他人输入后
/// 加入，各自上传只含时间槽的课表快照，任何成员拉到全量后在本地算交集。
/// 旧的课表码与蓝牙直传收进「其他方式」，没有网络时仍然可用。
class ScheduleSharePage extends StatefulWidget {
  const ScheduleSharePage({super.key});

  @override
  State<ScheduleSharePage> createState() => _ScheduleSharePageState();
}

class _ScheduleSharePageState extends State<ScheduleSharePage> {
  late final PeerScheduleService _service = PeerScheduleService(
    accountKeyProvider: () => AppScope.of(context).account.lastLoginStudentId,
  );
  late final RoomService _rooms = RoomService(
    accountKeyProvider: () => AppScope.of(context).account.lastLoginStudentId,
  );
  final BleTransferService _ble = BleTransferService();

  AccountRepository? _account;
  String? _accountScope;

  List<ScheduleSnapshot> _peers = const [];
  final Set<String> _includedPeerIds = {};
  final Set<String> _includedRoomMemberIds = {};

  List<RoomSession> _sessions = const [];
  Map<String, RoomInfo> _roomCaches = const {};
  String? _activeCode;
  final Set<String> _expiredRoomCodes = {};
  _RoomAction? _roomAction;
  String _roomMessage = '';
  DateTime? _lastSyncAt;
  Timer? _expiryTimer;

  /// 本机最多保留的房间数；超出时优先丢弃最久未使用的房间。
  static const int _maxSavedRooms = 8;

  RoomSession? get _session {
    final code = _activeCode;
    if (code == null) return null;
    for (final session in _sessions) {
      if (session.code == code) return session;
    }
    return null;
  }

  RoomInfo? get _room => _activeCode == null ? null : _roomCaches[_activeCode];

  RoomSession? _sessionByCode(String code) {
    for (final session in _sessions) {
      if (session.code == code) return session;
    }
    return null;
  }

  bool _isRoomExpired(RoomSession session, RoomInfo? room) =>
      session.isExpired ||
      (room?.isExpired ?? false) ||
      _expiredRoomCodes.contains(session.code);

  bool _isSessionExpired(RoomSession session) =>
      _isRoomExpired(session, _roomCaches[session.code]);

  int _week = 1;
  int _initialWeek = 1;
  bool _ready = false;
  bool _busy = false;
  bool _selectionInitialized = false;
  bool _includeWeekends = true;
  int _minimumSlotMinutes = 0;

  /// null = 还没问过；true/false = 用户点过「授权蓝牙」后的结果。
  bool? _bleReady;
  bool _bleBusy = false;
  String _bleStatus = '';
  String _myCode = '';
  StreamSubscription<String>? _receiveSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = AppScope.of(context).account;
    if (!identical(account, _account)) {
      _account?.removeListener(_handleAccountChanged);
      _account = account;
      _accountScope = account.lastLoginStudentId;
      account.addListener(_handleAccountChanged);
    }
    if (_ready) return;
    _ready = true;
    final week = AppScope.of(context).schedule.selectedWeek;
    _week = week < 1 ? 1 : week;
    _initialWeek = _week;
    _receiveSub = _ble.onReceived.listen((code) {
      unawaited(_handleReceived(code));
    });
    unawaited(_loadPeers());
    unawaited(_restoreRooms());
    if (!AppScope.of(context).settings.collaborationNoticeDismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_showExperimentalNotice());
      });
    }
  }

  Future<void> _showExperimentalNotice() async {
    final settings = AppScope.of(context).settings;
    var dontShowAgain = false;
    await showAppDialog<void>(
      context: context,
      icon: Icons.science_outlined,
      iconColor: AppColors.accentDeep(context),
      title: '课表协作（实验性）',
      content: StatefulBuilder(
        builder: (context, setLocal) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '房间快照存于服务器，到期或解散后自动删除。共同空闲在本机计算，'
              '功能仍在早期，结果可能不准确。',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.65,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              value: dontShowAgain,
              onChanged: (value) =>
                  setLocal(() => dontShowAgain = value ?? false),
              title: Text(
                '不再提示',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textPrimary(context),
                ),
              ),
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction(
          label: '知道了',
          variant: AppDialogActionVariant.primary,
          autofocus: true,
          onPressed: () {
            if (dontShowAgain) {
              unawaited(settings.setCollaborationNoticeDismissed(true));
            }
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }

  @override
  void dispose() {
    _account?.removeListener(_handleAccountChanged);
    _expiryTimer?.cancel();
    unawaited(_receiveSub?.cancel());
    unawaited(_ble.stopReceiving());
    unawaited(_ble.dispose());
    _rooms.dispose();
    super.dispose();
  }

  /// 切换账号后协作数据必须整页换到新学号的那一份：房间身份、缓存房间和
  /// 本机导入的同学课表都属于旧账号，不能继续显示，更不能把新课表传进旧房间。
  void _handleAccountChanged() {
    final next = _account?.lastLoginStudentId;
    if (next == _accountScope) return;
    _accountScope = next;
    if (!mounted) return;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    setState(() {
      _peers = const [];
      _sessions = const [];
      _roomCaches = const {};
      _activeCode = null;
      _expiredRoomCodes.clear();
      _roomMessage = '';
      _roomAction = null;
      _busy = false;
      _lastSyncAt = null;
      _selectionInitialized = false;
      _includedPeerIds.clear();
      _includedRoomMemberIds.clear();
    });
    unawaited(_loadPeers());
    unawaited(_restoreRooms());
  }

  Future<void> _loadPeers() async {
    final scope = _accountScope;
    final peers = await _service.loadAll();
    if (!mounted || scope != _accountScope) return;
    setState(() {
      _peers = peers;
      if (!_selectionInitialized) {
        _includedPeerIds.addAll(peers.map((peer) => peer.id));
        _selectionInitialized = true;
      } else {
        final available = peers.map((peer) => peer.id).toSet();
        _includedPeerIds.removeWhere((id) => !available.contains(id));
      }
    });
  }

  void _toast(String message) => AppToast.show(context, message);

  void _syncExpiryTimer(RoomInfo? room) {
    _expiryTimer?.cancel();
    final code = _activeCode;
    if (room == null || room.expiresAt <= 0 || code == null) return;
    final remaining = room.expiresAtTime!.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    _expiryTimer = Timer(remaining + const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() => _expiredRoomCodes.add(code));
    });
  }

  // ---------------------------------------------------------------- 房间

  Iterable<String> _roomMemberIdsFor(
    RoomSession? session,
    RoomInfo? room,
  ) sync* {
    if (session == null || room == null) return;
    for (final member in room.members) {
      if (member.id != session.memberId) yield member.id;
    }
  }

  List<RoomSession> _withSessionFirst(RoomSession session) {
    return <RoomSession>[
      session,
      for (final item in _sessions)
        if (item.code != session.code) item,
    ].take(_maxSavedRooms).toList(growable: false);
  }

  Map<String, RoomInfo> _cachesForSessions(
    List<RoomSession> sessions, {
    String? dropCode,
  }) {
    final codes = {for (final session in sessions) session.code};
    return {
      for (final entry in _roomCaches.entries)
        if (entry.key != dropCode && codes.contains(entry.key))
          entry.key: entry.value,
    };
  }

  Future<void> _persistRooms() {
    return _rooms.saveRooms(
      RoomCollection(
        sessions: List.unmodifiable(_sessions),
        rooms: Map.unmodifiable(_roomCaches),
        activeCode: _activeCode,
      ),
    );
  }

  Future<void> _restoreRooms() async {
    final scope = _accountScope;
    final collection = await _rooms.loadRooms();
    if (!mounted || scope != _accountScope) return;
    final sessions = List<RoomSession>.of(collection.sessions);
    final activeCode = collection.activeCode;
    RoomSession? active;
    for (final session in sessions) {
      if (session.code == activeCode) {
        active = session;
        break;
      }
    }
    final cached = activeCode == null ? null : collection.rooms[activeCode];
    setState(() {
      _sessions = sessions;
      _roomCaches = Map<String, RoomInfo>.of(collection.rooms);
      _activeCode = activeCode;
      _expiredRoomCodes.clear();
      _roomMessage = '';
      _lastSyncAt = null;
      _includedRoomMemberIds
        ..clear()
        ..addAll(_roomMemberIdsFor(active, cached));
    });
    _syncExpiryTimer(cached);
    if (active != null && !_isRoomExpired(active, cached)) {
      await _refreshRoom(silent: true);
    }
  }

  Future<void> _switchRoom(String code) async {
    if (_roomAction != null || _activeCode == code) return;
    final session = _sessionByCode(code);
    if (session == null) return;
    final cached = _roomCaches[code];
    _expiryTimer?.cancel();
    _expiryTimer = null;
    setState(() {
      _activeCode = code;
      _roomMessage = '';
      _lastSyncAt = null;
      _includedRoomMemberIds
        ..clear()
        ..addAll(_roomMemberIdsFor(session, cached));
    });
    _syncExpiryTimer(cached);
    await _persistRooms();
    if (!_isRoomExpired(session, cached)) {
      await _refreshRoom(silent: true);
    }
  }

  ScheduleSnapshot? _buildMine() {
    final courses = AppScope.of(context).schedule.scheduleCourses;
    if (courses.isEmpty) return null;
    final owner = AppScope.of(context).schedule.studentName ?? '我';
    return PeerScheduleService.buildFromCourses(courses: courses, owner: owner);
  }

  Future<void> _createRoom() async {
    if (!_rooms.isAvailable) {
      _toast('分享服务未配置，请稍后再创建房间');
      return;
    }
    final mine = _buildMine();
    if (mine == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    final input = await showAppDialogBuilder<_CreateRoomInput>(
      context: context,
      builder: (dialogContext) => _CreateRoomDialog(
        onCancel: () => Navigator.of(dialogContext).pop(),
        onCreate: (value) => Navigator.of(dialogContext).pop(value),
      ),
    );
    if (input == null || !mounted) return;
    setState(() {
      _roomAction = _RoomAction.create;
      _roomMessage = '';
    });
    try {
      final session = await _rooms.create(
        nickname: mine.displayOwner == '同学' ? '我' : mine.displayOwner,
        snapshot: mine,
        pin: input.pin,
        ttlMinutes: input.ttlMinutes,
      );
      if (!mounted) return;
      final nextSessions = _withSessionFirst(session);
      final nextCaches = _cachesForSessions(
        nextSessions,
        dropCode: session.code,
      );
      setState(() {
        _sessions = nextSessions;
        _roomCaches = nextCaches;
        _activeCode = session.code;
        _expiredRoomCodes.remove(session.code);
        _roomMessage = '';
        _lastSyncAt = null;
        _includedRoomMemberIds.clear();
      });
      await _persistRooms();
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      if (mounted) setState(() => _roomAction = null);
    }
  }

  Future<void> _joinRoom() async {
    if (!_rooms.isAvailable) {
      _toast('分享服务未配置，请稍后再加入房间');
      return;
    }
    final mine = _buildMine();
    if (mine == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    final input = await showAppDialogBuilder<_JoinRoomInput>(
      context: context,
      builder: (dialogContext) => _JoinRoomDialog(
        initialNickname: mine.displayOwner == '同学' ? '我' : mine.displayOwner,
        onCancel: () => Navigator.of(dialogContext).pop(),
        onJoin: (value) => Navigator.of(dialogContext).pop(value),
      ),
    );
    if (input == null || !mounted) return;
    // 已经保存在本机的房间直接切换过去，不再重复加入占用第二个成员席位。
    if (_sessionByCode(input.code) != null) {
      final alreadyActive = _activeCode == input.code;
      await _switchRoom(input.code);
      if (mounted) {
        _toast(alreadyActive ? '已经在该房间中' : '已切换到该房间');
      }
      return;
    }
    setState(() {
      _roomAction = _RoomAction.join;
      _roomMessage = '';
    });
    try {
      final session = await _rooms.join(
        code: input.code,
        nickname: input.nickname,
        snapshot: mine,
        pin: input.pin,
      );
      if (!mounted) return;
      final nextSessions = _withSessionFirst(session);
      final nextCaches = _cachesForSessions(
        nextSessions,
        dropCode: session.code,
      );
      setState(() {
        _sessions = nextSessions;
        _roomCaches = nextCaches;
        _activeCode = session.code;
        _expiredRoomCodes.remove(session.code);
        _roomMessage = '';
        _lastSyncAt = null;
        _includedRoomMemberIds.clear();
      });
      await _persistRooms();
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      if (mounted) setState(() => _roomAction = null);
    }
  }

  Future<void> _refreshRoom({bool silent = false}) async {
    final session = _session;
    if (session == null) return;
    final code = session.code;
    if (!silent && mounted) setState(() => _roomAction = _RoomAction.refresh);
    try {
      final room = await _rooms.fetch(
        session.code,
        memberId: session.memberId,
        token: session.token,
      );
      if (!mounted) return;
      if (_sessionByCode(code) == null) return;
      final nextCaches = Map<String, RoomInfo>.of(_roomCaches)..[code] = room;
      setState(() {
        _roomCaches = nextCaches;
        _expiredRoomCodes.remove(code);
        if (_activeCode == code) {
          _roomMessage = '';
          _lastSyncAt = DateTime.now();
          _includedRoomMemberIds.addAll(
            room.members
                .where((member) => member.id != session.memberId)
                .map((member) => member.id),
          );
        }
      });
      if (_activeCode == code) _syncExpiryTimer(room);
      await _persistRooms();
    } on ShareCodeException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'room_not_found') {
          _expiredRoomCodes.add(code);
          if (_activeCode == code) _roomMessage = '';
        } else if (_activeCode == code) {
          _roomMessage = error.message;
        }
      });
    } finally {
      if (mounted && !silent) setState(() => _roomAction = null);
    }
  }

  /// 把本机课表重新上传到房间：本机改了课或备注后，别人需要刷新才能看到。
  Future<void> _uploadMine() async {
    final session = _session;
    final mine = _buildMine();
    if (session == null || mine == null) return;
    final code = session.code;
    setState(() {
      _roomAction = _RoomAction.upload;
      _roomMessage = '';
    });
    try {
      final room = await _rooms.updateSnapshot(
        session: session,
        snapshot: mine,
      );
      if (!mounted || _sessionByCode(code) == null) return;
      setState(() {
        _roomCaches = {..._roomCaches, code: room};
        _expiredRoomCodes.remove(code);
        if (_activeCode == code) _lastSyncAt = DateTime.now();
      });
      if (_activeCode == code) _syncExpiryTimer(room);
      await _persistRooms();
      if (mounted && _activeCode == code) _toast('已更新我的课表');
    } on ShareCodeException catch (error) {
      if (mounted && _activeCode == code) {
        setState(() => _roomMessage = error.message);
      }
    } finally {
      if (mounted) setState(() => _roomAction = null);
    }
  }

  Future<void> _leaveRoom() async {
    final session = _session;
    if (session == null) return;
    final code = session.code;
    final room = _room;
    final expired = _isRoomExpired(session, room);
    final isOwner = room?.ownerId == session.memberId;
    final confirmed = await showAppDialog<bool>(
      context: context,
      icon: Icons.logout_rounded,
      iconColor: AppColors.danger(context),
      title: isOwner && !expired ? '解散房间' : '退出房间',
      content: Text(
        expired
            ? '本机保存的房间内容会被清除。'
            : isOwner
            ? '房间会被解散，其他成员的课表快照一并删除。'
            : '退出后你会从成员列表消失，对方的共同空闲会重新计算。',
      ),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: isOwner && !expired ? '解散' : '退出',
          variant: AppDialogActionVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (confirmed != true) return;
    setState(() => _roomAction = _RoomAction.leave);
    String? failure;
    try {
      if (!expired) {
        if (isOwner) {
          await _rooms.dissolve(session);
        } else {
          await _rooms.leave(session);
        }
      }
    } on ShareCodeException catch (error) {
      failure = error.message;
    }
    if (!mounted) return;
    final remaining = [
      for (final item in _sessions)
        if (item.code != code) item,
    ];
    final nextSession = remaining.isEmpty ? null : remaining.first;
    final nextCaches = Map<String, RoomInfo>.of(_roomCaches)..remove(code);
    final nextCached = nextSession == null
        ? null
        : nextCaches[nextSession.code];
    _expiryTimer?.cancel();
    _expiryTimer = null;
    setState(() {
      _sessions = remaining;
      _roomCaches = nextCaches;
      _activeCode = nextSession?.code;
      _expiredRoomCodes.remove(code);
      _roomMessage = '';
      _roomAction = null;
      _lastSyncAt = null;
      _includedRoomMemberIds
        ..clear()
        ..addAll(_roomMemberIdsFor(nextSession, nextCached));
    });
    _syncExpiryTimer(nextCached);
    await _persistRooms();
    if (failure != null) _toast(failure);
    if (nextSession != null && !_isRoomExpired(nextSession, nextCached)) {
      await _refreshRoom(silent: true);
    }
  }

  /// 移除当前已过期的房间；还有其它房间时切到下一个，再打开新建房间弹窗。
  Future<void> _replaceExpiredRoom() async {
    if (_roomAction != null) return;
    final code = _activeCode;
    if (code == null) {
      await _createRoom();
      return;
    }
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final remaining = [
      for (final item in _sessions)
        if (item.code != code) item,
    ];
    final nextSession = remaining.isEmpty ? null : remaining.first;
    final nextCaches = Map<String, RoomInfo>.of(_roomCaches)..remove(code);
    final nextCached = nextSession == null
        ? null
        : nextCaches[nextSession.code];
    if (!mounted) return;
    setState(() {
      _sessions = remaining;
      _roomCaches = nextCaches;
      _activeCode = nextSession?.code;
      _expiredRoomCodes.remove(code);
      _roomMessage = '';
      _lastSyncAt = null;
      _includedRoomMemberIds
        ..clear()
        ..addAll(_roomMemberIdsFor(nextSession, nextCached));
    });
    _syncExpiryTimer(nextCached);
    await _persistRooms();
    await _createRoom();
  }

  Future<void> _kickMember(RoomMember member) async {
    final session = _session;
    if (session == null || _roomAction != null) return;
    final confirmed = await showAppDialog<bool>(
      context: context,
      icon: Icons.person_remove_outlined,
      iconColor: AppColors.danger(context),
      title: '移除 ${member.nickname}？',
      content: const Text('对方的课表快照会从房间里删除，之后可以用房间号重新加入。'),
      actions: [
        AppDialogAction(
          label: '取消',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppDialogAction(
          label: '移除',
          variant: AppDialogActionVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _roomAction = _RoomAction.kick);
    try {
      await _rooms.kick(session, member.id);
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) _toast(error.message);
    } finally {
      if (mounted) setState(() => _roomAction = null);
    }
  }

  Future<void> _copyRoomCode() async {
    final session = _session;
    if (session == null) return;
    await Clipboard.setData(ClipboardData(text: session.code));
    if (!mounted) return;
    _toast('房间号已复制');
  }

  void _setAllOthersSelected(bool selected) {
    final session = _session;
    final room = _room;
    setState(() {
      if (room != null && session != null) {
        final ids = room.members
            .where((member) => member.id != session.memberId)
            .map((member) => member.id);
        if (selected) {
          _includedRoomMemberIds.addAll(ids);
        } else {
          _includedRoomMemberIds.removeAll(ids);
        }
      }
      if (selected) {
        _includedPeerIds.addAll(_peers.map((peer) => peer.id));
      } else {
        _includedPeerIds.clear();
      }
    });
  }

  // ------------------------------------------------------------ 文本码

  Future<void> _showMyCode() async {
    final schedule = AppScope.of(context).schedule;
    final courses = schedule.scheduleCourses;
    if (courses.isEmpty) {
      _toast('还没有课表，先同步一次');
      return;
    }
    final snapshot = PeerScheduleService.buildFromCourses(
      courses: courses,
      owner: schedule.studentName ?? '我',
    );
    final code = snapshot.encode();
    await showAppDialog<void>(
      context: context,
      icon: Icons.qr_code_2_rounded,
      title: '我的课表码',
      barrierDismissible: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${snapshot.courses.length} 门课',
            style: AppType.caption.copyWith(
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                code,
                style: const TextStyle(fontSize: 11, height: 1.45),
              ),
            ),
          ),
        ],
      ),
      actions: [
        AppDialogAction(
          label: '关闭',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppDialogAction(
          label: '复制课表码',
          variant: AppDialogActionVariant.primary,
          onPressed: () {
            unawaited(Clipboard.setData(ClipboardData(text: code)));
            Navigator.of(context).pop();
            _toast('课表码已复制');
          },
        ),
      ],
    );
  }

  Future<void> _importCode() async {
    final snapshot = await showAppDialogBuilder<ScheduleSnapshot>(
      context: context,
      builder: (dialogContext) => _ImportCodeDialog(
        onCancel: () => Navigator.of(dialogContext).pop(),
        onImport: (value) => Navigator.of(dialogContext).pop(value),
      ),
    );
    if (snapshot == null || !mounted) return;
    setState(() => _busy = true);
    final peers = await _service.add(snapshot);
    if (!mounted) return;
    setState(() {
      _peers = peers;
      _includedPeerIds.add(snapshot.id);
      _busy = false;
    });
    _toast('已导入 ${snapshot.displayOwner} 的课表');
  }

  // -------------------------------------------------------------- 蓝牙

  Future<void> _authorizeBluetooth() async {
    setState(() {
      _bleBusy = true;
      _bleStatus = '正在申请蓝牙权限…';
    });
    final ok = await _ble.ensurePermissions();
    if (!mounted) return;
    setState(() {
      _bleBusy = false;
      _bleReady = ok;
      _bleStatus = ok ? '' : '未获得蓝牙权限';
    });
  }

  Future<void> _handleReceived(String code) async {
    final snapshot = ScheduleSnapshot.decode(code);
    if (snapshot == null) return;
    final peers = await _service.add(snapshot);
    if (!mounted) return;
    setState(() {
      _peers = peers;
      _includedPeerIds.add(snapshot.id);
      _bleStatus = '已收到 ${snapshot.displayOwner} 的课表';
    });
    await _ble.stopReceiving();
  }

  Future<void> _startReceiving() async {
    setState(() {
      _bleBusy = true;
      _bleStatus = '正在开启接收…';
    });
    try {
      await _ble.startReceiving();
      if (!mounted) return;
      setState(() {
        _bleBusy = false;
        _myCode = _ble.code;
        _bleStatus = '';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _bleBusy = false;
        _bleStatus = '开启接收失败';
      });
    }
  }

  Future<void> _copyBleCode() async {
    if (_myCode.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _myCode));
    if (!mounted) return;
    _toast('本机标识已复制');
  }

  Future<void> _scanAndSend() async {
    final snapshot = _buildMine();
    if (snapshot == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    setState(() {
      _bleBusy = true;
      _bleStatus = '正在扫描接收端…';
    });
    final receivers = await _ble.scanReceivers();
    if (!mounted) return;
    setState(() => _bleBusy = false);
    if (receivers.isEmpty) {
      setState(() => _bleStatus = '附近没有接收中的设备');
      return;
    }
    final chosen = await showDialog<BleReceiver>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择接收方'),
        children: [
          for (final receiver in receivers)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(receiver),
              child: Text(receiver.label, style: const TextStyle(fontSize: 15)),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _bleBusy = true;
      _bleStatus = '正在发送到 ${chosen.label}…';
    });
    final ok = await _ble.sendTo(chosen, snapshot.encode());
    if (!mounted) return;
    setState(() {
      _bleBusy = false;
      _bleStatus = ok ? '已发送到 ${chosen.label}' : '发送失败，对方已离开';
    });
  }

  // -------------------------------------------------------------- 计算

  List<FreeSlot> _filterSlots(List<FreeSlot> slots) {
    return [
      for (final slot in slots)
        if ((_includeWeekends || slot.dayIndex < 5) &&
            _slotMinutes(slot) >= _minimumSlotMinutes)
          slot,
    ];
  }

  int _slotMinutes(FreeSlot slot) {
    final start = _minutesOf(scheduleTimes[slot.startSection]);
    final end = _minutesOf(scheduleEndTimes[slot.endSection]);
    if (start == null || end == null || end <= start) {
      return slot.sectionCount * 50;
    }
    return end - start;
  }

  static int? _minutesOf(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    return hour * 60 + minute;
  }

  String _formatDuration(int minutes) {
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    if (hours == 0) return '$rest 分钟';
    if (rest == 0) return '$hours 小时';
    return '$hours 小时 $rest 分';
  }

  String _sectionLabel(FreeSlot slot) {
    return slot.sectionCount == 1
        ? '第 ${slot.startSection + 1} 节'
        : '第 ${slot.startSection + 1}-${slot.endSection + 1} 节';
  }

  String _slotLabel(FreeSlot slot, {bool includeTime = true}) {
    final day = scheduleDays[slot.dayIndex];
    final section = _sectionLabel(slot);
    if (!includeTime) return '$day $section';
    final start = scheduleTimes[slot.startSection];
    final end = scheduleEndTimes[slot.endSection];
    return '$day $section $start-$end';
  }

  FreeSlot? _bestSlot(List<FreeSlot> slots) {
    if (slots.isEmpty) return null;
    return slots.reduce((left, right) {
      final byDuration = _slotMinutes(right).compareTo(_slotMinutes(left));
      if (byDuration != 0) return byDuration > 0 ? right : left;
      if (left.dayIndex != right.dayIndex) {
        return right.dayIndex < left.dayIndex ? right : left;
      }
      return right.startSection < left.startSection ? right : left;
    });
  }

  String _resultSummary(
    int week,
    List<ScheduleSnapshot> participants,
    List<FreeSlot> slots,
  ) {
    final names = participants.map((item) => item.displayOwner).toList();
    final lines = <String>[
      '第 $week 周课表协作结果',
      '参与：${names.join('、')}',
      if (slots.isEmpty)
        '没有符合筛选条件的共同空闲'
      else
        for (final slot in slots.take(12))
          '- ${_slotLabel(slot)}（${_formatDuration(_slotMinutes(slot))}）',
      if (slots.length > 12) '还有 ${slots.length - 12} 段',
      '',
      '由梨课程「课表协作」生成',
    ];
    return lines.join('\n');
  }

  Future<void> _shareResult(
    int week,
    List<ScheduleSnapshot> participants,
    List<FreeSlot> slots,
  ) async {
    await SharePlus.instance.share(
      ShareParams(text: _resultSummary(week, participants, slots)),
    );
  }

  // ---------------------------------------------------------------- 页面

  @override
  Widget build(BuildContext context) {
    final schedule = AppScope.of(context).schedule;
    final courses = schedule.scheduleCourses;
    final hasSchedule = courses.isNotEmpty;
    final mine = PeerScheduleService.buildFromCourses(
      courses: courses,
      owner: '我',
    );
    var maxWeek = 1;
    for (final course in courses) {
      for (final courseWeek in course.activeWeeks) {
        if (courseWeek > maxWeek) maxWeek = courseWeek;
      }
    }
    final week = _week.clamp(1, maxWeek);

    final session = _session;
    final room = _room;
    final roomOthers = [
      if (room != null && session != null)
        for (final member in room.members)
          if (member.id != session.memberId) member,
    ];
    final roomOtherSnapshots = [
      for (final member in roomOthers)
        if (_includedRoomMemberIds.contains(member.id)) member.snapshot,
    ];
    final includedPeers = [
      for (final peer in _peers)
        if (_includedPeerIds.contains(peer.id)) peer,
    ];
    final participants = [mine, ...roomOtherSnapshots, ...includedPeers];
    final slots = _filterSlots(
      computeCommonFreeSlots(snapshots: participants, week: week),
    );
    final hasSelectableOthers = roomOthers.isNotEmpty || _peers.isNotEmpty;

    final roomCard = _buildRoomCard(context, hasSchedule: hasSchedule);
    final participantsCard = _buildParticipantsCard(
      context,
      myCourseCount: courses.length,
    );
    final resultsCard = _buildResultsCard(
      context,
      week: week,
      maxWeek: maxWeek,
      participants: participants,
      slots: slots,
      hasSelectableOthers: hasSelectableOthers,
      onSelectAll: () => _setAllOthersSelected(true),
    );
    final otherWays = _buildOtherWays(context, hasSchedule: hasSchedule);

    return Scaffold(
      appBar: AppBar(title: const Text('课表协作')),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 960;
            final horizontal = wide ? AppSpacing.xxl : AppSpacing.lg;
            final listView = wide
                ? SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      horizontal,
                      AppSpacing.sm,
                      horizontal,
                      AppSpacing.xxxl,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              roomCard,
                              const SizedBox(height: AppSpacing.md),
                              participantsCard,
                              const SizedBox(height: AppSpacing.md),
                              otherWays,
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xl),
                        Expanded(flex: 6, child: resultsCard),
                      ],
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      horizontal,
                      AppSpacing.sm,
                      horizontal,
                      AppSpacing.xxxl,
                    ),
                    children: [
                      roomCard,
                      const SizedBox(height: AppSpacing.md),
                      participantsCard,
                      const SizedBox(height: AppSpacing.md),
                      resultsCard,
                      const SizedBox(height: AppSpacing.md),
                      otherWays,
                    ],
                  );
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1160 : 720),
                child: listView,
              ),
            );
          },
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 房间 UI

  Widget _buildRoomCard(BuildContext context, {required bool hasSchedule}) {
    final session = _session;
    if (session == null) {
      final creating = _roomAction == _RoomAction.create;
      final joining = _roomAction == _RoomAction.join;
      final disabled = _roomAction != null || !hasSchedule;
      return AppSectionCard(
        title: '一起找时间',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!hasSchedule) ...[
              _StatusBanner(
                icon: Icons.event_busy_outlined,
                message: '还没有课表，先同步一次',
                color: AppColors.warning(context),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('share-room-create'),
                    onPressed: disabled ? null : () => unawaited(_createRoom()),
                    icon: creating
                        ? const _ButtonSpinner()
                        : const Icon(Icons.add_rounded, size: 18),
                    label: Text(creating ? '创建中…' : '创建房间'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm + AppSpacing.xxs),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('share-room-join'),
                    onPressed: disabled ? null : () => unawaited(_joinRoom()),
                    icon: joining
                        ? const _ButtonSpinner()
                        : const Icon(Icons.login_rounded, size: 18),
                    label: Text(joining ? '加入中…' : '加入房间'),
                  ),
                ),
              ],
            ),
            if (_roomMessage.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _StatusBanner(
                icon: Icons.error_outline_rounded,
                message: _roomMessage,
                color: AppColors.danger(context),
              ),
            ],
          ],
        ),
      );
    }

    final room = _room;
    final expired = _isRoomExpired(session, room);
    final owner = room?.ownerId == session.memberId;
    final refreshing =
        _roomAction == _RoomAction.refresh ||
        _roomAction == _RoomAction.create ||
        _roomAction == _RoomAction.join;
    final statusLabel = expired
        ? '已过期'
        : room == null
        ? '待同步'
        : '进行中';
    final statusColor = expired
        ? AppColors.warning(context)
        : room == null
        ? AppColors.textSecondary(context)
        : AppColors.success(context);

    return AppSectionCard(
      title: '房间',
      trailing: _StatusChip(label: statusLabel, color: statusColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sessions.length > 1) ...[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final item in _sessions)
                  ChoiceChip(
                    key: ValueKey('share-room-switch-${item.code}'),
                    label: Text(_displayRoomCode(item.code)),
                    selected: item.code == session.code,
                    avatar: _isSessionExpired(item)
                        ? const Icon(Icons.history_rounded, size: 16)
                        : null,
                    onSelected: _roomAction == null
                        ? (_) => unawaited(_switchRoom(item.code))
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          _RoomCodeTiles(code: session.code, enabled: !expired),
          if (session.pin.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '访问密码',
                  style: AppType.caption.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SelectableText(
                  session.pin,
                  style: AppType.number.copyWith(
                    fontSize: 20,
                    letterSpacing: 4,
                    color: expired
                        ? AppColors.textSecondary(context)
                        : AppColors.accentDeep(context),
                  ),
                ),
              ],
            ),
          ],
          if (room != null) ...[
            const SizedBox(height: AppSpacing.md),
            _roomMeta(context, room: room, expired: expired),
          ],
          if (expired) ...[
            const SizedBox(height: AppSpacing.md),
            _StatusBanner(
              icon: Icons.history_rounded,
              message: '已过期，显示上次同步的内容',
              color: AppColors.warning(context),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (expired) ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('share-new-room'),
                    onPressed: _roomAction == null
                        ? () => unawaited(_replaceExpiredRoom())
                        : null,
                    icon: _roomAction == _RoomAction.create
                        ? const _ButtonSpinner()
                        : const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      _roomAction == _RoomAction.create ? '创建中…' : '新建房间',
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('share-room-join'),
                    onPressed: _roomAction == null
                        ? () => unawaited(_joinRoom())
                        : null,
                    icon: _roomAction == _RoomAction.join
                        ? const _ButtonSpinner()
                        : const Icon(Icons.login_rounded, size: 18),
                    label: Text(
                      _roomAction == _RoomAction.join ? '加入中…' : '加入房间',
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('share-room-copy'),
                    onPressed: _roomAction == null
                        ? () => unawaited(_copyRoomCode())
                        : null,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('复制房间号'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                OutlinedButton.icon(
                  key: const ValueKey('share-room-refresh'),
                  onPressed: _roomAction == null
                      ? () => unawaited(_refreshRoom())
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: refreshing
                      ? const _ButtonSpinner()
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('刷新'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('share-room-upload'),
              onPressed: _roomAction == null
                  ? () => unawaited(_uploadMine())
                  : null,
              icon: _roomAction == _RoomAction.upload
                  ? const _ButtonSpinner()
                  : const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text(
                _roomAction == _RoomAction.upload ? '正在更新…' : '更新我的课表',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('share-room-create'),
                    onPressed: _roomAction == null
                        ? () => unawaited(_createRoom())
                        : null,
                    icon: _roomAction == _RoomAction.create
                        ? const _ButtonSpinner()
                        : const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      _roomAction == _RoomAction.create ? '创建中…' : '新建房间',
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('share-room-join'),
                    onPressed: _roomAction == null
                        ? () => unawaited(_joinRoom())
                        : null,
                    icon: _roomAction == _RoomAction.join
                        ? const _ButtonSpinner()
                        : const Icon(Icons.login_rounded, size: 18),
                    label: Text(
                      _roomAction == _RoomAction.join ? '加入中…' : '加入房间',
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_roomMessage.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _StatusBanner(
              icon: Icons.error_outline_rounded,
              message: _roomMessage,
              color: AppColors.danger(context),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          TextButton.icon(
            key: const ValueKey('share-room-leave'),
            onPressed: _roomAction == null
                ? () => unawaited(_leaveRoom())
                : null,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.danger(context),
            ),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: Text(owner && !expired ? '解散房间' : '退出房间'),
          ),
        ],
      ),
    );
  }

  Widget _roomMeta(
    BuildContext context, {
    required RoomInfo room,
    required bool expired,
  }) {
    final items = <Widget>[
      _MetaItem(
        icon: Icons.people_alt_outlined,
        label: '${room.members.length} 人',
      ),
      if (_expiryLabel(room, expired).isNotEmpty)
        _MetaItem(
          icon: Icons.schedule_rounded,
          label: _expiryLabel(room, expired),
        ),
      if (_lastSyncAt != null)
        _MetaItem(
          icon: Icons.sync_rounded,
          label: '同步于 ${_clock(_lastSyncAt!)}',
        ),
    ];
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: items,
    );
  }

  String _clock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  String _displayRoomCode(String code) =>
      code.length == 8 ? '${code.substring(0, 4)} ${code.substring(4)}' : code;

  String _expiryLabel(RoomInfo room, bool expired) {
    final target = room.expiresAtTime;
    if (target == null) return expired ? '' : '永久有效';
    final now = DateTime.now();
    final sameDay =
        target.year == now.year &&
        target.month == now.month &&
        target.day == now.day;
    final when =
        '${sameDay ? '' : '${target.month}月${target.day}日 '}'
        '${_clock(target)}';
    return expired ? '$when 已失效' : '$when 失效';
  }

  // ---------------------------------------------------------- 参与成员

  Widget _buildParticipantsCard(
    BuildContext context, {
    required int myCourseCount,
  }) {
    final session = _session;
    final room = _room;
    final roomOthers = room == null || session == null
        ? const <RoomMember>[]
        : [
            for (final member in room.members)
              if (member.id != session.memberId) member,
          ];
    final selectedCount =
        1 +
        roomOthers
            .where((member) => _includedRoomMemberIds.contains(member.id))
            .length +
        _peers.where((peer) => _includedPeerIds.contains(peer.id)).length;
    final selectableCount = roomOthers.length + _peers.length;
    final allSelected =
        selectableCount > 0 && selectedCount - 1 == selectableCount;
    final canKick = room?.ownerId == session?.memberId;

    return AppSectionCard(
      title: '参与成员',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selectableCount > 0)
            TextButton(
              key: const ValueKey('share-select-all'),
              onPressed: () => _setAllOthersSelected(!allSelected),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(allSelected ? '全部取消' : '全部选中'),
            ),
          if (selectableCount > 0) const SizedBox(width: AppSpacing.xs),
          Text(
            '$selectedCount 人',
            style: AppType.caption.copyWith(
              color: AppColors.textSecondary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ParticipantRow(
            title: '我',
            courseCount: myCourseCount,
            selected: true,
            toggleable: false,
            self: true,
          ),
          if (roomOthers.isNotEmpty) ...[
            if (_peers.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _GroupLabel(text: '房间成员'),
            ] else
              const SizedBox(height: AppSpacing.sm),
            for (final member in roomOthers)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _ParticipantRow(
                  key: ValueKey('share-room-member-${member.id}'),
                  title: member.nickname,
                  courseCount: member.snapshot.courses.length,
                  selected: _includedRoomMemberIds.contains(member.id),
                  toggleable: true,
                  badge: member.isOwner ? '房主' : null,
                  onChanged: (value) {
                    setState(() {
                      if (value) {
                        _includedRoomMemberIds.add(member.id);
                      } else {
                        _includedRoomMemberIds.remove(member.id);
                      }
                    });
                  },
                  trailing: canKick
                      ? IconButton(
                          key: ValueKey('share-room-kick-${member.id}'),
                          onPressed: _roomAction == null
                              ? () => unawaited(_kickMember(member))
                              : null,
                          tooltip: '移除 ${member.nickname}',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.person_remove_outlined,
                            size: 19,
                            color: AppColors.textSecondary(context),
                          ),
                        )
                      : null,
                ),
              ),
          ],
          if (_peers.isNotEmpty) ...[
            if (roomOthers.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              _GroupLabel(text: '本机导入'),
            ] else
              const SizedBox(height: AppSpacing.sm),
            for (final peer in _peers)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _ParticipantRow(
                  key: ValueKey('share-peer-${peer.id}'),
                  title: peer.displayOwner,
                  courseCount: peer.courses.length,
                  selected: _includedPeerIds.contains(peer.id),
                  toggleable: true,
                  badge: '本机',
                  onChanged: (value) {
                    setState(() {
                      if (value) {
                        _includedPeerIds.add(peer.id);
                      } else {
                        _includedPeerIds.remove(peer.id);
                      }
                    });
                  },
                  trailing: IconButton(
                    key: ValueKey('share-peer-remove-${peer.id}'),
                    onPressed: () async {
                      final peers = await _service.remove(peer.id);
                      if (!mounted) return;
                      setState(() {
                        _peers = peers;
                        _includedPeerIds.remove(peer.id);
                      });
                    },
                    tooltip: '移除 ${peer.displayOwner}',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------- 结果

  Widget _buildResultsCard(
    BuildContext context, {
    required int week,
    required int maxWeek,
    required List<ScheduleSnapshot> participants,
    required List<FreeSlot> slots,
    required bool hasSelectableOthers,
    required VoidCallback onSelectAll,
  }) {
    final waiting = participants.length < 2;
    final filtersChanged = _minimumSlotMinutes > 0 || !_includeWeekends;
    final best = _bestSlot(slots);
    final secondary = AppColors.textSecondary(context);

    return AppSectionCard(
      title: '共同空闲',
      trailing: waiting
          ? null
          : _WeekPager(
              week: week,
              maxWeek: maxWeek,
              onPrevious: week <= 1
                  ? null
                  : () => setState(() => _week = week - 1),
              onNext: week >= maxWeek
                  ? null
                  : () => setState(() => _week = week + 1),
            ),
      child: waiting
          ? AppEmptyState(
              variant: AppEmptyStateVariant.plain,
              icon: Icons.group_add_outlined,
              title: hasSelectableOthers ? '未选择其他成员' : '等待其他成员',
              actions: [
                if (hasSelectableOthers)
                  FilledButton.tonal(
                    key: const ValueKey('share-empty-select-all'),
                    onPressed: onSelectAll,
                    child: const Text('全选成员'),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildFilters(context, filtersChanged: filtersChanged),
                const SizedBox(height: AppSpacing.lg),
                _ResultHero(
                  best: best,
                  slotsCount: slots.length,
                  slotTitle: best == null
                      ? '没有符合条件的时段'
                      : _slotLabel(best, includeTime: false),
                  timeLabel: best == null
                      ? null
                      : '${scheduleTimes[best.startSection]}-'
                            '${scheduleEndTimes[best.endSection]}',
                  durationLabel: best == null
                      ? null
                      : _formatDuration(_slotMinutes(best)),
                  onShare: () =>
                      unawaited(_shareResult(week, participants, slots)),
                ),
                const SizedBox(height: AppSpacing.lg),
                CommonFreeGrid(
                  key: const ValueKey('share-free-grid'),
                  snapshots: participants,
                  week: week,
                  totalSections: scheduleTimes.length - 1,
                  includeWeekends: _includeWeekends,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (slots.isEmpty)
                  _NoSlotState(
                    week: week,
                    initialWeek: _initialWeek,
                    maxWeek: maxWeek,
                    filtersChanged: filtersChanged,
                    onResetFilters: _resetFilters,
                    onBackToInitialWeek: week == _initialWeek
                        ? null
                        : () => setState(() => _week = _initialWeek),
                    onNextWeek: week < maxWeek
                        ? () => setState(() => _week = week + 1)
                        : null,
                  )
                else ...[
                  Row(
                    children: [
                      Text(
                        '可选时段',
                        style: AppType.secondary.copyWith(
                          color: AppColors.textPrimary(context),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '共 ${slots.length} 段',
                        style: AppType.caption.copyWith(color: secondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ..._buildDaySections(context, slots, best),
                ],
              ],
            ),
    );
  }

  Widget _buildFilters(BuildContext context, {required bool filtersChanged}) {
    final secondary = AppColors.textSecondary(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '最短时长',
              style: AppType.caption.copyWith(
                color: secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (filtersChanged)
              TextButton(
                key: const ValueKey('share-filter-reset'),
                onPressed: _resetFilters,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('重置'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final option in const [
              (minutes: 0, label: '不限'),
              (minutes: 60, label: '1 小时'),
              (minutes: 120, label: '2 小时'),
              (minutes: 180, label: '3 小时'),
            ])
              ChoiceChip(
                key: ValueKey('share-duration-${option.minutes}'),
                label: Text(option.label),
                selected: _minimumSlotMinutes == option.minutes,
                onSelected: (_) =>
                    setState(() => _minimumSlotMinutes = option.minutes),
              ),
            FilterChip(
              key: const ValueKey('share-weekend-filter'),
              label: const Text('包含周末'),
              selected: _includeWeekends,
              onSelected: (value) => setState(() => _includeWeekends = value),
            ),
          ],
        ),
      ],
    );
  }

  void _resetFilters() {
    setState(() {
      _minimumSlotMinutes = 0;
      _includeWeekends = true;
    });
  }

  List<Widget> _buildDaySections(
    BuildContext context,
    List<FreeSlot> slots,
    FreeSlot? best,
  ) {
    final grouped = _groupSlotsByDay(slots);
    final secondary = AppColors.textSecondary(context);
    final widgets = <Widget>[];
    var index = 0;
    for (final entry in grouped.entries) {
      if (index > 0) {
        widgets.add(
          Divider(
            height: AppSpacing.xl,
            color: AppColors.divider(context).withValues(alpha: 0.6),
          ),
        );
      }
      final daySlots = entry.value;
      widgets.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 48,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      scheduleDays[entry.key],
                      style: AppType.bodyDense.copyWith(
                        color: AppColors.textPrimary(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${daySlots.length} 段',
                      style: AppType.caption.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final slot in daySlots)
                    _SlotPill(
                      sectionLabel: _sectionLabel(slot),
                      timeLabel:
                          '${scheduleTimes[slot.startSection]}-'
                          '${scheduleEndTimes[slot.endSection]}',
                      durationLabel: _formatDuration(_slotMinutes(slot)),
                      highlighted:
                          best != null &&
                          best.dayIndex == slot.dayIndex &&
                          best.startSection == slot.startSection &&
                          best.sectionCount == slot.sectionCount,
                    ),
                ],
              ),
            ),
          ],
        ),
      );
      index++;
    }
    return widgets;
  }

  Map<int, List<FreeSlot>> _groupSlotsByDay(List<FreeSlot> slots) {
    final grouped = <int, List<FreeSlot>>{};
    for (final slot in slots) {
      grouped.putIfAbsent(slot.dayIndex, () => []).add(slot);
    }
    return grouped;
  }

  // ---------------------------------------------------------- 其他方式

  Widget _buildOtherWays(BuildContext context, {required bool hasSchedule}) {
    final bleSupported =
        RuntimeSupport.supportsBleAdvertise || RuntimeSupport.supportsBleScan;
    return AppSectionCard(
      title: '其他方式',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('share-my-code'),
                  onPressed: hasSchedule && !_busy
                      ? () => unawaited(_showMyCode())
                      : null,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('分享课表'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm + AppSpacing.xxs),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('share-import-code'),
                  onPressed: _busy ? null : () => unawaited(_importCode()),
                  icon: _busy
                      ? const _ButtonSpinner()
                      : const Icon(Icons.file_download_outlined, size: 18),
                  label: Text(_busy ? '导入中…' : '导入课表码'),
                ),
              ),
            ],
          ),
          if (bleSupported) ...[
            const SizedBox(height: AppSpacing.lg),
            Divider(
              height: 1,
              color: AppColors.divider(context).withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.lg),
            _buildBlePanel(context),
          ],
        ],
      ),
    );
  }

  Widget _buildBlePanel(BuildContext context) {
    if (_bleReady != true) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('share-ble-authorize'),
            onPressed: _bleBusy ? null : () => unawaited(_authorizeBluetooth()),
            icon: _bleBusy
                ? const _ButtonSpinner()
                : const Icon(Icons.bluetooth_rounded, size: 18),
            label: Text(_bleBusy ? '正在申请…' : '蓝牙传输'),
          ),
          if (_bleStatus.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusBanner(
              icon: Icons.info_outline_rounded,
              message: _bleStatus,
              color: AppColors.textSecondary(context),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (RuntimeSupport.supportsBleAdvertise && _myCode.isNotEmpty) ...[
          Container(
            key: const ValueKey('share-ble-code'),
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '本机标识',
                        style: AppType.caption.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _myCode,
                        style: AppType.number.copyWith(
                          fontSize: 22,
                          letterSpacing: 4,
                          color: AppColors.accentDeep(context),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => unawaited(_copyBleCode()),
                  tooltip: '复制本机标识',
                  icon: const Icon(Icons.copy_rounded, size: 19),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Row(
          children: [
            if (RuntimeSupport.supportsBleAdvertise)
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('share-ble-receive'),
                  onPressed: _bleBusy
                      ? null
                      : () => unawaited(_startReceiving()),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('等待接收'),
                ),
              ),
            if (RuntimeSupport.supportsBleAdvertise &&
                RuntimeSupport.supportsBleScan)
              const SizedBox(width: AppSpacing.sm),
            if (RuntimeSupport.supportsBleScan)
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('share-ble-send'),
                  onPressed: _bleBusy ? null : () => unawaited(_scanAndSend()),
                  icon: const Icon(Icons.upload_rounded, size: 16),
                  label: const Text('扫描并发送'),
                ),
              ),
          ],
        ),
        if (_bleStatus.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          _StatusBanner(
            icon: Icons.info_outline_rounded,
            message: _bleStatus,
            color: AppColors.textSecondary(context),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- 对话框

class _JoinRoomInput {
  const _JoinRoomInput({
    required this.code,
    required this.nickname,
    required this.pin,
  });

  final String code;
  final String nickname;
  final String pin;
}

class _JoinRoomDialog extends StatefulWidget {
  const _JoinRoomDialog({
    required this.initialNickname,
    required this.onCancel,
    required this.onJoin,
  });

  final String initialNickname;
  final VoidCallback onCancel;
  final ValueChanged<_JoinRoomInput> onJoin;

  @override
  State<_JoinRoomDialog> createState() => _JoinRoomDialogState();
}

class _JoinRoomDialogState extends State<_JoinRoomDialog> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _nicknameController = TextEditingController();
  final FocusNode _pinFocus = FocusNode();
  final FocusNode _nicknameFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _nicknameController.text = widget.initialNickname;
  }

  @override
  void dispose() {
    _codeController.dispose();
    _pinController.dispose();
    _nicknameController.dispose();
    _pinFocus.dispose();
    _nicknameFocus.dispose();
    super.dispose();
  }

  bool get _codeValid => RegExp(
    r'^\d{8}$',
  ).hasMatch(_codeController.text.replaceAll(RegExp(r'[\s-]+'), ''));

  bool get _pinValid => RegExp(r'^\d{4}$').hasMatch(_pinController.text.trim());

  void _submit() {
    if (!_codeValid || !_pinValid) return;
    final nickname = _nicknameController.text.trim();
    widget.onJoin(
      _JoinRoomInput(
        code: _codeController.text.replaceAll(RegExp(r'[\s-]+'), ''),
        nickname: nickname.isEmpty ? '我' : nickname,
        pin: _pinController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: '加入房间',
      icon: Icons.group_add_outlined,
      iconColor: AppColors.accentDeep(context),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('share-join-code'),
            controller: _codeController,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            maxLength: 8,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _pinFocus.requestFocus(),
            style: AppType.number.copyWith(fontSize: 20, letterSpacing: 4),
            decoration: InputDecoration(
              labelText: '房间号',
              hintText: '8 位数字',
              prefixIcon: const Icon(Icons.tag_rounded),
              counterText: '${_codeController.text.length}/8',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('share-join-pin'),
            controller: _pinController,
            focusNode: _pinFocus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            maxLength: 4,
            obscureText: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _nicknameFocus.requestFocus(),
            style: AppType.number.copyWith(fontSize: 20, letterSpacing: 4),
            decoration: const InputDecoration(
              labelText: '访问密码',
              hintText: '4 位数字',
              prefixIcon: Icon(Icons.lock_outline_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('share-join-nickname'),
            controller: _nicknameController,
            focusNode: _nicknameFocus,
            maxLength: 20,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '昵称',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
        ],
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: widget.onCancel),
        AppDialogAction(
          label: '加入',
          variant: AppDialogActionVariant.primary,
          onPressed: _codeValid && _pinValid ? _submit : null,
        ),
      ],
    );
  }
}

class _CreateRoomInput {
  const _CreateRoomInput({required this.pin, required this.ttlMinutes});

  final String pin;
  final int ttlMinutes;
}

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog({required this.onCancel, required this.onCreate});

  final VoidCallback onCancel;
  final ValueChanged<_CreateRoomInput> onCreate;

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  static const List<({int minutes, String label})> _lifetimeOptions = [
    (minutes: 720, label: '12 小时'),
    (minutes: 1440, label: '1 天'),
    (minutes: 10080, label: '7 天'),
    (minutes: 43200, label: '30 天'),
    (minutes: 0, label: '永久有效'),
  ];

  final TextEditingController _pinController = TextEditingController();
  int _ttlMinutes = 720;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  bool get _pinValid => RegExp(r'^\d{4}$').hasMatch(_pinController.text.trim());

  void _submit() {
    if (!_pinValid) return;
    widget.onCreate(
      _CreateRoomInput(
        pin: _pinController.text.trim(),
        ttlMinutes: _ttlMinutes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: '创建房间',
      icon: Icons.lock_outline_rounded,
      iconColor: AppColors.accentDeep(context),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('share-create-pin'),
            controller: _pinController,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 4,
            obscureText: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            style: AppType.number.copyWith(fontSize: 20, letterSpacing: 4),
            decoration: const InputDecoration(
              labelText: '访问密码',
              hintText: '4 位数字',
              prefixIcon: Icon(Icons.lock_outline_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<int>(
            key: const ValueKey('share-create-ttl'),
            initialValue: _ttlMinutes,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: '有效期',
              prefixIcon: Icon(Icons.schedule_rounded),
            ),
            items: [
              for (final option in _lifetimeOptions)
                DropdownMenuItem(
                  value: option.minutes,
                  child: Text(option.label),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _ttlMinutes = value);
            },
          ),
        ],
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: widget.onCancel),
        AppDialogAction(
          label: '创建',
          variant: AppDialogActionVariant.primary,
          onPressed: _pinValid ? _submit : null,
        ),
      ],
    );
  }
}

class _ImportCodeDialog extends StatefulWidget {
  const _ImportCodeDialog({required this.onCancel, required this.onImport});

  final VoidCallback onCancel;
  final ValueChanged<ScheduleSnapshot> onImport;

  @override
  State<_ImportCodeDialog> createState() => _ImportCodeDialogState();
}

class _ImportCodeDialogState extends State<_ImportCodeDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _error = '剪贴板里没有文本');
      return;
    }
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _error = null);
  }

  void _submit() {
    final snapshot = ScheduleSnapshot.decode(_controller.text);
    if (snapshot == null) {
      setState(() => _error = '课表码无效');
      return;
    }
    widget.onImport(snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    return AppDialog(
      title: '导入课表码',
      icon: Icons.download_rounded,
      iconColor: AppColors.accentDeep(context),
      content: TextField(
        key: const ValueKey('share-import-input'),
        controller: _controller,
        autofocus: true,
        minLines: 4,
        maxLines: 6,
        keyboardType: TextInputType.multiline,
        onChanged: (_) => setState(() => _error = null),
        style: const TextStyle(fontSize: 12.5, height: 1.45),
        decoration: InputDecoration(
          labelText: '课表码',
          hintText: 'NJSC1:...',
          alignLabelWithHint: true,
          errorText: _error,
          suffixIcon: IconButton(
            onPressed: _paste,
            tooltip: '粘贴',
            icon: const Icon(Icons.content_paste_rounded),
          ),
        ),
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: widget.onCancel),
        AppDialogAction(
          label: '导入',
          variant: AppDialogActionVariant.primary,
          onPressed: hasText ? _submit : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 小组件

class _ButtonSpinner extends StatelessWidget {
  const _ButtonSpinner();

  @override
  Widget build(BuildContext context) {
    final color =
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2, color: color),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        style: AppType.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.icon,
    required this.message,
    required this.color,
  });

  final IconData icon;
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppRadius.medium),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: AppType.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: secondary),
        const SizedBox(width: 4),
        Text(label, style: AppType.caption.copyWith(color: secondary)),
      ],
    );
  }
}

class _RoomCodeTiles extends StatelessWidget {
  const _RoomCodeTiles({required this.code, required this.enabled});

  final String code;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final soft = AppColors.cardSoft(context);
    final display = code.length == 8
        ? '${code.substring(0, 4)} ${code.substring(4)}'
        : code.split('').join(' ');
    return Semantics(
      label: '房间号 $display',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          key: const ValueKey('share-room-code'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < code.length; index++) ...[
              if (index > 0)
                SizedBox(width: index == 4 && code.length == 8 ? 12 : 4),
              Container(
                width: 32,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: enabled ? accent.withValues(alpha: 0.10) : soft,
                  borderRadius: BorderRadius.circular(AppRadius.medium),
                  border: Border.all(
                    color: enabled
                        ? accent.withValues(alpha: 0.22)
                        : AppColors.divider(context).withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  code[index],
                  style: AppType.number.copyWith(
                    fontSize: 22,
                    height: 1,
                    color: enabled ? accent : secondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WeekPager extends StatelessWidget {
  const _WeekPager({
    required this.week,
    required this.maxWeek,
    required this.onPrevious,
    required this.onNext,
  });

  final int week;
  final int maxWeek;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final soft = AppColors.cardSoft(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('share-week-prev'),
            onPressed: onPrevious,
            tooltip: '上一周',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: const Icon(Icons.chevron_left_rounded, size: 22),
          ),
          SizedBox(
            width: 54,
            child: Text(
              '第 $week 周',
              key: const ValueKey('share-week-label'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.secondary.copyWith(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('share-week-next'),
            onPressed: onNext,
            tooltip: '下一周',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: const Icon(Icons.chevron_right_rounded, size: 22),
          ),
        ],
      ),
    );
  }
}

class _ResultHero extends StatelessWidget {
  const _ResultHero({
    required this.best,
    required this.slotsCount,
    required this.slotTitle,
    required this.timeLabel,
    required this.durationLabel,
    required this.onShare,
  });

  final FreeSlot? best;
  final int slotsCount;
  final String slotTitle;
  final String? timeLabel;
  final String? durationLabel;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final cardColor = AppColors.accentDeep(context);
    final onCard = onDarkCourseSurface(cardColor);
    final onCardSoft = onCard.withValues(alpha: 0.84);
    return Container(
      key: const ValueKey('share-result-hero'),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  best == null ? '筛选结果' : '最佳时段',
                  style: AppType.caption.copyWith(
                    color: onCardSoft,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('share-share-result'),
                onPressed: onShare,
                style: TextButton.styleFrom(
                  foregroundColor: onCard,
                  backgroundColor: onCard.withValues(alpha: 0.14),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.share_outlined, size: 16),
                label: const Text('分享结果'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            slotTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.pageTitle.copyWith(
              fontSize: 24,
              height: 1.25,
              fontWeight: FontWeight.w800,
              color: onCard,
            ),
          ),
          if (best != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _HeroMeta(
                  icon: Icons.schedule_rounded,
                  label: timeLabel!,
                  color: onCardSoft,
                ),
                _HeroMeta(
                  icon: Icons.timelapse_rounded,
                  label: durationLabel!,
                  color: onCardSoft,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            slotsCount == 0 ? '本周暂无可用时段' : '共 $slotsCount 段可选',
            style: AppType.caption.copyWith(color: onCardSoft),
          ),
        ],
      ),
    );
  }
}

class _HeroMeta extends StatelessWidget {
  const _HeroMeta({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Text(label, style: AppType.secondary.copyWith(color: color)),
      ],
    );
  }
}

class _NoSlotState extends StatelessWidget {
  const _NoSlotState({
    required this.week,
    required this.initialWeek,
    required this.maxWeek,
    required this.filtersChanged,
    required this.onResetFilters,
    required this.onBackToInitialWeek,
    required this.onNextWeek,
  });

  final int week;
  final int initialWeek;
  final int maxWeek;
  final bool filtersChanged;
  final VoidCallback onResetFilters;
  final VoidCallback? onBackToInitialWeek;
  final VoidCallback? onNextWeek;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (filtersChanged)
        FilledButton.tonalIcon(
          key: const ValueKey('share-empty-reset-filters'),
          onPressed: onResetFilters,
          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
          label: const Text('清除筛选'),
        ),
      if (onBackToInitialWeek != null)
        OutlinedButton(
          onPressed: onBackToInitialWeek,
          child: Text('回到第 $initialWeek 周'),
        )
      else if (onNextWeek != null)
        OutlinedButton(onPressed: onNextWeek, child: Text('查看第 ${week + 1} 周')),
    ];
    return AppEmptyState(
      variant: AppEmptyStateVariant.plain,
      icon: Icons.event_busy_outlined,
      title: filtersChanged ? '没有符合条件的时段' : '第 $week 周没有共同空闲',
      actions: actions,
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text(
        text,
        style: AppType.caption.copyWith(
          color: AppColors.textSecondary(context),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    super.key,
    required this.title,
    required this.courseCount,
    required this.selected,
    required this.toggleable,
    this.self = false,
    this.badge,
    this.onChanged,
    this.trailing,
  });

  final String title;
  final int courseCount;
  final bool selected;
  final bool toggleable;
  final bool self;
  final String? badge;
  final ValueChanged<bool>? onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final radius = BorderRadius.circular(AppRadius.medium);
    final row = Padding(
      padding: EdgeInsets.fromLTRB(toggleable ? 0 : 10, 4, 2, 4),
      child: Row(
        children: [
          if (toggleable)
            Checkbox(
              value: selected,
              onChanged: onChanged == null
                  ? null
                  : (value) => onChanged!(value ?? false),
              visualDensity: VisualDensity.compact,
            )
          else
            SizedBox(
              width: 40,
              child: Icon(
                self ? Icons.person_rounded : Icons.remove_rounded,
                size: 20,
                color: accent,
              ),
            ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.bodyDense.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 6),
                      _Tag(label: badge!),
                    ],
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  '$courseCount 门课',
                  style: AppType.caption.copyWith(color: secondary),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
    final container = Container(
      decoration: BoxDecoration(
        color: selected
            ? accent.withValues(alpha: 0.08)
            : AppColors.cardSoft(context),
        borderRadius: radius,
      ),
      child: toggleable
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: onChanged == null ? null : () => onChanged!(!selected),
                child: row,
              ),
            )
          : row,
    );
    return Semantics(selected: selected, child: container);
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.accentTint(context),
        borderRadius: BorderRadius.circular(AppRadius.small - 2),
      ),
      child: Text(
        label,
        style: AppType.micro.copyWith(
          color: AppColors.accentDeep(context),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SlotPill extends StatelessWidget {
  const _SlotPill({
    required this.sectionLabel,
    required this.timeLabel,
    required this.durationLabel,
    required this.highlighted,
  });

  final String sectionLabel;
  final String timeLabel;
  final String durationLabel;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: highlighted
            ? accent.withValues(alpha: 0.10)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.medium),
        border: Border.all(
          color: highlighted
              ? accent.withValues(alpha: 0.42)
              : Colors.transparent,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (highlighted) ...[
                Icon(Icons.star_rounded, size: 15, color: accent),
                const SizedBox(width: 3),
              ],
              Text(
                sectionLabel,
                style: AppType.secondary.copyWith(
                  color: highlighted ? accent : AppColors.textPrimary(context),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '$timeLabel  $durationLabel',
            style: AppType.caption.copyWith(color: secondary),
          ),
        ],
      ),
    );
  }
}
