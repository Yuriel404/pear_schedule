import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../app/motion_spec.dart';
import '../models/dorm_energy_memo.dart';
import '../models/jiangyin_dorm_energy.dart';
import '../repositories/settings_repository.dart';
import '../services/image_save_service.dart';
import '../services/payment_link_service.dart';
import '../services/yff_energy_service.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_section_card.dart';
import '../widgets/app_toast.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/dorm_energy_notes.dart';
import '../widgets/dorm_energy_remember_dialog.dart';

/// 江阴校区宿舍电费。
///
/// 一个页面承担两件事：没绑定时是宿舍号输入，绑定后是查询结果。这样从校区卡
/// 点进来只有一层跳转，清除宿舍后也原地回到输入态，不会出现「输入页 → 查询页 →
/// 又一层空壳」的来回。
///
/// 登录只要宿舍号，进入页面时静默重登（见 `docs/宿舍电费yff接口探测.md`）；
/// 令牌不落盘，存档里只有宿舍号。
class JiangyinDormEnergyPage extends StatefulWidget {
  const JiangyinDormEnergyPage({
    super.key,
    this.onSwitchCampus,
    this.startAdding = false,
    this.pickOnly = false,
    this.initialRoomNo,
  });

  /// 直接进入本页时回到校区选择页的入口；为 null 时说明上一页就是校区选择页。
  final VoidCallback? onSwitchCampus;

  /// 从校区卡的「添加宿舍」进来：不进详情，直接停在输入态。
  final bool startAdding;

  /// 只做「选一间宿舍」：输入并校验通过后把 [JiangyinRoom] 返回上一页，不进入详情、
  /// 不写已添加列表、不弹「添加到个人页面」。供电费总览的编辑槽位复用。
  final bool pickOnly;

  /// 从电费总览的槽位进入：直接查看这间宿舍。
  final String? initialRoomNo;

  @override
  State<JiangyinDormEnergyPage> createState() => _JiangyinDormEnergyPageState();
}

class _JiangyinDormEnergyPageState extends State<JiangyinDormEnergyPage> {
  late final SettingsRepository _settings = AppScope.of(
    context,
  ).settingsRepository;
  final YffEnergyService _service = YffEnergyService();

  // 学生宿舍：楼栋号 + 宿舍号。
  final TextEditingController _building = TextEditingController();
  final TextEditingController _dorm = TextEditingController();
  final FocusNode _dormFocus = FocusNode();

  // 教师公寓：楼栋名称 + 楼栋号 + 宿舍号。
  final TextEditingController _teacherName = TextEditingController(
    text: '教师公寓',
  );
  final TextEditingController _teacherBuilding = TextEditingController();
  final TextEditingController _teacherDorm = TextEditingController();

  // 青年公寓：楼栋名称 + 宿舍号。
  final TextEditingController _youthName = TextEditingController();
  final TextEditingController _youthDorm = TextEditingController();

  // 退化输入：整串自填，不做拆分。
  final TextEditingController _manual = TextEditingController();

  JiangyinRoomKind _kind = JiangyinRoomKind.student;
  bool _manualMode = false;
  String? _roomNo;
  bool _loading = false;
  bool _binding = false;
  bool _switching = false;
  String? _error;
  String? _bindError;

  /// 刚查完、还没决定是否记住的宿舍；用户离开本页时再询问。
  DormEnergyMemo? _pendingRemember;
  bool _handlingLeave = false;

  JiangyinRoom? _room;

  /// 当前展示的用能曲线，以及它对应的区间键（`year:2026` / `month:2026-11`）。
  JiangyinEnergySeries? _series;
  String _seriesKey = '';
  bool _seriesLoading = false;

  /// 用能卡的时间选择：true 为按月看日曲线，false 为看整年 12 个月。
  bool _byMonth = false;
  int _energyYear = DateTime.now().year;
  int _energyMonth = DateTime.now().month;

  List<JiangyinSaleRecord> _records = const [];
  bool _showAllRecords = false;
  int? _selectedPoint;

