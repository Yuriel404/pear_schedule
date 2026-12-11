import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../app/course_color_shading.dart';
import '../app/runtime_support.dart';
import '../data/schedule_data.dart';
import '../models/room.dart';
import '../models/schedule_snapshot.dart';
import '../services/ble_transfer_service.dart';
import '../services/peer_schedule_service.dart';
import '../services/room_service.dart';
import '../services/share_service_base.dart';
import '../widgets/app_dialog.dart';
import '../widgets/common_free_grid.dart';

/// 课表协作：几个人一起找共同空闲。
///
/// 主路径是房间：发起人建一个 6 位房间号，其他人输号加入，各自上传只含
/// 时间槽的课表快照，任何成员拉到全量后在本地算交集。旧的课表码与蓝牙
/// 直传收进「其他方式」，没有网络时仍然可用。
class ScheduleSharePage extends StatefulWidget {
  const ScheduleSharePage({super.key});

  @override
  State<ScheduleSharePage> createState() => _ScheduleSharePageState();
}

class _ScheduleSharePageState extends State<ScheduleSharePage> {
  final PeerScheduleService _service = PeerScheduleService();
  final RoomService _rooms = RoomService();
  final BleTransferService _ble = BleTransferService();

  List<ScheduleSnapshot> _peers = const [];
  final Set<String> _includedPeerIds = {};
  final Set<String> _includedRoomMemberIds = {};

  RoomSession? _session;
  RoomInfo? _room;
  bool _roomBusy = false;
  bool _roomExpired = false;
  String _roomMessage = '';
  DateTime? _lastSyncAt;

