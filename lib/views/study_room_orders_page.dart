import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../models/study_room.dart';
import '../services/study_room_service.dart';
import '../widgets/bottom_safe_area.dart';

/// 我的研讨室预约：撤销未开始的、签退进行中的。
class StudyRoomOrdersPage extends StatefulWidget {
  const StudyRoomOrdersPage({super.key, required this.service});

  final StudyRoomService service;

  @override
  State<StudyRoomOrdersPage> createState() => _StudyRoomOrdersPageState();
}

class _StudyRoomOrdersPageState extends State<StudyRoomOrdersPage> {
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;
  List<StudyRoomOrder> _orders = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    try {
      final orders = await widget.service.myOrders();
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _error = null;
      });
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancel(StudyRoomOrder order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('撤销预约'),
        content: Text(
          '将撤销「${order.roomName}」的预约。\n\n'
          '注意：撤销**不会**退还今天的预约次数，撤销后今天不能再约。',
          style: const TextStyle(fontSize: 13, height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('保留预约'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认撤销'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final result = await widget.service.cancel([order.id]);
      if (!mounted) return;
      _changed = true;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(result.ok ? '已撤销' : '撤销失败：${result.message}'),
          ),
        );
      await _refresh();
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkout() async {
    setState(() => _busy = true);
    try {
      final result = await widget.service.checkout();
      if (!mounted) return;
      _changed = true;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(result.ok ? '签退成功' : result.message),
          ),
        );
      await _refresh();
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        appBar: AppBar(
          title: const Text('我的预约'),
          backgroundColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : () => unawaited(_refresh()),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final secondary = AppColors.textSecondary(context);
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => unawaited(_refresh()),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available_outlined, size: 40, color: secondary),
            const SizedBox(height: 12),
            Text(
              '还没有预约记录',
              style: TextStyle(fontSize: 13.5, color: secondary),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottomSafePadding(context)),
        itemCount: _orders.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => _orderCard(context, _orders[index]),
      ),
    );
  }

  Widget _orderCard(BuildContext context, StudyRoomOrder order) {
    final secondary = AppColors.textSecondary(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  order.roomName.isEmpty ? '研讨室' : order.roomName,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentTint(context),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  order.status,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentDeep(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_short(order.startAt)} ~ ${_short(order.endAt)}',
            style: TextStyle(fontSize: 12.5, color: secondary),
          ),
          if (order.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '用途：${order.note}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: secondary),
            ),
          ],
          if (order.canCancel || order.canCheckout) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (order.canCancel)
                  OutlinedButton(
                    onPressed: _busy ? null : () => unawaited(_cancel(order)),
                    child: const Text('撤销预约'),
                  ),
                if (order.canCheckout) ...[
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _busy ? null : () => unawaited(_checkout()),
                    child: const Text('签退'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// `2026/11/18 14:00:00` → `11-18 14:00`。
  String _short(String raw) {
    final match = RegExp(
      r'(\d{4})/(\d{1,2})/(\d{1,2})\s+(\d{1,2}):(\d{2})',
    ).firstMatch(raw);
    if (match == null) return raw;
    final month = match.group(2)!.padLeft(2, '0');
    final day = match.group(3)!.padLeft(2, '0');
    final hour = match.group(4)!.padLeft(2, '0');
    return '$month-$day $hour:${match.group(5)}';
  }
}