  /// 本次进入页面换到的令牌。只在内存里，退出页面即丢弃。
  String? _token;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _service.close();
    _building.dispose();
    _dorm.dispose();
    _dormFocus.dispose();
    _teacherName.dispose();
    _teacherBuilding.dispose();
    _teacherDorm.dispose();
    _youthName.dispose();
    _youthDorm.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (widget.startAdding || widget.pickOnly) return;
    final initial = widget.initialRoomNo?.trim();
    final saved = (initial != null && initial.isNotEmpty)
        ? initial
        : _settings.jiangyinDormRoom;
    if (saved == null) return;
    setState(() => _roomNo = saved);
    await _loadAll();
  }

  // ---------------------------------------------------------------------------
  // 数据
  // ---------------------------------------------------------------------------

  /// 令牌只在本页内存里用：没有就登一次，401 时重登一次再重试。
  ///
  /// 江阴的登录只要宿舍号，重登的代价小于让用户重输；但也不该每个请求都登，
  /// 所以这里缓存到本页生命周期结束。
  Future<T> _withAuth<T>(Future<T> Function(String token) run) async {
    var token = _token ??= await _service.login(_roomNo!);
    try {
      return await run(token);
    } on YffUnauthorizedException {
      token = _token = await _service.login(_roomNo!);
      return await run(token);
    }
  }

  Future<void> _loadAll({JiangyinRoom? prefetched}) async {
    if (_roomNo == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final room =
          prefetched ??
          await _withAuth<JiangyinRoom>(
            (token) => _service.fetchRoom(token, _roomNo!),
          );
      // 当前房号未添加到个人页时，不写入列表；已添加的才刷新余额。
      final roomKey = _roomNo!.trim();
      final currentMemo = DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: DormEnergyCampus.jiangyinRoomLabel(room.roomNo),
        balance: room.balance,
        key: roomKey,
      );
      final known = _settings.dormEnergyMemos.any(
        (memo) => memo.roomIdentity == currentMemo.roomIdentity,
      );
      final year = '$_energyYear';
      final monthly = await _withAuth(
        (token) => _service.fetchMonthly(token, room.ownerDtsId, year),
      );
      final now = DateTime.now();
      final from = DateTime(now.year - 1, now.month, 1);
      final records = await _withAuth(
        (token) => _service.fetchRecords(
          token,
          from: _formatDate(from),
          to: _formatDate(now),
        ),
      );
      if (!mounted) return;
      setState(() {
        _room = room;
        _byMonth = false;
        _energyYear = now.year;
        _energyMonth = now.month;
        _series = monthly;
        _seriesKey = 'year:${now.year}';
        _selectedPoint = null;
        _records = records;
        _loading = false;
      });
      if (known) {
        await _settings.upsertDormEnergyMemo(currentMemo);
      }
      // 未添加过这间宿舍：离开页面时询问是否添加到个人页面。
      if (mounted && !known) {
        setState(() => _pendingRemember = currentMemo);
      } else if (mounted) {
        setState(() => _pendingRemember = null);
      }
    } on YffRoomNotFoundException {
      await _dropRoom('这间宿舍已经查不到了，请重新绑定');
    } on YffUnauthorizedException {
      await _dropRoom('宿舍号失效，请重新绑定');
    } on YffEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  /// 拉取当前选择的用能区间。区间没变就复用已加载的结果。
  Future<void> _loadSeries({bool force = false}) async {
    final room = _room;
    if (room == null) return;
    final key = _byMonth
        ? 'month:$_energyYear-${_two(_energyMonth)}'
        : 'year:$_energyYear';
    if (!force && key == _seriesKey && _series != null) return;
    setState(() => _seriesLoading = true);
    try {
      final series = await _withAuth(
        (token) => _byMonth
            ? _service.fetchDaily(
                token,
                room.ownerDtsId,
                '$_energyYear-${_two(_energyMonth)}',
              )
            : _service.fetchMonthly(token, room.ownerDtsId, '$_energyYear'),
      );
      if (!mounted) return;
      setState(() {
        _series = series;
        _seriesKey = key;
        _seriesLoading = false;
        _selectedPoint = null;
      });
    } on YffEnergyException catch (error) {
      if (!mounted) return;
      setState(() => _seriesLoading = false);
      _toast(error.message);
    }
  }

  /// 选年月。返回 null 表示取消。
  Future<void> _pickPeriod() async {
    final now = DateTime.now();
    var year = _energyYear;
    var draftByMonth = _byMonth;
    var draftMonth = _energyMonth;
    final picked = await showAppSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final isFutureYear = year > now.year;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '选择时间',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => setSheet(() => year -= 1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Text(
                          '$year 年',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: isFutureYear
                            ? null
                            : () => setSheet(() => year += 1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _PeriodChoice(
                    label: '全年',
                    selected: !draftByMonth,
                    onTap: () => setSheet(() => draftByMonth = false),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.9,
                    children: [
                      for (var month = 1; month <= 12; month++)
                        _PeriodChoice(
                          label: '$month 月',
                          selected: draftByMonth && draftMonth == month,
                          // 今年当前月之后的月份还没有数据，置灰。
                          enabled: year < now.year || month <= now.month,
                          onTap: () => setSheet(() {
                            draftByMonth = true;
                            draftMonth = month;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        _energyYear = year;
                        _byMonth = draftByMonth;
                        _energyMonth = draftMonth;
                        Navigator.of(context).pop(true);
                      },
                      child: const Text('确定'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked == true) await _loadSeries();
  }

  Future<void> _bind() async {
    final roomNo = _composeRoomNo();
    if (roomNo == null || _binding) return;
    setState(() {
      _binding = true;
      _bindError = null;
    });
    try {
      final token = await _service.login(roomNo);
      final room = await _service.fetchRoom(token, roomNo);
      if (!mounted) return;
      if (widget.pickOnly) {
        setState(() {
          _roomNo = roomNo;
          _binding = false;
        });
        Navigator.of(context).pop(room);
        return;
      }
      setState(() {
        _roomNo = roomNo;
        _token = token;
        _binding = false;
      });
      FocusScope.of(context).unfocus();
      // 房间信息已经拿到，直接交给详情，避免绑定后再查一遍。
      await _loadAll(prefetched: room);
      if (!mounted || _room == null) return;
    } on YffRoomNotFoundException catch (error) {
      if (!mounted) return;
      setState(() {
        _binding = false;
        _bindError = error.message;
      });
    } on YffEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _binding = false;
        _bindError = error.message;
      });
    }
  }

  /// 按当前类型拼接提交值；学生宿舍两段未填满时返回 null。
  String? _composeRoomNo() {
    if (_manualMode) {
      final text = _manual.text.trim();
      return text.isEmpty ? null : text;
    }
    switch (_kind) {
      case JiangyinRoomKind.student:
        if (!isStudentRoomComplete(_building.text, _dorm.text)) return null;
        return joinStudentRoomNo(_building.text, _dorm.text);
      case JiangyinRoomKind.teacher:
        if (!isTeacherRoomComplete(
          _teacherName.text,
          _teacherBuilding.text,
          _teacherDorm.text,
        )) {
          return null;
        }
        return joinTeacherRoomNo(
          _teacherName.text,
          _teacherBuilding.text,
          _teacherDorm.text,
        );
      case JiangyinRoomKind.youth:
        if (!isYouthRoomComplete(_youthName.text, _youthDorm.text)) return null;
        return joinYouthRoomNo(_youthName.text, _youthDorm.text);
    }
  }

  Future<void> _dropRoom(String message) async {
    final roomNo = _roomNo ?? _settings.jiangyinDormRoom;
    if ((_settings.jiangyinDormRoom ?? '') == roomNo) {
      await _settings.setJiangyinDormRoom(null);
    }
    if (roomNo != null && roomNo.trim().isNotEmpty) {
      final memo = DormEnergyMemo(
        campus: DormEnergyCampus.jiangyin,
        roomLabel: DormEnergyCampus.jiangyinRoomLabel(roomNo),
        balance: null,
        key: roomNo.trim(),
      );
      await _settings.removeDormEnergyMemo(memo.storageIdentity);
      if (mounted) unawaited(AppScope.of(context).syncBackgroundSchedule());
    }
    if (!mounted) return;
    setState(() {
      _pendingRemember = null;
      _roomNo = null;
      _token = null;
      _room = null;
      _series = null;
      _seriesKey = '';
      _records = const [];
      _loading = false;
      _error = null;
      _bindError = message;
    });
  }

  /// 打开「已添加的宿舍」列表，选择另一间查看。
  ///
  /// 列表里的房号来自个人页已添加的江阴宿舍，切换只改当前查看的房号，
  /// 不动个人页的添加状态。当前房号若未添加过，切走前会先按退出页面同样的
  /// 询问流程处理。
  Future<void> _showRoomSwitcher() async {
    final current = _roomNo;
    final rooms = [
      for (final memo in _settings.dormEnergyMemos)
        if (memo.campus == DormEnergyCampus.jiangyin && memo.key.isNotEmpty)
          memo,
    ];
    final currentReady = rooms.any((memo) => memo.key == current);
    final picked = await showAppSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '切换宿舍',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(sheetContext),
                ),
              ),
              const SizedBox(height: 12),
              for (final memo in rooms)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(memo.roomLabel),
                  trailing: memo.key == current
                      ? Icon(
                          Icons.check_rounded,
                          color: AppColors.accentDeep(sheetContext),
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(memo.key),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(sheetContext).pop('#add'),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加其他宿舍'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('取消'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == '#add') {
      await _addAnotherRoom();
      return;
    }
    if (picked == current) return;
    // 当前房号还未确认是否添加：离开前先问，避免切走后丢失「添加」机会。
    if (_pendingRemember != null && !currentReady) {
      final remembered = await askRememberDormEnergy(
        context,
        memo: _pendingRemember!,
      );
      if (!mounted) return;
      if (remembered) {
        await _rememberRoom(_pendingRemember!, current!);
      }
      setState(() => _pendingRemember = null);
    }
    await _switchRoom(picked);
  }

  /// 打开输入态查询并添加另一间江阴宿舍，已添加的宿舍保留在个人页不动。
  Future<void> _addAnotherRoom() async {
    final current = _roomNo;
    if (_pendingRemember != null && !_isAdded(current)) {
      final remembered = await askRememberDormEnergy(
        context,
        memo: _pendingRemember!,
      );
      if (!mounted) return;
      if (remembered) {
        await _rememberRoom(_pendingRemember!, current!);
      }
    }
    if (!mounted) return;
    setState(() {
      _pendingRemember = null;
      _roomNo = null;
      _token = null;
      _room = null;
      _series = null;
      _seriesKey = '';
      _records = const [];
      _loading = false;
      _error = null;
      _bindError = null;
      _building.clear();
      _dorm.clear();
      _teacherBuilding.clear();
      _teacherDorm.clear();
      _youthName.clear();
      _youthDorm.clear();
      _manual.clear();
    });
  }

  bool _isAdded(String? roomNo) {
    if (roomNo == null) return false;
    return _settings.dormEnergyMemos.any(
      (memo) =>
          memo.campus == DormEnergyCampus.jiangyin && memo.key == roomNo.trim(),
    );
  }

  Future<void> _rememberRoom(DormEnergyMemo memo, String roomNo) async {
    await _settings.upsertDormEnergyMemo(memo);
    final saved = _settings.jiangyinDormRoom;
    if (saved == null || saved.trim().isEmpty) {
      await _settings.setJiangyinDormRoom(roomNo.trim());
    }
    if (mounted) unawaited(AppScope.of(context).syncBackgroundSchedule());
  }

  /// 切到同一账号下另一间江阴宿舍：重新登录并拉取该房号的数据。
  Future<void> _switchRoom(String roomNo) async {
    if (_switching) return;
    setState(() {
      _switching = true;
      _error = null;
    });
    try {
      final token = await _service.login(roomNo);
      final room = await _service.fetchRoom(token, roomNo);
      if (!mounted) return;
      setState(() {
        _roomNo = roomNo;
        _token = token;
        _room = room;
        _series = null;
        _seriesKey = '';
        _records = const [];
        _selectedPoint = null;
        _switching = false;
      });
      await _loadAll(prefetched: room);
    } on YffRoomNotFoundException catch (error) {
      if (!mounted) return;
      setState(() {
        _switching = false;
        _error = error.message;
        _loading = false;
      });
    } on YffEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _switching = false;
        _error = error.message;
        _loading = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 交互
  // ---------------------------------------------------------------------------

  /// 充值：输入金额，生成学校系统的付款链接，再交给支付客户端打开。
  ///
  /// 江阴的付款页是中国农业银行缴费中心的 H5 页面，普通浏览器打不开，只接受
  /// 在支付客户端内打开。支付宝走 `alipays://` 唤起，微信没有等价的公开入口，
  /// 改为保存二维码后由用户扫码。本页不经手资金，也不读取支付结果。
  Future<void> _showRecharge() async {
    final room = _room;
    if (room == null) return;
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: _RechargeSheet(
          roomLabel: room.roomNo,
          onSubmit: (amount) => _withAuth(
            (token) => _service.submitOrder(
              token,
              ownerDtsId: room.ownerDtsId,
              // 必须传展示用房号（01-101），不能传登录用的宿舍号（01101）：
              // 服务端按 `楼栋-宿舍号` 拆成缴费页的 input1 / input2，
              // 传纯数字会返回 200 但正文是错误页，取不到链接。
              roomNo: room.roomNo,
              amount: amount,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmClearRoom() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除宿舍'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _dropRoom('');
    if (!mounted) return;
    setState(() => _bindError = null);
  }

  void _toast(String message) {
    AppToast.show(context, message);
  }

  void _handlePaste(String raw) {
    final parts = splitStudentRoomNo(raw);
    if (parts == null) {
      _toast('只识别 5 位宿舍号，如 10103');
      return;
    }
    setState(() {
      _building.text = parts.building;
      _dorm.text = parts.dorm;
    });
  }

  /// 离开页面时询问是否记住；选「记住」才落盘宿舍号与摘要。
  Future<void> _handleLeave({bool switchCampus = false}) async {
    if (_handlingLeave) return;
    final memo = _pendingRemember;
    final roomNo = _roomNo;
    if (memo == null || roomNo == null) {
      _popAfterLeave(switchCampus: switchCampus);
      return;
    }
    _handlingLeave = true;
    try {
      final remember = await askRememberDormEnergy(context, memo: memo);
      if (!mounted) return;
      if (remember) {
        try {
          await _rememberRoom(memo, roomNo);
        } catch (error) {
          if (!mounted) return;
          _toast('添加失败：$error');
          return;
        }
        if (!mounted) return;
        unawaited(AppScope.of(context).syncBackgroundSchedule());
        _toast('已添加到个人页面');
      }
      if (!mounted) return;
      setState(() => _pendingRemember = null);
      _popAfterLeave(switchCampus: switchCampus);
    } finally {
      _handlingLeave = false;
    }
  }

  void _popAfterLeave({bool switchCampus = false}) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (switchCampus) {
        _switchCampusNow();
      } else {
        Navigator.of(context).pop();
      }
    });
  }

  void _handleSwitchCampus() {
    if (_pendingRemember == null) {
      _switchCampusNow();
      return;
    }
    _handleLeave(switchCampus: true);
  }

  void _switchCampusNow() {
    final onSwitch = widget.onSwitchCampus;
    if (onSwitch != null) {
      onSwitch();
      return;
    }
    Navigator.of(context).pop();
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bound = _roomNo != null;
    return PopScope(
      canPop: _pendingRemember == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleLeave();
      },
      child: _buildScaffold(context, bound),
    );
  }

  Widget _buildScaffold(BuildContext context, bool bound) {
    return Scaffold(
      appBar: AppBar(
        title: Text(bound ? '宿舍电费' : '江阴校区电费'),
        backgroundColor: Colors.transparent,
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'refresh':
                  _loadAll();
                case 'switch':
                  _handleSwitchCampus();
                case 'clear':
                  _confirmClearRoom();
              }
            },
            itemBuilder: (context) => [
              if (bound) ...[
                const PopupMenuItem(value: 'refresh', child: Text('刷新')),
                const PopupMenuItem(value: 'switch', child: Text('切换校区')),
                const PopupMenuItem(value: 'clear', child: Text('清除宿舍')),
              ] else
                const PopupMenuItem(value: 'switch', child: Text('切换校区')),
            ],
          ),
        ],
      ),
      body: bound ? _buildDetail(context) : _buildBind(context),
    );
  }

  // ---------------------------------------------------------------------------
  // 绑定
  // ---------------------------------------------------------------------------

  Widget _buildBind(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottomSafePadding(context)),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in JiangyinRoomKind.values)
                    ChoiceChip(
                      label: Text(kind.label),
                      selected: _kind == kind,
                      onSelected: (_) => setState(() {
                        _kind = kind;
                        _bindError = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (_manualMode)
                TextField(
                  controller: _manual,
                  decoration: const InputDecoration(
                    labelText: '完整宿舍号',
                    hintText: '如 10103、教师公寓01103、诚意楼A102',
                  ),
                  onChanged: (_) => setState(() => _bindError = null),
                )
              else
                _buildKindInput(context),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '直接输入完整宿舍号',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ),
                  Switch(
                    value: _manualMode,
                    onChanged: (value) => setState(() {
                      _manualMode = value;
                      _bindError = null;
                    }),
                  ),
                ],
              ),
              if (_bindError != null && _bindError!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _bindError!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _canSubmit() && !_binding ? _bind : null,
                  child: _binding
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('查询'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStudentInput(BuildContext context) {
    final style = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary(context),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _building,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 2,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: style,
            decoration: const InputDecoration(
              labelText: '楼栋号',
              hintText: '如 6',
              counterText: '',
            ),
            onChanged: (value) {
              setState(() => _bindError = null);
              if (value.length == 2) _dormFocus.requestFocus();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
          child: Text(
            '栋',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        Expanded(
          child: TextField(
            controller: _dorm,
            focusNode: _dormFocus,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 3,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: style,
            decoration: const InputDecoration(
              labelText: '宿舍号',
              hintText: '如 3',
              counterText: '',
            ),
            onChanged: (_) => setState(() => _bindError = null),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 0, 14),
          child: Text(
            '室',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
        ),
        IconButton(
          tooltip: '粘贴宿舍号',
          onPressed: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            final text = data?.text ?? '';
            if (text.trim().isEmpty) {
              _toast('剪贴板里没有内容');
              return;
            }
            _handlePaste(text);
          },
          icon: const Icon(Icons.content_paste_rounded),
        ),
      ],
    );
  }

  Widget _buildKindInput(BuildContext context) {
    switch (_kind) {
      case JiangyinRoomKind.student:
        return _buildStudentInput(context);
      case JiangyinRoomKind.teacher:
        return _buildTeacherInput(context);
      case JiangyinRoomKind.youth:
        return _buildYouthInput(context);
    }
  }

  /// 教师公寓：楼栋名称 + 2 位楼栋号 + 3 至 4 位宿舍号。
  Widget _buildTeacherInput(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: _teacherName,
          decoration: const InputDecoration(
            labelText: '楼栋名称',
            hintText: '教师公寓',
          ),
          onChanged: (_) => setState(() => _bindError = null),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _teacherBuilding,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 2,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '楼栋号',
                  hintText: '如 1',
                  counterText: '',
                ),
                onChanged: (_) => setState(() => _bindError = null),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
              child: Text(
                '栋',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            Expanded(
              child: TextField(
                controller: _teacherDorm,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '宿舍号',
                  hintText: '如 103',
                  counterText: '',
                ),
                onChanged: (_) => setState(() => _bindError = null),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 0, 14),
              child: Text(
                '室',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 青年公寓：楼栋名称 + 4 位宿舍号（可含字母）。
  Widget _buildYouthInput(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: _youthName,
          decoration: const InputDecoration(
            labelText: '楼栋名称',
            hintText: '如 诚意楼',
          ),
          onChanged: (_) => setState(() => _bindError = null),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _youthDorm,
          textCapitalization: TextCapitalization.characters,
          maxLength: 4,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
          ],
          decoration: const InputDecoration(
            labelText: '宿舍号',
            hintText: '如 A102',
            counterText: '',
          ),
          onChanged: (_) => setState(() => _bindError = null),
        ),
      ],
    );
  }

  bool _canSubmit() => _composeRoomNo() != null;

  // ---------------------------------------------------------------------------
  // 详情
  // ---------------------------------------------------------------------------

  Widget _buildDetail(BuildContext context) {
    if (_loading && _room == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _room == null) {
      return _ErrorView(message: _error!, onRetry: _loadAll);
    }
    final room = _room;
    if (room == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final series = _series;
    final records = _showAllRecords ? _records : _records.take(5).toList();

    return AppRefreshView(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + bottomSafePadding(context),
        ),
        children: [
          if (_error != null) ...[
            _InlineNotice(message: _error!),
            const SizedBox(height: 12),
          ],
          _BalanceCard(room: room),
          const SizedBox(height: 12),
          _SectionCard(
            title: '用能',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeChip(
                  label: '全年',
                  selected: !_byMonth,
                  onTap: () {
                    if (!_byMonth) return;
                    setState(() => _byMonth = false);
                    _loadSeries();
                  },
                ),
                const SizedBox(width: 8),
                _ModeChip(
                  label: '按月',
                  selected: _byMonth,
                  onTap: () {
                    if (_byMonth) return;
                    setState(() => _byMonth = true);
                    _loadSeries();
                  },
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: _pickPeriod,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _byMonth
                              ? '$_energyYear 年 $_energyMonth 月'
                              : '$_energyYear 年',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentDeep(context),
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 18,
                          color: AppColors.accentDeep(context),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _selectedPoint == null
                              ? '合计 ${formatKwh(series?.total ?? 0)} 度'
                              : '${_pointLabel(series!, _selectedPoint!)}'
                                    ' ${formatKwh(series.points[_selectedPoint!].kwh)} 度',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (_seriesLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (series == null || series.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        '这段时间没有用电记录',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  )
                else
                  EnergyBarChart(
                    points: [for (final point in series.points) point.kwh],
                    labels: [for (final point in series.points) point.label],
                    axisMax: series.axisMax,
                    selectedIndex: _selectedPoint,
                    onSelect: (index) => setState(() => _selectedPoint = index),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: '缴费记录',
            child: _records.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        '暂无缴费记录',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var index = 0; index < records.length; index++) ...[
                        if (index > 0) const Divider(height: 18),
                        _RecordRow(record: records[index]),
                      ],
                      if (!_showAllRecords && _records.length > 5) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _showAllRecords = true),
                            child: Text('查看全部 ${_records.length} 笔'),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _ActionRow(
            onPay: _showRecharge,
            onClear: _confirmClearRoom,
            onSwitchRoom: _showRoomSwitcher,
          ),
          const SizedBox(height: 16),
          const DormEnergyNotes(),
          const SizedBox(height: 12),
          Text(
            '更新于 ${_formatClock(room.updatedAt)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  String _pointLabel(JiangyinEnergySeries series, int index) {
    if (index < 0 || index >= series.points.length) return '';
    final label = series.points[index].label;
    if (!_byMonth) return '$label 月';
    return '$_energyMonth 月 $label 日';
  }
}

// -----------------------------------------------------------------------------
// 小组件
// -----------------------------------------------------------------------------

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.room});

  final JiangyinRoom room;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final colors = Theme.of(context).colorScheme;
    final warning = room.hasWarning;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.home_work_rounded, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                room.roomNo,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '余额',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatYuan(room.balance),
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  color: warning
                      ? colors.error
                      : AppColors.textPrimary(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '元',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Metric(
                label: '昨日用电',
                value: '${formatKwh(room.yesterdayKwh)} 度',
              ),
              _MeterMetric(
                statusName: room.statusName,
                switchState: room.switchState,
                warning: warning,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 电表状态与闸位。
///
/// 两个文案都由原站返回，原站会按它自己的口径给出「余额不足」（实测 80.91 元
/// 的房间就是余额不足），所以这里不重算。
class _MeterMetric extends StatelessWidget {
  const _MeterMetric({
    required this.statusName,
    required this.switchState,
    required this.warning,
  });

  final String statusName;
  final String switchState;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '电表状态',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            statusName.isEmpty ? '—' : statusName,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: warning ? colors.error : AppColors.textPrimary(context),
            ),
          ),
          if (switchState.isNotEmpty)
            Text(
              switchState,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary(context),
              ),
            ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value.isEmpty ? '—' : value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return AppSectionCard(
      title: title,
      trailing: trailing,
      density: AppSectionDensity.compact,
      elevated: false,
      child: child,
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: MotionSpec.short,
        curve: MotionSpec.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? accent : AppColors.textSecondary(context),
          ),
        ),
      ),
    );
  }
}

