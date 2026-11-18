import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_colors.dart';
import '../app/course_color_shading.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/schedule_snapshot.dart';
import '../services/ble_transfer_service.dart';
import '../services/peer_schedule_service.dart';
import '../widgets/app_dialog.dart';

/// 课表协作：与同学互换课表，算出大家共同空闲的时间。
///
/// 传输用**文本码**而不是蓝牙：课表本来就是纯文本，复制粘贴一步到位，
/// 蓝牙要双方授权、配对、各自进入收发模式，为这点数据付出的操作成本太高。
class ScheduleSharePage extends StatefulWidget {
  const ScheduleSharePage({super.key});

  @override
  State<ScheduleSharePage> createState() => _ScheduleSharePageState();
}

class _ScheduleSharePageState extends State<ScheduleSharePage> {
  final PeerScheduleService _service = PeerScheduleService();
  final BleTransferService _ble = BleTransferService();
  List<ScheduleSnapshot> _peers = const [];
  final Set<String> _includedPeerIds = {};
  int _week = 1;
  bool _ready = false;
  bool _busy = false;
  bool _selectionInitialized = false;
  bool _includeWeekends = true;
  int _minimumSlotMinutes = 0;

  /// null = 还没问过；true/false = 用户点过「授权蓝牙」后的结果。
  ///
  /// 刻意不做成进页面自动申请：蓝牙权限弹窗需要用户知道自己在同意什么。
  bool? _bleReady;
  bool _bleBusy = false;
  String _bleStatus = '';

