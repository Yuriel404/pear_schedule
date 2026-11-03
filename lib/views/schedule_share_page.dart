import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../data/schedule_data.dart';
import '../models/schedule_snapshot.dart';
import '../services/ble_transfer_service.dart';
import '../services/peer_schedule_service.dart';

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
  int _week = 1;
  bool _ready = false;
  bool _busy = false;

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
    setState(() => _peers = peers);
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
              backgroundColor: AppColors.primaryDeep,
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
              backgroundColor: AppColors.primaryDeep,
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
    setState(() => _peers = peers);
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
    final slots = computeCommonFreeSlots(
      snapshots: [mine, ..._peers],
      week: week,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('课表协作')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _notice(context, secondary),
          const SizedBox(height: 12),
          _section(
            context,
            title: '我的课表',
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => unawaited(_showMyCode()),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDeep,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('生成课表码'),
                ),
              ),
            ],
          ),
          _section(
            context,
            title: '同学的课表',
            children: [
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_importCode()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDeep,
                    backgroundColor: AppColors.cardSoft(context),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('导入课表码'),
                ),
              ),
              if (_peers.isEmpty)
                Text(
                  '还没有导入同学的课表',
                  style: TextStyle(fontSize: 12, color: secondary),
                )
              else
                for (final peer in _peers)
                  _PeerRow(
                    snapshot: peer,
                    onRemove: () => unawaited(_removePeer(peer)),
                  ),
            ],
          ),
          _section(
            context,
            title: '蓝牙直传 可选',
            children: [
              Text(
                '不经过微信：两台手机靠近，一方发送、一方接收。'
                '进页面不会弹权限，点下面的按钮才会申请。',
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
                      backgroundColor: AppColors.primaryDeep,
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
                          style: const TextStyle(
                            fontSize: 22,
                            letterSpacing: 5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryDeep,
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
                          foregroundColor: AppColors.primaryDeep,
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
                          foregroundColor: AppColors.primaryDeep,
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
          _section(
            context,
            title: '共同空闲',
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: week <= 1
                        ? null
                        : () => setState(() => _week = week - 1),
                    icon: const Icon(Icons.chevron_left_rounded),
                    visualDensity: VisualDensity.compact,
                  ),
                  Text(
                    '第 $week 周',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  IconButton(
                    onPressed: week >= maxWeek
                        ? null
                        : () => setState(() => _week = week + 1),
                    icon: const Icon(Icons.chevron_right_rounded),
                    visualDensity: VisualDensity.compact,
                  ),
                  const Spacer(),
                  Text(
                    '含我共 ${_peers.length + 1} 人',
                    style: TextStyle(fontSize: 11.5, color: secondary),
                  ),
                ],
              ),
              if (slots.isEmpty)
                Text(
                  '这一周没有整段共同空闲（或者课表还没同步）',
                  style: TextStyle(fontSize: 12, color: secondary),
                )
              else
                for (final slot in slots) _FreeSlotRow(slot: slot),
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

  Widget _notice(BuildContext context, Color secondary) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '两个人各自生成课表码发给对方，导入后就能看到这周一起有空的时间。',
            style: TextStyle(fontSize: 12, height: 1.6, color: secondary),
          ),
          const SizedBox(height: 6),
          Text(
            '课表码里有课程名和时间，发给谁由你决定。',
            style: TextStyle(fontSize: 11.5, height: 1.5, color: secondary),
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
          borderRadius: BorderRadius.circular(18),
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
  const _PeerRow({required this.snapshot, required this.onRemove});

  final ScheduleSnapshot snapshot;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Row(
      children: [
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
                '${snapshot.courses.length} 门课',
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
    );
  }
}

class _FreeSlotRow extends StatelessWidget {
  const _FreeSlotRow({required this.slot});

  final FreeSlot slot;

  @override
  Widget build(BuildContext context) {
    final day = scheduleDays[slot.dayIndex].replaceFirst('周', '');
    final start = slot.startSection.clamp(0, scheduleTimes.length - 1);
    final end = slot.endSection.clamp(0, scheduleEndTimes.length - 1);
    final timeText = scheduleTimes[start].isEmpty || scheduleEndTimes[end].isEmpty
        ? ''
        : '（${scheduleTimes[start]}-${scheduleEndTimes[end]}）';
    final range = slot.sectionCount == 1
        ? '第 ${slot.startSection + 1} 节'
        : '第 ${slot.startSection + 1}-${slot.endSection + 1} 节';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.primaryDeep,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$day $range$timeText',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}