/// 年月选择面板里的一个选项（「全年」或某个月）。
class _PeriodChoice extends StatelessWidget {
  const _PeriodChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final color = !enabled
        ? AppColors.textSecondary(context).withValues(alpha: 0.4)
        : selected
        ? accent
        : AppColors.textPrimary(context);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.5)
                : AppColors.divider(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.record});
  final JiangyinSaleRecord record;

  @override
  Widget build(BuildContext context) {
    final negative = record.money < 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                record.time,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textPrimary(context),
                ),
              ),
              if (record.channel.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  record.channel,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
              if (record.remark.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  record.remark,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          '${formatYuan(record.money)} 元',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: negative
                ? AppColors.textSecondary(context)
                : AppColors.textPrimary(context),
          ),
        ),
      ],
    );
  }
}

/// 页面底部两个操作，与南京校区的排布保持一致：
/// 第一行是充值，第二行是换绑 / 清除。
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.onPay,
    required this.onClear,
    this.onSwitchRoom,
  });

  final VoidCallback onPay;
  final VoidCallback onClear;

  /// 已添加多间江阴宿舍时切到另一间；没有其他房间时为 null。
  final VoidCallback? onSwitchRoom;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: onPay,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('充值电费'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (onSwitchRoom != null)
              Expanded(
                child: TextButton(
                  onPressed: onSwitchRoom,
                  child: const Text('切换宿舍'),
                ),
              ),
            Expanded(
              child: TextButton(onPressed: onClear, child: const Text('清除宿舍')),
            ),
          ],
        ),
      ],
    );
  }
}