  /// 本机作为接收端时的随机标识，显示在屏幕上供对方在列表里认出来。
  String _myCode = '';
  StreamSubscription<String>? _receiveSub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    // 用课表页当前选中的周（1 起）。classroomSchedule.currentWeek 在没有
    // 开学日期时会退化成 0，传进算法会让整周被当成没课。
    final week = AppScope.of(context).schedule.selectedWeek;
    _week = week < 1 ? 1 : week;
    _receiveSub = _ble.onReceived.listen((code) {
      unawaited(_handleReceived(code));
    });
    unawaited(_loadPeers());
    // 首帧之后再弹，避免在 didChangeDependencies 里同步开对话框。
    // 用户勾过「不再提示」就不再打扰。
    if (!AppScope.of(context).settings.collaborationNoticeDismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_showExperimentalNotice());
      });
    }
  }

  /// 进来先说清楚这是实验性功能。
  ///
  /// 默认每次进入都弹：这个功能确实还在早期，同学之间互换课表一旦对不上，
  /// 用户需要先知道问题可能出在功能本身。勾了「不再提示」之后就不再打扰。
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
              '这个功能还在早期阶段，十分不完善：可能出现课表错位、共同空闲时间'
              '算不准、分享码解析失败等情况。\n\n下个大版本会整体重构，届时使用方式'
              '和数据结构都可能调整，请谨慎依赖它安排时间和约人。',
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
    // 离开页面就停止广播，避免在后台一直亮着蓝牙。
    unawaited(_ble.stopReceiving());
    unawaited(_ble.dispose());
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

  /// 生成并展示自己的课表码（可复制）。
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

  /// 粘贴同学发来的课表码。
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

  /// 用户点「授权蓝牙」后才申请权限。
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

  /// 收到对方写过来的课表码：存下来并停止广播。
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

  /// 作为接收端：广播本机标识，等对方在列表里选中。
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

  /// 作为发送端：扫描附近在等接收的设备，由用户挑一个发过去。
  Future<void> _scanAndSend() async {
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

  Future<void> _removePeer(ScheduleSnapshot snapshot) async {
    final peers = await _service.remove(snapshot.id);
    if (!mounted) return;
    setState(() {
      _peers = peers;
      _includedPeerIds.remove(snapshot.id);
    });
  }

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
      // 时间表异常时按每节 50 分钟估算，仍能提供可用的筛选结果。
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
    List<ScheduleSnapshot> includedPeers,
    List<FreeSlot> slots,
  ) {
    final names = ['我', ...includedPeers.map((peer) => peer.displayOwner)];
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
    List<ScheduleSnapshot> includedPeers,
    List<FreeSlot> slots,
  ) async {
    await SharePlus.instance.share(
      ShareParams(text: _resultSummary(week, includedPeers, slots)),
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
    // 周次上限取课表里实际出现的最大周：固定写 30 时，切到没课的周会得到
    // 「全天空闲」，看起来像功能坏了。
    var maxWeek = 1;
    for (final course in courses) {
      for (final courseWeek in course.activeWeeks) {
        if (courseWeek > maxWeek) maxWeek = courseWeek;
      }
    }
    final week = _week.clamp(1, maxWeek);
    final includedPeers = [
      for (final peer in _peers)
        if (_includedPeerIds.contains(peer.id)) peer,
    ];
    final slots = _filterSlots(
      computeCommonFreeSlots(snapshots: [mine, ...includedPeers], week: week),
    );
    final participantCount = includedPeers.length + 1;

    return Scaffold(
      appBar: AppBar(
        title: const Text('课表协作'),
        actions: [
          IconButton(
            tooltip: '分享共同空闲',
            onPressed: () =>
                unawaited(_shareResult(week, includedPeers, slots)),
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
            participantCount: participantCount,
          ),
          const SizedBox(height: 12),
          _section(
            context,
            title: '参与协作',
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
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
              if (_peers.isEmpty)
                _emptyParticipantHint(context)
              else ...[
                Row(
                  children: [
                    Text(
                      '勾选要一起比较的人',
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
                    onRemove: () => unawaited(_removePeer(peer)),
                  ),
              ],
            ],
          ),
          _section(
            context,
            title: '共同空闲',
            children: [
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
                    '$participantCount 人',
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
          // 蓝牙直传靠 flutter_blue_plus / flutter_ble_peripheral，
          // 两个插件都没有 Web 实现，浏览器里点「授权蓝牙」只会失败。
          // 上面的文本码与分享图不依赖蓝牙，Web 端保留。
          if (!kIsWeb)
          _section(
            context,
            title: '蓝牙直传 可选',
            children: [
              Text(
                '两台手机靠近后直接传输，不走微信和服务器。'
                '只有点下面的按钮才会申请蓝牙权限。',
                style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
              ),
              if (_bleReady != true)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _bleBusy
                        ? null
                        : () => unawaited(_authorizeBluetooth()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accentDeep(context),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: const Icon(Icons.bluetooth_rounded, size: 18),
                    label: const Text('授权蓝牙'),
                  ),
                )
              else ...[
                // 标识由系统随机生成（4 位），开始接收后显示，和对方列表里一致。
                if (_myCode.isNotEmpty) ...[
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
                            fontSize: 22,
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
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _bleBusy
                            ? null
                            : () => unawaited(_startReceiving()),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accentDeep(context),
                          side: BorderSide.none,
                          backgroundColor: AppColors.cardSoft(context),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('等待接收'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _bleBusy
                            ? null
                            : () => unawaited(_scanAndSend()),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accentDeep(context),
                          side: BorderSide.none,
                          backgroundColor: AppColors.cardSoft(context),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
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
          ),
          Text(
            '课表只在本机保存，不上传服务器；同学导入的课表随时可以删除。',
            style: TextStyle(fontSize: 11, height: 1.5, color: secondary),
          ),
        ],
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
    // 卡片底色跟随主题色，前景按底色亮度智能选白/深色，并保留三级层次。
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
            best == null ? '没有符合条件的共同空闲' : _slotLabel(best, includeTime: false),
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
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: onCardSoft,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '课表码只包含课程名与时间，课表只保存在本机。',
            style: TextStyle(fontSize: 11, color: onCardFaint),
          ),
        ],
      ),
    );
  }

  Widget _emptyParticipantHint(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '先分享一次课表码给同学，再把对方发来的码导入。',
        style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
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