  int _week = 1;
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
    if (_ready) return;
    _ready = true;
    final week = AppScope.of(context).schedule.selectedWeek;
    _week = week < 1 ? 1 : week;
    _receiveSub = _ble.onReceived.listen((code) {
      unawaited(_handleReceived(code));
    });
    unawaited(_loadPeers());
    unawaited(_restoreRoom());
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
              '这个功能还在早期阶段。房间里的课表快照会暂时保存在服务器上，'
              '到期自动删除；共同空闲的计算仍在本机完成。\n\n'
              '可能出现课表错位、共同空闲算不准、房间过期等情况，请谨慎依赖它安排时间。',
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
    unawaited(_receiveSub?.cancel());
    unawaited(_ble.stopReceiving());
    unawaited(_ble.dispose());
    _rooms.dispose();
    super.dispose();
  }

  Future<void> _loadPeers() async {
    final peers = await _service.loadAll();
    if (!mounted) return;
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

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------- 房间

  Future<void> _restoreRoom() async {
    final session = await _rooms.loadSession();
    final cached = await _rooms.loadCachedRoom();
    if (!mounted) return;
    setState(() {
      _session = session;
      if (cached != null) {
        _room = cached;
        _includedRoomMemberIds.addAll(cached.members.map((m) => m.id));
      }
      _roomExpired = cached?.isExpired ?? false;
    });
    if (session != null && !(cached?.isExpired ?? false)) {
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
      _toast('分享服务未配置，暂时无法创建房间');
      return;
    }
    final mine = _buildMine();
    if (mine == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    setState(() {
      _roomBusy = true;
      _roomMessage = '';
    });
    try {
      final session = await _rooms.create(
        nickname: mine.displayOwner == '同学' ? '我' : mine.displayOwner,
        snapshot: mine,
      );
      await _rooms.saveSession(session);
      if (!mounted) return;
      setState(() {
        _session = session;
        _roomExpired = false;
        _room = null;
        _includedRoomMemberIds.clear();
      });
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      if (mounted) setState(() => _roomBusy = false);
    }
  }

  Future<void> _joinRoom() async {
    if (!_rooms.isAvailable) {
      _toast('分享服务未配置，暂时无法加入房间');
      return;
    }
    final mine = _buildMine();
    if (mine == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    final codeController = TextEditingController();
    final nicknameController = TextEditingController(
      text: mine.displayOwner == '同学' ? '我' : mine.displayOwner,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('加入房间'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeController,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: '6 位房间号',
                hintText: '123456',
                border: OutlineInputBorder(),
              ),
            ),
            TextField(
              controller: nicknameController,
              maxLength: 20,
              decoration: const InputDecoration(
                labelText: '昵称',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('加入'),
          ),
        ],
      ),
    );
    final enteredCode = codeController.text.trim();
    final enteredName = nicknameController.text.trim();
    codeController.dispose();
    nicknameController.dispose();
    if (confirmed != true) return;
    setState(() {
      _roomBusy = true;
      _roomMessage = '';
    });
    try {
      final session = await _rooms.join(
        code: enteredCode,
        nickname: enteredName.isEmpty ? '我' : enteredName,
        snapshot: mine,
      );
      await _rooms.saveSession(session);
      if (!mounted) return;
      setState(() {
        _session = session;
        _roomExpired = false;
        _room = null;
        _includedRoomMemberIds.clear();
      });
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      if (mounted) setState(() => _roomBusy = false);
    }
  }

  Future<void> _refreshRoom({bool silent = false}) async {
    final session = _session;
    if (session == null) return;
    if (!silent && mounted) setState(() => _roomBusy = true);
    try {
      final room = await _rooms.fetch(session.code);
      if (!mounted) return;
      setState(() {
        _room = room;
        _roomExpired = false;
        _roomMessage = '';
        _lastSyncAt = DateTime.now();
        _includedRoomMemberIds.addAll(
          room.members
              .where((member) => member.id != session.memberId)
              .map((member) => member.id),
        );
      });
      await _rooms.saveCachedRoom(room);
    } on ShareCodeException catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'room_not_found') {
          _roomExpired = true;
          _roomMessage = '房间已过期，显示的是上次同步的内容';
        } else {
          _roomMessage = error.message;
        }
      });
    } finally {
      if (mounted && !silent) setState(() => _roomBusy = false);
    }
  }

  /// 把本机课表重新上传到房间：本机改了课或备注后，别人需要刷新才能看到。
  Future<void> _uploadMine() async {
    final session = _session;
    final mine = _buildMine();
    if (session == null || mine == null) return;
    setState(() {
      _roomBusy = true;
      _roomMessage = '';
    });
    try {
      final room = await _rooms.updateSnapshot(session: session, snapshot: mine);
      if (!mounted) return;
      setState(() {
        _room = room;
        _roomExpired = false;
        _lastSyncAt = DateTime.now();
      });
      await _rooms.saveCachedRoom(room);
      _toast('已更新我的课表');
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      if (mounted) setState(() => _roomBusy = false);
    }
  }

  Future<void> _leaveRoom() async {
    final session = _session;
    if (session == null) return;
    final isOwner = _room?.ownerId == session.memberId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isOwner ? '解散房间' : '退出房间'),
        content: Text(
          isOwner
              ? '房间会被解散，其他成员的课表快照一并删除。'
              : '退出后你会从成员列表消失，对方的共同空闲会重新计算。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: Text(isOwner ? '解散' : '退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _roomBusy = true);
    try {
      if (isOwner) {
        await _rooms.dissolve(session);
      } else {
        await _rooms.leave(session);
      }
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    } finally {
      await _rooms.saveSession(null);
      await _rooms.saveCachedRoom(null);
    }
    if (!mounted) return;
    setState(() {
      _session = null;
      _room = null;
      _roomExpired = false;
      _roomMessage = '';
      _roomBusy = false;
      _includedRoomMemberIds.clear();
      _lastSyncAt = null;
    });
  }

  Future<void> _kickMember(RoomMember member) async {
    final session = _session;
    if (session == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('移除 ${member.nickname}？'),
        content: const Text('对方的课表快照会从房间里删除，之后可以用房间号重新加入。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _rooms.kick(session, member.id);
      await _refreshRoom();
    } on ShareCodeException catch (error) {
      if (mounted) setState(() => _roomMessage = error.message);
    }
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
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('我的课表码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '把下面整段发给同学，他在「导入课表码」里粘贴即可。'
              '码里只有课程名与时间，不含成绩和联系方式。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary(dialogContext),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 180),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.cardSoft(dialogContext),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  code,
                  style: const TextStyle(fontSize: 10.5, height: 1.4),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
            },
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: code)));
              Navigator.of(dialogContext).pop();
              _toast('课表码已复制');
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('复制'),
          ),
        ],
      ),
    );
  }

  Future<void> _importCode() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('导入课表码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '粘贴以 NJSC1: 开头的整段文本',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentDeep(context),
            ),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    final raw = controller.text;
    controller.dispose();
    if (confirmed != true) return;
    final snapshot = ScheduleSnapshot.decode(raw);
    if (snapshot == null) {
      _toast('这段文本不是有效的课表码');
      return;
    }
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
      _bleStatus = '正在申请权限…';
    });
    final ok = await _ble.ensurePermissions();
    if (!mounted) return;
    setState(() {
      _bleBusy = false;
      _bleReady = ok;
      _bleStatus = ok ? '蓝牙已授权' : '未获得蓝牙权限，可在系统设置里开启后重试';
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
        _bleStatus = '本机标识 $_myCode　请让对方在列表里选它';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _bleBusy = false;
        _bleStatus =
            '开启接收失败：${error.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  Future<void> _scanAndSend() async {
    final snapshot = _buildMine();
    if (snapshot == null) {
      _toast('还没有课表，先同步一次');
      return;
    }
    setState(() {
      _bleBusy = true;
      _bleStatus = '正在扫描附近的接收端…';
    });
    final receivers = await _ble.scanReceivers();
    if (!mounted) return;
    setState(() => _bleBusy = false);
    if (receivers.isEmpty) {
      setState(() => _bleStatus = '附近没有等待接收的设备，让对方先点「等待接收」');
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
      _bleStatus = ok ? '已发送到 ${chosen.label}' : '发送失败，对方可能已经离开';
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

  String _slotLabel(FreeSlot slot, {bool includeTime = true}) {
    final day = scheduleDays[slot.dayIndex];
    final section = slot.sectionCount == 1
        ? '第 ${slot.startSection + 1} 节'
        : '第 ${slot.startSection + 1}-${slot.endSection + 1} 节';
    if (!includeTime) return '$day $section';
    final start = scheduleTimes[slot.startSection];
    final end = scheduleEndTimes[slot.endSection];
    return '$day $section $start-$end';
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
        for (final slot in slots.take(8)) '• ${_slotLabel(slot)}',
      if (slots.length > 8) '还有 ${slots.length - 8} 段',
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

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.textPrimary(context);
    final secondary = AppColors.textSecondary(context);
    final schedule = AppScope.of(context).schedule;
    final courses = schedule.scheduleCourses;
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
    final roomOthers = [
      if (_room != null && session != null)
        for (final member in _room!.members)
          if (member.id != session.memberId &&
              _includedRoomMemberIds.contains(member.id))
            member.snapshot,
    ];
    final includedPeers = [
      for (final peer in _peers)
        if (_includedPeerIds.contains(peer.id)) peer,
    ];
    final participants = [mine, ...roomOthers, ...includedPeers];
    final slots = _filterSlots(
      computeCommonFreeSlots(snapshots: participants, week: week),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('课表协作'),
        actions: [
          IconButton(
            tooltip: '分享共同空闲',
            onPressed: () => unawaited(_shareResult(week, participants, slots)),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          _summaryCard(
            context,
            week: week,
            slots: slots,
            participantCount: participants.length,
          ),
          const SizedBox(height: 12),
          _roomSection(context),
          _section(
            context,
            title: '共同空闲',
            children: [
              CommonFreeGrid(
                snapshots: participants,
                week: week,
                totalSections: scheduleTimes.length - 1,
                includeWeekends: _includeWeekends,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    tooltip: '上一周',
                    onPressed: week <= 1
                        ? null
                        : () => setState(() => _week = week - 1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    '第 $week 周',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                  IconButton(
                    tooltip: '下一周',
                    onPressed: week >= maxWeek
                        ? null
                        : () => setState(() => _week = week + 1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  const Spacer(),
                  Text(
                    '${participants.length} 人',
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    (minutes: 0, label: '不限时长'),
                    (minutes: 60, label: '≥ 1 小时'),
                    (minutes: 120, label: '≥ 2 小时'),
                    (minutes: 180, label: '≥ 3 小时'),
                  ])
                    ChoiceChip(
                      label: Text(option.label),
                      selected: _minimumSlotMinutes == option.minutes,
                      onSelected: (_) =>
                          setState(() => _minimumSlotMinutes = option.minutes),
                    ),
                  FilterChip(
                    label: const Text('包含周末'),
                    selected: _includeWeekends,
                    onSelected: (value) =>
                        setState(() => _includeWeekends = value),
                  ),
                ],
              ),
              if (slots.isEmpty)
                _emptySlotHint(context)
              else
                for (final entry in _groupSlotsByDay(slots).entries)
                  _DaySlots(
                    dayIndex: entry.key,
                    labels: [for (final slot in entry.value) _slotLabel(slot)],
                  ),
            ],
          ),
          _otherWays(context),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '房间里的课表快照只存在于服务器，到期自动删除，管理后台可提前删除整间房。'
              '共同空闲的计算在你的手机上完成，服务端不会收到「谁有空」的结论。',
              style: TextStyle(fontSize: 11, height: 1.5, color: secondary),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 房间 UI

  Widget _roomSection(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final session = _session;
    if (session == null) {
      return _section(
        context,
        title: '一起找时间',
        children: [
          Text(
            '创建房间会生成 6 位房间号，把号念给同学，他们输号就能加入。'
            '最多 12 人，房间 12 小时后自动失效。',
            style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
          ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _roomBusy ? null : () => unawaited(_createRoom()),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('创建房间'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _roomBusy ? null : () => unawaited(_joinRoom()),
                  icon: const Icon(Icons.login_rounded, size: 18),
                  label: const Text('加入房间'),
                ),
              ),
            ],
          ),
          if (_roomMessage.isNotEmpty)
            Text(
              _roomMessage,
              style: TextStyle(fontSize: 11.5, color: Colors.red.shade600),
            ),
        ],
      );
    }

    final room = _room;
    final expired = _roomExpired || (room?.isExpired ?? false);
    final owner = room?.ownerId == session.memberId;
    final others = room == null
        ? const <RoomMember>[]
        : [
            for (final member in room.members)
              if (member.id != session.memberId) member,
          ];

    return _section(
      context,
      title: '房间 ${session.code}',
      children: [
        Row(
          children: [
            Text(
              session.code,
              style: TextStyle(
                fontSize: 30,
                letterSpacing: 8,
                fontWeight: FontWeight.w800,
                color: expired ? secondary : AppColors.accentDeep(context),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: '复制房间号',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: session.code));
                _toast('房间号已复制');
              },
              icon: const Icon(Icons.copy_rounded, size: 20),
            ),
          ],
        ),
        Text(
          _roomStatusText(room, expired),
          style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
        ),
        if (expired)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.cardSoft(context),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '房间已过期，下面的内容是上次同步的结果，仍然可以查看，但不能再刷新或加入新成员。',
              style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _roomBusy || expired
                    ? null
                    : () => unawaited(_refreshRoom()),
                icon: _roomBusy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('刷新'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _roomBusy || expired
                    ? null
                    : () => unawaited(_uploadMine()),
                icon: const Icon(Icons.upload_rounded, size: 18),
                label: const Text('更新我的课表'),
              ),
            ),
          ],
        ),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: _roomBusy ? null : () => unawaited(_leaveRoom()),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: Text(owner ? '解散房间' : '退出房间'),
          ),
        ),
        if (others.isNotEmpty) ...[
          Text(
            '勾选要一起比较的人',
            style: TextStyle(fontSize: 11.5, color: secondary),
          ),
          for (final member in others)
            _MemberRow(
              member: member,
              included: _includedRoomMemberIds.contains(member.id),
              canKick: owner,
              onChanged: (value) {
                setState(() {
                  if (value) {
                    _includedRoomMemberIds.add(member.id);
                  } else {
                    _includedRoomMemberIds.remove(member.id);
                  }
                });
              },
              onKick: () => unawaited(_kickMember(member)),
            ),
        ],
        if (_roomMessage.isNotEmpty)
          Text(
            _roomMessage,
            style: TextStyle(fontSize: 11.5, color: Colors.red.shade600),
          ),
      ],
    );
  }

  String _roomStatusText(RoomInfo? room, bool expired) {
    if (room == null) return '等待同步';
    final expiresAt = room.expiresAtTime;
    if (expiresAt == null) return '${room.members.length} 人';
    final hour = expiresAt.hour.toString().padLeft(2, '0');
    final minute = expiresAt.minute.toString().padLeft(2, '0');
    final base = expired ? '已于 $hour:$minute 失效' : '$hour:$minute 前有效';
    final synced = _lastSyncAt == null
        ? ''
        : '，同步于 ${_lastSyncAt!.hour.toString().padLeft(2, '0')}:'
              '${_lastSyncAt!.minute.toString().padLeft(2, '0')}';
    return '${room.members.length} 人，$base$synced';
  }

  // ---------------------------------------------------------- 其他方式

  Widget _otherWays(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            '其他方式',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          subtitle: Text(
            '课表码与蓝牙，不需要服务器',
            style: TextStyle(fontSize: 11.5, color: secondary),
          ),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => unawaited(_showMyCode()),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('分享我的课表'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => unawaited(_importCode()),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('导入课表码'),
                  ),
                ),
              ],
            ),
            if (_peers.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    '本机导入的课表',
                    style: TextStyle(fontSize: 11.5, color: secondary),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_includedPeerIds.length == _peers.length) {
                          _includedPeerIds.clear();
                        } else {
                          _includedPeerIds
                            ..clear()
                            ..addAll(_peers.map((peer) => peer.id));
                        }
                      });
                    },
                    child: Text(
                      _includedPeerIds.length == _peers.length
                          ? '全部取消'
                          : '全部选中',
                    ),
                  ),
                ],
              ),
              for (final peer in _peers)
                _PeerRow(
                  snapshot: peer,
                  included: _includedPeerIds.contains(peer.id),
                  onChanged: (value) {
                    setState(() {
                      if (value) {
                        _includedPeerIds.add(peer.id);
                      } else {
                        _includedPeerIds.remove(peer.id);
                      }
                    });
                  },
                  onRemove: () async {
                    final peers = await _service.remove(peer.id);
                    if (!mounted) return;
                    setState(() {
                      _peers = peers;
                      _includedPeerIds.remove(peer.id);
                    });
                  },
                ),
            ],
            // 蓝牙互传要过两道门：「等待接收」靠 flutter_ble_peripheral，
            // 「扫描并发送」靠 flutter_blue_plus，两者的平台覆盖不一样
            // （Windows 只能当接收端）。都拿不到时整块不显示，免得留下点了
            // 必然失败的按钮。
            if (RuntimeSupport.supportsBleAdvertise ||
                RuntimeSupport.supportsBleScan) ...[
              const SizedBox(height: 10),
              Text(
                '两台手机靠近后直接传输，不走微信和服务器。'
                '只有点下面的按钮才会申请蓝牙权限。',
                style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
              ),
              const SizedBox(height: 8),
              if (_bleReady != true)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _bleBusy
                        ? null
                        : () => unawaited(_authorizeBluetooth()),
                    icon: const Icon(Icons.bluetooth_rounded, size: 18),
                    label: const Text('授权蓝牙'),
                  ),
                )
              else ...[
                if (RuntimeSupport.supportsBleAdvertise && _myCode.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardSoft(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '本机标识',
                          style: TextStyle(fontSize: 12, color: secondary),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _myCode,
                          style: TextStyle(
                            fontSize: 20,
                            letterSpacing: 5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '让对方选它',
                          style: TextStyle(fontSize: 11, color: secondary),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (RuntimeSupport.supportsBleAdvertise)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _bleBusy
                              ? null
                              : () => unawaited(_startReceiving()),
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: const Text('等待接收'),
                        ),
                      ),
                    if (RuntimeSupport.supportsBleAdvertise &&
                        RuntimeSupport.supportsBleScan)
                      const SizedBox(width: 10),
                    if (RuntimeSupport.supportsBleScan)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _bleBusy
                              ? null
                              : () => unawaited(_scanAndSend()),
                          icon: const Icon(Icons.upload_rounded, size: 16),
                          label: const Text('扫描并发送'),
                        ),
                      ),
                  ],
                ),
              ],
              if (_bleStatus.isNotEmpty)
                Text(
                  _bleStatus,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Map<int, List<FreeSlot>> _groupSlotsByDay(List<FreeSlot> slots) {
    final grouped = <int, List<FreeSlot>>{};
    for (final slot in slots) {
      grouped.putIfAbsent(slot.dayIndex, () => []).add(slot);
    }
    return grouped;
  }

  Widget _summaryCard(
    BuildContext context, {
    required int week,
    required List<FreeSlot> slots,
    required int participantCount,
  }) {
    final best = slots.isEmpty
        ? null
        : slots.reduce((left, right) {
            final byDuration = _slotMinutes(
              right,
            ).compareTo(_slotMinutes(left));
            if (byDuration != 0) return byDuration > 0 ? right : left;
            if (left.dayIndex != right.dayIndex) {
              return right.dayIndex < left.dayIndex ? right : left;
            }
            return right.startSection < left.startSection ? right : left;
          });
    final cardColor = AppColors.accentDeep(context);
    final onCard = onDarkCourseSurface(cardColor);
    final onCardSoft = onCard.withValues(alpha: 0.82);
    final onCardFaint = onCard.withValues(alpha: 0.66);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: cardColor.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '第 $week 周  $participantCount 人协作',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: onCardSoft,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            best == null
                ? '没有符合条件的共同空闲'
                : _slotLabel(best, includeTime: false),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 23,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: onCard,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            best == null
                ? '放宽时长、周末或参与成员后再看'
                : '${scheduleTimes[best.startSection]}-'
                      '${scheduleEndTimes[best.endSection]}  '
                      '共 ${slots.length} 段可选',
            style: TextStyle(fontSize: 12, height: 1.45, color: onCardSoft),
          ),
          const SizedBox(height: 8),
          Text(
            '房间号只是索引，课表内容不随房间号外传。',
            style: TextStyle(fontSize: 11, color: onCardFaint),
          ),
        ],
      ),
    );
  }

  Widget _emptySlotHint(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.event_available_rounded, size: 18, color: secondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '当前条件下没有连续空档，试试放宽时长或包含周末。',
              style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 10),
            for (var index = 0; index < children.length; index += 1) ...[
              if (index > 0) const SizedBox(height: 8),
              children[index],
            ],
          ],
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.included,
    required this.canKick,
    required this.onChanged,
    required this.onKick,
  });

  final RoomMember member;
  final bool included;
  final bool canKick;
  final ValueChanged<bool> onChanged;
  final VoidCallback onKick;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 2),
      decoration: BoxDecoration(
        color: included
            ? AppColors.accentDeep(context).withValues(alpha: 0.08)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Checkbox(
            value: included,
            onChanged: (value) => onChanged(value ?? false),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.nickname,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(context),
                        ),
                      ),
                    ),
                    if (member.isOwner) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentTint(context),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '房主',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  '${member.snapshot.courses.length} 门课  '
                  '${included ? '参与共同空闲' : '暂不参与'}',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
            ),
          ),
          if (canKick)
            IconButton(
              onPressed: onKick,
              tooltip: '移除成员',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.person_remove_outlined,
                size: 18,
                color: secondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({
    required this.snapshot,
    required this.included,
    required this.onChanged,
    required this.onRemove,
  });

  final ScheduleSnapshot snapshot;
  final bool included;
  final ValueChanged<bool> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 2),
      decoration: BoxDecoration(
        color: included
            ? AppColors.accentDeep(context).withValues(alpha: 0.08)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Checkbox(
            value: included,
            onChanged: (value) => onChanged(value ?? false),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  snapshot.displayOwner,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                Text(
                  '${snapshot.courses.length} 门课  '
                  '${included ? '参与共同空闲' : '暂不参与'}',
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            tooltip: '移除',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DaySlots extends StatelessWidget {
  const _DaySlots({required this.dayIndex, required this.labels});

  final int dayIndex;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                scheduleDays[dayIndex],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const Spacer(),
              Text(
                '${labels.length} 段',
                style: TextStyle(fontSize: 11, color: secondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final label in labels)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 15,
                    decoration: BoxDecoration(
                      color: AppColors.accentDeep(context),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label.replaceFirst('${scheduleDays[dayIndex]} ', ''),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