/// 充值面板：输入金额，向学校系统取付款链接，再交给支付客户端打开。
///
/// 付款页是中国农业银行缴费中心的 H5 地址，普通浏览器打不开，只接受在支付
/// 客户端内打开。支付宝可以用 `alipays://` 唤起；微信没有等价的公开入口，
/// 因此把链接画成二维码，保存到相册后由用户用微信「扫一扫」打开。
/// 本面板不发起支付、不经手资金、不读取支付结果。
class _RechargeSheet extends StatefulWidget {
  const _RechargeSheet({required this.roomLabel, required this.onSubmit});

  final String roomLabel;
  final Future<String> Function(double amount) onSubmit;

  @override
  State<_RechargeSheet> createState() => _RechargeSheetState();
}

class _RechargeSheetState extends State<_RechargeSheet> {
  static const _presets = <double>[20, 50, 100, 200];

  final TextEditingController _custom = TextEditingController();

  /// 二维码的抓取范围。保存到相册时对它调用 `toImage`。
  final GlobalKey _qrKey = GlobalKey();
  final ScrollController _scroll = ScrollController();

  double _amount = 50;
  bool _busy = false;
  bool _copied = false;
  bool _showQr = false;
  bool _saving = false;
  String? _url;
  String? _error;

  @override
  void dispose() {
    _custom.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _usingPreset => _custom.text.trim().isEmpty;

  /// 金额变化后旧链接作废，二维码也要收起。
  void _resetLink() {
    _url = null;
    _error = null;
    _copied = false;
    _showQr = false;
  }

  Future<void> _generate() async {
    if (_busy) return;
    if (_amount < 0.01) {
      setState(() => _error = '充值金额不能低于 0.01 元');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _copied = false;
      _showQr = false;
    });
    try {
      final url = await widget.onSubmit(_amount);
      if (!mounted) return;
      setState(() {
        _url = url;
        _busy = false;
      });
    } on YffEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _busy = false;
      });
    }
  }

  Future<void> _openAlipay() async {
    final url = _url;
    if (url == null) return;
    final opened = await openAlipayPayment(url);
    if (opened || !mounted) return;
    AppToast.show(context, '未检测到支付宝，请改用微信支付', error: true);
  }

  /// 展开二维码并把面板滚到底部，避免二维码落在可视区外。
  void _revealQr() {
    setState(() => _showQr = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  /// 把二维码存进相册。微信不能由外部唤起，用户需要自己打开扫一扫。
  Future<void> _saveQr() async {
    final url = _url;
    if (url == null || _saving) return;
    setState(() => _saving = true);
    try {
      // 二维码是随 setState 才入树的，等这一帧画完再抓。
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final image = await boundary?.toImage(pixelRatio: 3);
      final data = await image?.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        if (!mounted) return;
        setState(() => _saving = false);
        AppToast.show(context, '保存二维码失败，请重试', error: true);
        return;
      }
      final result = await saveImageToGallery(
        bytes: data.buffer.asUint8List(),
        fileName: buildImageSaveFileName(
          title: '电费付款二维码',
          timestamp: DateTime.now(),
          extension: 'png',
        ),
        sourceUrl: url,
        mimeType: 'image/png',
      );
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.show(context, result.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.show(context, '保存二维码失败，请重试', error: true);
    }
  }

  Future<void> _copy() async {
    final url = _url;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '充值电费',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '宿舍 ${widget.roomLabel}',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in _presets)
                  _ModeChip(
                    label: '${preset.toInt()} 元',
                    selected: _usingPreset && _amount == preset,
                    onTap: () => setState(() {
                      _amount = preset;
                      _custom.clear();
                      _resetLink();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _custom,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '其他金额（元）'),
              onChanged: (value) => setState(() {
                _amount = double.tryParse(value.trim()) ?? 0;
                _resetLink();
              }),
            ),
            const SizedBox(height: 14),
            if (_url == null)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _generate,
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('生成付款链接'),
                ),
              )
            else ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  _url!,
                  maxLines: 4,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _openAlipay,
                      icon: const Icon(
                        Icons.account_balance_wallet_rounded,
                        size: 18,
                      ),
                      label: const Text('支付宝支付'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _revealQr,
                      icon: const Icon(Icons.qr_code_rounded, size: 18),
                      label: const Text('微信支付'),
                    ),
                  ),
                ],
              ),
              if (_showQr) ...[
                const SizedBox(height: 14),
                Center(
                  child: RepaintBoundary(
                    key: _qrKey,
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: QrImageView(
                        data: _url!,
                        size: 196,
                        backgroundColor: Colors.white,
                        // 链接较长，低纠错等级可以少占模块，扫起来更稳。
                        errorCorrectionLevel: QrErrorCorrectLevel.L,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _saveQr,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('保存二维码到相册'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _copy,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(_copied ? '已复制' : '复制链接'),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12.5, color: colors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.cloud_off_rounded,
      message: message,
      variant: AppEmptyStateVariant.plain,
      actions: <Widget>[
        OutlinedButton(onPressed: onRetry, child: const Text('重试')),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 柱状图
// -----------------------------------------------------------------------------

/// 自绘柱状图。
///
/// 项目不引入图表库：这里只需要柱形、横轴标签与点选，`CustomPainter` 足够，
/// 也便于跟随主题色与深色模式。缺数据的日子不会补零，横轴只画服务端返回的点。
class EnergyBarChart extends StatelessWidget {
  const EnergyBarChart({
    super.key,
    required this.points,
    required this.labels,
    required this.axisMax,
    required this.onSelect,
    this.selectedIndex,
  });

  final List<double> points;
  final List<String> labels;
  final double axisMax;
  final ValueChanged<int> onSelect;
  final int? selectedIndex;

  static const double _height = 168;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            if (points.isEmpty) return;
            const padding = EnergyChartPainter.padding;
            final usable = width - padding.left - padding.right;
            final step = usable / points.length;
            final index = ((details.localPosition.dx - padding.left) / step)
                .floor()
                .clamp(0, points.length - 1);
            onSelect(index);
          },
          child: SizedBox(
            width: width,
            height: _height,
            child: CustomPaint(
              painter: EnergyChartPainter(
                points: points,
                labels: labels,
                axisMax: axisMax,
                selectedIndex: selectedIndex,
                barColor: AppColors.accentDeep(context),
                labelColor: AppColors.textSecondary(context),
                gridColor: colors.outlineVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

class EnergyChartPainter extends CustomPainter {
  EnergyChartPainter({
    required this.points,
    required this.labels,
    required this.axisMax,
    required this.barColor,
    required this.labelColor,
    required this.gridColor,
    this.selectedIndex,
  });

  final List<double> points;
  final List<String> labels;
  final double axisMax;
  final Color barColor;
  final Color labelColor;
  final Color gridColor;
  final int? selectedIndex;

  static const EdgeInsets padding = EdgeInsets.fromLTRB(0, 12, 0, 24);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final usableWidth = size.width - padding.left - padding.right;
    final chartHeight = size.height - padding.top - padding.bottom;
    final step = usableWidth / points.length;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var row = 0; row <= 2; row++) {
      final y = padding.top + chartHeight * row / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final barWidth = math.min(18.0, math.max(3.0, step * 0.55));
    final labelStep = points.length > 16 ? 5 : 1;
    for (var index = 0; index < points.length; index++) {
      final value = points[index];
      final centerX = padding.left + step * index + step / 2;
      if (value > 0) {
        final height = chartHeight * (value / axisMax);
        final paint = Paint()
          ..color = selectedIndex == index
              ? barColor
              : barColor.withValues(alpha: 0.42);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            centerX - barWidth / 2,
            padding.top + chartHeight - height,
            barWidth,
            height,
          ),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, paint);
      }
      if (index % labelStep == 0 && index < labels.length) {
        final painter = TextPainter(
          text: TextSpan(
            text: labels[index],
            style: TextStyle(fontSize: 9.5, color: labelColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          Offset(centerX - painter.width / 2, size.height - padding.bottom + 6),
        );
      }
    }
  }

  @override
  bool shouldRepaint(EnergyChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.barColor != barColor ||
      oldDelegate.gridColor != gridColor;
}

String _two(int value) => value.toString().padLeft(2, '0');

String _formatDate(DateTime value) =>
    '${value.year}-${_two(value.month)}-${_two(value.day)}';

String _formatClock(DateTime value) =>
    '${_two(value.hour)}:${_two(value.minute)}';
