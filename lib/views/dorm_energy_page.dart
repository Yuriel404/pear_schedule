import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../widgets/app_refresh_view.dart';
import '../models/dorm_energy.dart';
import '../models/dorm_energy_memo.dart';
import '../services/ecard_energy_service.dart';
import '../services/external_link_service.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/bottom_safe_area.dart';
import '../widgets/dorm_energy_notes.dart';
import '../widgets/dorm_energy_remember_dialog.dart';
import 'jiangyin_dorm_energy_page.dart';

/// 宿舍电费：先选校区，再进各自的实现。
///
/// 南京走一卡通平台的电控数据（`docs/一卡通电费查询设计.md`）；
/// 江阴走宿舍电费系统 yff（`docs/宿舍电费yff接口探测.md`）。
class DormEnergyPage extends StatelessWidget {
  const DormEnergyPage({super.key, this.initialCampus});

  /// 已记住宿舍时由应用中心直接传进来，跳过校区选择。
  final DormEnergyCampus? initialCampus;

  /// 已记住宿舍时直接进入对应校区页，此时用校区选择页替换当前页面，
  /// 让用户仍能切换到另一校区。
  void _openCampusPicker(BuildContext context) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const DormEnergyPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppScope.maybeOf(context)?.diagnostics.addAction('打开 宿舍电费');
    if (initialCampus == DormEnergyCampus.nanjing) {
      return NanjingDormEnergyPage(
        onSwitchCampus: () => _openCampusPicker(context),
      );
    }
    if (initialCampus == DormEnergyCampus.jiangyin) {
      return JiangyinDormEnergyPage(
        onSwitchCampus: () => _openCampusPicker(context),
      );
    }
    final settings = AppScope.of(context).settingsRepository;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final memos = settings.dormEnergyMemos;
        List<DormEnergyMemo> roomsOf(DormEnergyCampus campus) => [
          for (final memo in memos)
            if (memo.campus == campus) memo,
        ];

        return Scaffold(
          appBar: AppBar(
            title: const Text('宿舍电费'),
            backgroundColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              _CampusCard(
                icon: Icons.location_city_rounded,
                title: '南京校区',
                rooms: roomsOf(DormEnergyCampus.nanjing),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NanjingDormEnergyPage(),
                  ),
                ),
                onAdd: () => _addNanjingRoom(context),
                onRemove: (memo) => _removeRoom(context, memo),
              ),
              const SizedBox(height: 12),
              _CampusCard(
                icon: Icons.sailing_rounded,
                title: '江阴校区',
                rooms: roomsOf(DormEnergyCampus.jiangyin),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const JiangyinDormEnergyPage(),
                  ),
                ),
                onAdd: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const JiangyinDormEnergyPage(
                      startAdding: true,
                    ),
                  ),
                ),
                onRemove: (memo) => _removeRoom(context, memo),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 南京校区的「添加宿舍」：直接打开南京页，用户在那里选房间。
  Future<void> _addNanjingRoom(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NanjingDormEnergyPage()),
    );
  }

  /// 从个人页列表移除一间；南京还要保留「已查到过」标记不变。
  Future<void> _removeRoom(
    BuildContext context,
    DormEnergyMemo memo,
  ) async {
    final settings = AppScope.of(context).settingsRepository;
    await settings.removeDormEnergyMemo(memo.storageIdentity);
    if (memo.campus == DormEnergyCampus.jiangyin) {
      // 移除的是当前记住的江阴房号时，把记住的房号清掉，下次进江阴回到输入态。
      final saved = settings.jiangyinDormRoom?.trim();
      if (saved != null && saved == memo.key) {
        await settings.setJiangyinDormRoom(null);
      }
    }
    if (!context.mounted) return;
    unawaited(AppScope.of(context).syncBackgroundSchedule());
  }
}

/// 校区卡：标题、已绑定宿舍逐行（可删除），底部「添加宿舍」。
class _CampusCard extends StatelessWidget {
  const _CampusCard({
    required this.icon,
    required this.title,
    required this.rooms,
    required this.onTap,
    required this.onAdd,
    required this.onRemove,
  });

