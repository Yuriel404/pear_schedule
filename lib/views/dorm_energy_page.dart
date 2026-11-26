import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/dorm_energy.dart';
import '../services/ecard_energy_service.dart';
import '../services/external_link_service.dart';
import '../widgets/bottom_safe_area.dart';
import 'jiangyin_dorm_energy_page.dart';

/// 宿舍电费：先选校区，再进各自的实现。
///
/// 南京走一卡通平台的电控数据（`docs/一卡通电费查询设计.md`）；
/// 江阴走宿舍电费系统 yff（`docs/宿舍电费yff接口探测.md`）。
class DormEnergyPage extends StatelessWidget {
  const DormEnergyPage({super.key});

  @override
  Widget build(BuildContext context) {
    AppScope.maybeOf(context)?.diagnostics.addAction('打开 宿舍电费');
    return Scaffold(
      appBar: AppBar(
        title: const Text('宿舍电费'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottomSafePadding(context)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
            child: Text(
              '选择校区。两个校区的电费由不同的系统管理。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          _CampusCard(
            icon: Icons.location_city_rounded,
            title: '南京校区',
            subtitle: '查看已绑定宿舍的剩余电量',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const NanjingDormEnergyPage(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _CampusCard(
            icon: Icons.sailing_rounded,
            title: '江阴校区',
            subtitle: '按宿舍号查询余额、用电与缴费记录',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const JiangyinDormEnergyPage(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CampusCard extends StatelessWidget {
  const _CampusCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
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
    );
  }
}

/// 南京校区：读「我的房间」的剩余电量。
class NanjingDormEnergyPage extends StatefulWidget {
  const NanjingDormEnergyPage({super.key});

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
      final room = await service.loadBoundRoom();
      if (!mounted) return;
      if (room == null) {
        setState(() {
          _room = null;
          _reading = null;
          _loading = false;
        });
        return;
      }
      final reading = await service.loadReading(room);
      if (!mounted) return;
      setState(() {
        _room = room;
        _reading = reading;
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
      await service.bindRoom(picked);
      if (!mounted) return;
      await _load();
    } on DormEnergyException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unbind() async {
    final service = _service;
    if (service == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('解除绑定'),
        content: const Text('解除后不会再显示这个宿舍的电量，重新绑定需要再选一次房间。'),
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
      if (!mounted) return;
      setState(() {
        _room = null;
        _reading = null;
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
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('宿舍电费'),
        backgroundColor: Colors.transparent,
        actions: [
          if (_room != null)
            IconButton(
              tooltip: '刷新',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: RefreshIndicator(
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
            if (kIsWeb) ...[
              const _NoticeCard(
                icon: Icons.public_off_rounded,
                title: '网页版不支持查询',
                message: '一卡通接口不允许跨站请求，请在应用内查看，或到浏览器打开学校缴费页。',
              ),
              const SizedBox(height: 14),
            ],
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
        onChangeRoom: _pickRoom,
        onUnbind: _unbind,
        onPay: _openPayment,
      ),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          '数据来自一卡通平台的抄表记录，仅供参考。充值请到一卡通平台完成，本页不代收款项。',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.6,
            color: AppColors.textSecondary(context),
          ),
        ),
      ),
    ];
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.room, required this.reading});

  final DormRoom room;
  final DormReading? reading;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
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
            room.location,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                balance == null ? '--' : _formatKwh(balance),
                style: TextStyle(
                  fontSize: 44,
                  height: 1.0,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '度',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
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
    required this.onChangeRoom,
    required this.onUnbind,
    required this.onPay,
  });

  final bool busy;
  final VoidCallback onChangeRoom;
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
    final accent = AppColors.accentDeep(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 22),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.bolt_rounded, color: accent, size: 28),
          ),
          const SizedBox(height: 16),
          Text(
            '还没有绑定宿舍',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '选择一次宿舍并绑定，之后进来就能直接看到剩余电量。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onPick,
              child: const Text('选择宿舍'),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.55,
                    color: AppColors.textSecondary(context),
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
      final nodes = await widget.service.loadNodes(
        _level,
        selected: selected,
      );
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
    final deepest = _picked.keys.reduce(
      (a, b) => a.index0 >= b.index0 ? a : b,
    );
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