  final IconData icon;
  final String title;
  final List<DormEnergyMemo> rooms;
  final VoidCallback onTap;
  final VoidCallback onAdd;
  final void Function(DormEnergyMemo memo) onRemove;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: accent, size: 23),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              ),
            ),
          ),
          if (rooms.isNotEmpty) ...[
            const Divider(height: 1),
            for (final memo in rooms)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        memo.summary,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '移除',
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textSecondary(context),
                      ),
                      onPressed: () => onRemove(memo),
                    ),
                  ],
                ),
              ),
          ],
          const Divider(height: 1),
          InkWell(
            onTap: onAdd,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, size: 18, color: accent),
                  const SizedBox(width: 4),
                  Text(
                    '添加宿舍',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 南京校区：读「我的房间」的剩余电量。
class NanjingDormEnergyPage extends StatefulWidget {
  const NanjingDormEnergyPage({super.key, this.onSwitchCampus});

  /// 直接进入本页时回到校区选择页的入口；为 null 时说明上一页就是校区选择页。
  final VoidCallback? onSwitchCampus;

  @override
  State<NanjingDormEnergyPage> createState() => _NanjingDormEnergyPageState();
}

class _NanjingDormEnergyPageState extends State<NanjingDormEnergyPage> {
  EcardEnergyService? _service;
  DormRoom? _room;
  DormReading? _reading;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  /// 当前房间是否已在一卡通平台绑定；未绑定但刚查过时仍留在本页。
  bool _remembered = false;

  /// 刚查完、还没决定是否记住的房间；用户离开本页时再询问。
  DormEnergyMemo? _pendingRemember;
  bool _handlingLeave = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service != null) return;
    final scope = AppScope.of(context);
    _service = EcardEnergyService(
      sessionPersistence: scope.sessionPersistence,
      diagnostics: scope.diagnostics,
    );
    _load();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final boundRoom = await service.loadBoundRoom();
      if (!mounted) return;
      // 用户明确选择「暂不记住」时，服务端没有绑定；刷新仍应保留刚查的房间，
      // 不能因为 loadBoundRoom 返回 null 就清空页面。
      final room = boundRoom ?? _room;
      if (room == null) {
        setState(() {
          _room = null;
          _reading = null;
          _remembered = false;
          _loading = false;
        });
        return;
      }
      final reading = await service.loadReading(room);
      if (!mounted) return;
      setState(() {
        _room = room;
        _reading = reading;
        _remembered = boundRoom != null;
        _loading = false;
      });
      // 南京房间绑在一卡通服务端，本机只记「成功查到过」：下次点击
      // 「宿舍电费」时就能按这个标记直接进入南京页。
      unawaited(_rememberNanjingQuery());
      final memo = DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: DormEnergyCampus.nanjingRoomLabel(
          buildingLabel: _labelForRoom(room.building),
          roomLabel: room.roomLabel,
        ),
        balance: reading.balanceKwh,
        key: DormEnergyMemo.nanjingKey(room),
      );
      // 只刷新已添加过的房间；没添加过的不在这里自动写入，留给离开时的确认。
      final settings = AppScope.of(context).settingsRepository;
      final added = settings.dormEnergyMemos.any(
        (item) => item.roomIdentity == memo.roomIdentity,
      );
      if (added) {
        await settings.upsertDormEnergyMemo(memo);
      } else if (mounted && _pendingRemember == null) {
        setState(() => _pendingRemember = memo);
      }
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '读取失败：$error';
        _loading = false;
      });
    }
  }

  Future<void> _pickRoom() async {
    final service = _service;
    if (service == null) return;
    final picked = await Navigator.of(context).push<DormRoom>(
      MaterialPageRoute<DormRoom>(
        builder: (_) => _DormRoomPickerPage(service: service),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      // 先只查询、不绑定：用户选择「记住」后才在一卡通平台绑定。
      final reading = await service.loadReading(picked);
      if (!mounted) return;
      final memo = DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: DormEnergyCampus.nanjingRoomLabel(
          buildingLabel: _labelForRoom(picked.building),
          roomLabel: picked.roomLabel,
        ),
        balance: reading.balanceKwh,
        key: DormEnergyMemo.nanjingKey(picked),
      );
      setState(() {
        _room = picked;
        _reading = reading;
        _remembered = false;
        _error = null;
        _loading = false;
        _busy = false;
      });
      unawaited(_rememberNanjingQuery());
      // 查到房间后立即写入摘要，个人页无需等到离开页面点「添加」才显示。
      unawaited(_rememberNanjingMemo(memo));
      setState(() => _pendingRemember = memo);
      // 是否记住留到离开页面时再问，避免刚看到余额就被弹窗打断。
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rememberNanjingQuery() async {
    if (!mounted) return;
    try {
      await AppScope.of(context).settingsRepository.setNanjingDormKnown(true);
    } catch (_) {
      // 默认校区只是便利项，写档失败不影响本次查询结果。
    }
  }

  /// 把当前查到的房间写进个人页摘要；失败不影响本页展示。
  Future<void> _rememberNanjingMemo(DormEnergyMemo memo) async {
    if (!mounted) return;
    try {
      final settings = AppScope.of(context).settingsRepository;
      await settings.upsertDormEnergyMemo(memo);
    } catch (_) {
      // 摘要只是个人页的展示缓存，写档失败不打断查询结果。
    }
  }

  /// 服务端值形如 `270&27舍 孝陵卫校区`，取 `&` 后的展示名。
  String _labelForRoom(String raw) {
    final index = raw.indexOf('&');
    return index < 0 ? raw : raw.substring(index + 1);
  }

  /// 选一间南京宿舍加入个人页列表。
  Future<void> _addAnotherRoom() async {
    final service = _service;
    if (service == null) return;
    final picked = await Navigator.of(context).push<DormRoom>(
      MaterialPageRoute<DormRoom>(
        builder: (_) => _DormRoomPickerPage(service: service),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final reading = await service.loadReading(picked);
      if (!mounted) return;
      final settings = AppScope.of(context).settingsRepository;
      final memo = DormEnergyMemo(
        campus: DormEnergyCampus.nanjing,
        roomLabel: DormEnergyCampus.nanjingRoomLabel(
          buildingLabel: _labelForRoom(picked.building),
          roomLabel: picked.roomLabel,
        ),
        balance: reading.balanceKwh,
        key: DormEnergyMemo.nanjingKey(picked),
      );
      await settings.upsertDormEnergyMemo(memo);
      unawaited(_rememberNanjingQuery());
      if (mounted) unawaited(AppScope.of(context).syncBackgroundSchedule());
      if (!mounted) return;
      _toast('已添加到个人页面');
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } catch (error) {
      if (!mounted) return;
      _toast('添加失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 离开页面时询问是否记住；选「记住」才在一卡通平台绑定。
  Future<void> _handleLeave({bool switchCampus = false}) async {
    if (_handlingLeave) return;
    final memo = _pendingRemember;
    final room = _room;
    if (memo == null || room == null) {
      _popAfterLeave(switchCampus: switchCampus);
      return;
    }
    _handlingLeave = true;
    try {
      final remember = await askRememberDormEnergy(context, memo: memo);
      if (!mounted) return;
      if (remember) {
        final service = _service;
        if (service == null) return;
        setState(() => _busy = true);
        try {
          await service.bindRoom(room);
          if (!mounted) return;
          await AppScope.of(context).settingsRepository
              .upsertDormEnergyMemo(memo);
          if (!mounted) return;
          setState(() => _remembered = true);
          unawaited(AppScope.of(context).syncBackgroundSchedule());
          _toast('已添加到个人页面');
        } on DormEnergyException catch (error) {
          if (!mounted) return;
          _toast(error.message);
          return;
        } catch (error) {
          if (!mounted) return;
          _toast('添加失败：$error');
          return;
        } finally {
          if (mounted) setState(() => _busy = false);
        }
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

  Future<void> _unbind() async {
    final service = _service;
    if (service == null) return;
    final settings = AppScope.of(context).settingsRepository;
    final room = _room;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('解除绑定'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('解除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await service.unbindRoom();
      await settings.setNanjingDormKnown(false);
      if (room != null) {
        final memo = DormEnergyMemo(
          campus: DormEnergyCampus.nanjing,
          roomLabel: DormEnergyCampus.nanjingRoomLabel(
            buildingLabel: _labelForRoom(room.building),
            roomLabel: room.roomLabel,
          ),
          balance: null,
          key: DormEnergyMemo.nanjingKey(room),
        );
        await settings.removeDormEnergyMemo(memo.storageIdentity);
      }
      if (!mounted) return;
      if (settings.dormEnergyMemos.any(
        (memo) => memo.campus == DormEnergyCampus.nanjing,
      )) {
        unawaited(AppScope.of(context).syncBackgroundSchedule());
      }
      setState(() {
        _room = null;
        _reading = null;
        _remembered = false;
        _pendingRemember = null;
      });
      _toast('已解除绑定');
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 拼接带票据的缴费地址，交给系统浏览器打开。
  ///
  /// 票据写在 URL 里，浏览器地址栏与历史记录都能看到；换来的免登录直达缴费页。
  /// 这里不把 URL 写进日志，也不落地保存。
  Future<void> _openPayment() async {
    final service = _service;
    if (service == null) return;
    setState(() => _busy = true);
    try {
      final token = await service.ensureToken();
      final ok = await ExternalLinkService().open(
        Uri.parse(EcardEnergyService.paymentUrl(token)),
      );
      if (!mounted) return;
      if (!ok) _toast('没有打开浏览器，请允许应用打开外部链接');
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _pendingRemember == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('宿舍电费'),
          backgroundColor: Colors.transparent,
          actions: [
            if (_room != null && AppRefreshView.showExplicitRefreshAction)
              IconButton(
                tooltip: '刷新',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (value) {
                switch (value) {
                  case 'refresh':
                    if (!_busy) _load();
                  case 'switch':
                    _handleSwitchCampus();
                }
              },
              itemBuilder: (context) => [
                if (_room == null ||
                    !AppRefreshView.showExplicitRefreshAction)
                  const PopupMenuItem(value: 'refresh', child: Text('刷新')),
                const PopupMenuItem(value: 'switch', child: Text('切换校区')),
              ],
            ),
          ],
        ),
        body: AppRefreshView(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + bottomSafePadding(context),
            ),
            children: [
              if (_loading)
                const _LoadingBlock()
              else if (_error != null)
                _ErrorBlock(message: _error!, onRetry: _load)
              else if (_room == null)
                _EmptyBlock(onPick: _busy ? null : _pickRoom)
              else
                ..._buildReading(context),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildReading(BuildContext context) {
    final room = _room!;
    final reading = _reading;
    return [
      _BalanceCard(room: room, reading: reading),
      const SizedBox(height: 12),
      _ActionRow(
        busy: _busy,
        showUnbind: _remembered,
        onChangeRoom: _pickRoom,
        onAddRoom: _addAnotherRoom,
        onUnbind: _unbind,
        onPay: _openPayment,
      ),
      const SizedBox(height: 16),
      const DormEnergyNotes(),
    ];
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.room, required this.reading});

  final DormRoom room;
  final DormReading? reading;

  @override
  Widget build(BuildContext context) {
    final balance = reading?.balanceKwh;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            room.title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            room.address,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 18),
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
                balance == null ? '--' : _formatKwh(balance),
                style: TextStyle(
                  fontSize: 34,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '度',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _subtitle(reading),
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary(context),
            ),
          ),
          if (balance == null && (reading?.rawText.isNotEmpty ?? false)) ...[
            const SizedBox(height: 10),
            Text(
              reading!.rawText,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textPrimary(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _subtitle(DormReading? reading) {
    if (reading == null) return '正在读取抄表记录';
    if (reading.balanceKwh == null) return '抄表数据暂不可读';
    final time = _shortTime(reading.readAt);
    if (time.isEmpty) return '抄表时间未知';
    return '抄表时间 $time';
  }

  static String _shortTime(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(parsed.month)}-${two(parsed.day)} '
        '${two(parsed.hour)}:${two(parsed.minute)}';
  }
}

String _formatKwh(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.busy,
    required this.showUnbind,
    required this.onChangeRoom,
    required this.onAddRoom,
    required this.onUnbind,
    required this.onPay,
  });

  final bool busy;
  final bool showUnbind;
  final VoidCallback onChangeRoom;
  final VoidCallback onAddRoom;
  final VoidCallback onUnbind;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: busy ? null : onPay,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('充值电费'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: busy ? null : onChangeRoom,
                child: const Text('更换宿舍'),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: busy ? null : onAddRoom,
                child: const Text('添加宿舍'),
              ),
            ),
            if (showUnbind)
              Expanded(
                child: TextButton(
                  onPressed: busy ? null : onUnbind,
                  child: const Text('解除绑定'),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(height: 14),
          Text(
            '正在读取电费',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 20,
                color: colors.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onRetry, child: const Text('重试')),
          ),
        ],
      ),
    );
  }
}

class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock({required this.onPick});

  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.bolt_rounded,
      title: '还没有绑定宿舍',
      // 本页的余额卡、提示条都没有阴影，空态跟着走平面。
      elevated: false,
      actions: <Widget>[
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onPick, child: const Text('选择宿舍')),
        ),
      ],
    );
  }
}

/// 四级选择：校区 → 楼栋 → 楼层 → 房间。
class _DormRoomPickerPage extends StatefulWidget {
  const _DormRoomPickerPage({required this.service});

  final EcardEnergyService service;

  @override
  State<_DormRoomPickerPage> createState() => _DormRoomPickerPageState();
}

class _DormRoomPickerPageState extends State<_DormRoomPickerPage> {
  final Map<DormLevel, DormNode> _picked = {};
  List<DormNode> _nodes = const [];
  String? _error;
  bool _loading = true;

  DormLevel get _level {
    for (final level in DormLevel.values) {
      if (!_picked.containsKey(level)) return level;
    }
    return DormLevel.room;
  }

  @override
  void initState() {
    super.initState();
    _loadLevel();
  }

  Future<void> _loadLevel() async {
    setState(() {
      _loading = true;
      _error = null;
      _nodes = const [];
    });
    try {
      final selected = <String, String>{
        for (final entry in _picked.entries) entry.key.code: entry.value.value,
      };
      final nodes = await widget.service.loadNodes(_level, selected: selected);
      if (!mounted) return;
      setState(() {
        _nodes = nodes;
        _loading = false;
      });
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '读取失败：$error';
        _loading = false;
      });
    }
  }

  void _select(DormNode node) {
    final level = _level;
    setState(() => _picked[level] = node);
    if (level == DormLevel.room) {
      Navigator.of(context).pop(_currentRoom());
      return;
    }
    _loadLevel();
  }

  void _back() {
    if (_picked.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    // 退回上一级：去掉已选里层级最深的那一项。
    final deepest = _picked.keys.reduce((a, b) => a.index0 >= b.index0 ? a : b);
    setState(() => _picked.remove(deepest));
    _loadLevel();
  }

  DormRoom _currentRoom() => DormRoom(
    campus: _picked[DormLevel.campus]?.value ?? '',
    building: _picked[DormLevel.building]?.value ?? '',
    floor: _picked[DormLevel.floor]?.value ?? '',
    room: _picked[DormLevel.room]?.value ?? '',
  );

  String get _title {
    switch (_level) {
      case DormLevel.campus:
        return '选择校区';
      case DormLevel.building:
        return '选择楼栋';
      case DormLevel.floor:
        return '选择楼层';
      case DormLevel.room:
        return '选择房间';
    }
  }

  @override
  Widget build(BuildContext context) {
    final trail = [
      for (final level in DormLevel.values)
        if (_picked[level] != null) _picked[level]!.label,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        backgroundColor: Colors.transparent,
        leading: IconButton(
          onPressed: _back,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                trail.join(' · '),
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  )
                : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: _ErrorBlock(message: _error!, onRetry: _loadLevel),
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      16 + bottomSafePadding(context),
                    ),
                    itemCount: _nodes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final node = _nodes[index];
                      return Material(
                        color: AppColors.card(context),
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _select(node),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    node.label,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: AppColors.textSecondary(context),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
