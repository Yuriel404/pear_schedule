import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/study_room.dart';
import '../services/study_room_service.dart';
import '../widgets/bottom_safe_area.dart';

/// 选时段、填用途、加组员，提交预约。
///
/// 规则（馆方）：至少 3 人（含申请人）、单次不超过 3 小时、用途必填。
/// 服务端还会校验"每天 1 次"，撤销也不退还次数。
class StudyRoomBookPage extends StatefulWidget {
  const StudyRoomBookPage({
    super.key,
    required this.service,
    required this.availability,
    required this.day,
  });

  final StudyRoomService service;
  final RoomDayState availability;
  final int day;

  @override
  State<StudyRoomBookPage> createState() => _StudyRoomBookPageState();
}

class _StudyRoomBookPageState extends State<StudyRoomBookPage> {
  final _purposeController = TextEditingController();
  final _memberController = TextEditingController();
  final List<StudyRoomMember> _members = [];

  String? _startCode;
  String? _endCode;
  bool _submitting = false;
  bool _searching = false;
  String? _hint;

  /// 学号边输边查：防抖计时器 + 已查到的结果缓存。
  ///
  /// 组员学号是 10 位数字，等用户点「添加」才知道对不对太慢；这里输入到 4 位
  /// 以上就自动查一次，查到姓名直接显示在输入框下面，点「添加」时复用结果，
  /// 不再发第二次请求。
  Timer? _memberDebounce;
  final Map<String, StudyRoomMember?> _memberCache = {};
  String? _previewCode;
  StudyRoomMember? _previewMember;
  bool _previewLoading = false;
  String? _previewError;

  @override
  void dispose() {
    _memberDebounce?.cancel();
    _purposeController.dispose();
    _memberController.dispose();
    super.dispose();
  }

  List<RoomSlot> get _slots => widget.availability.slots;

  int _toMinutes(String code) {
    final parts = code.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  List<String> get _startOptions =>
      [for (final slot in _slots) if (!slot.busy) slot.code];

  List<String> _endOptionsFor(String? start) {
    if (start == null) return const [];
    final index = _slots.indexWhere((slot) => slot.code == start);
    if (index < 0) return const [];
    final base = _toMinutes(start);
    final options = <String>[];
    for (var cursor = index + 1; cursor < _slots.length; cursor++) {
      final slot = _slots[cursor];
      if (slot.busy) break;
      final minutes = _toMinutes(slot.code) - base;
      if (minutes > StudyRoomService.maxDuration.inMinutes) break;
      options.add(slot.code);
    }
    return options;
  }

  /// 输入变化时触发：学号够长（10 位以上）就自动查一次，250ms 防抖。
  ///
  /// 阈值放在 10 位是有意的——4~9 位时查询必然查不到，边打字边闪红字比没有
  /// 提示更烦人。
  void _onMemberChanged(String value) {
    _memberDebounce?.cancel();
    final code = value.trim();
    if (code.length < 10) {
      setState(() {
        _previewCode = null;
        _previewMember = null;
        _previewError = null;
        _previewLoading = false;
      });
      return;
    }
    // 查过就直接给结果，连打字都不会卡。
    if (_memberCache.containsKey(code)) {
      final cached = _memberCache[code];
      setState(() {
        _previewCode = code;
        _previewMember = cached;
        _previewError = cached == null ? '找不到学号 $code' : null;
        _previewLoading = false;
      });
      return;
    }
    setState(() {
      _previewCode = code;
      _previewMember = null;
      _previewError = null;
      _previewLoading = true;
    });
    _memberDebounce = Timer(
      const Duration(milliseconds: 250),
      () => unawaited(_lookupMember(code)),
    );
  }

  Future<void> _lookupMember(String code) async {
    try {
      final member = await widget.service.findMember(code);
      _memberCache[code] = member;
      // 请求回来时用户可能已经改了几位，只认当前输入对应的结果。
      if (!mounted || _memberController.text.trim() != code) return;
      setState(() {
        _previewMember = member;
        _previewError = member == null ? '找不到学号 $code' : null;
        _previewLoading = false;
      });
    } on StudyRoomException catch (error) {
      if (!mounted || _memberController.text.trim() != code) return;
      setState(() {
        _previewError = error.message;
        _previewLoading = false;
      });
    } catch (error) {
      if (!mounted || _memberController.text.trim() != code) return;
      setState(() {
        _previewError = '$error';
        _previewLoading = false;
      });
    }
  }

  /// 把已经查到的成员加进列表。
  void _acceptMember(StudyRoomMember member) {
    setState(() {
      _members.add(member);
      _memberController.clear();
      _previewCode = null;
      _previewMember = null;
      _previewError = null;
      _previewLoading = false;
    });
  }

  Future<void> _addMember() async {
    final code = _memberController.text.trim();
    if (code.isEmpty) return;
    final self = AppScope.of(context).account.savedUsername?.trim() ?? '';
    if (code == self) {
      setState(() => _hint = '不能把自己加为组员');
      return;
    }
    if (_members.any((member) => member.code == code)) {
      setState(() => _hint = '该组员已在列表里');
      return;
    }
    if (_members.length >= widget.availability.room.maxMembers) {
      setState(() => _hint = '组员已达人数上限');
      return;
    }
    // 边输边查已经把结果拿回来了，直接复用，不再打一次请求。
    if (_previewCode == code && _previewMember != null) {
      _acceptMember(_previewMember!);
      return;
    }
    setState(() {
      _searching = true;
      _hint = null;
    });
    try {
      final member = await widget.service.findMember(code);
      _memberCache[code] = member;
      if (!mounted) return;
      if (member == null) {
        setState(() => _hint = '找不到学号 $code，请核对后重试');
        return;
      }
      _acceptMember(member);
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      setState(() => _hint = error.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// 学号输入框下方的即时预览：查到了显示姓名，查不到当场标红。
  Widget _buildMemberPreview(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    if (_previewLoading) {
      return Row(
        children: [
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
          const SizedBox(width: 6),
          Text(
            '查询中…',
            style: TextStyle(fontSize: 11.5, color: secondary),
          ),
        ],
      );
    }
    final error = _previewError;
    if (error != null) {
      final color = Theme.of(context).colorScheme.error;
      return Row(
        children: [
          Icon(Icons.error_outline, size: 14, color: color),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              error,
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ),
        ],
      );
    }
    final member = _previewMember!;
    return Row(
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 14,
          color: AppColors.accentDeep(context),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            '${member.name} · ${member.code}',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.textPrimary(context),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    final start = _startCode;
    final end = _endCode;
    final purpose = _purposeController.text.trim();
    final room = widget.availability.room;

    if (start == null || end == null) {
      setState(() => _hint = '请选择开始与结束时间');
      return;
    }
    if (purpose.isEmpty) {
      setState(() => _hint = '请填写用途，管理员会审核');
      return;
    }
    if (_members.length < room.minMembers) {
      setState(() => _hint = '该房间至少 ${room.minCount} 人，还需要 ${room.minMembers - _members.length} 位组员');
      return;
    }

    setState(() {
      _submitting = true;
      _hint = null;
    });
    try {
      final result = await widget.service.submitOrder(
        roomId: room.id,
        day: widget.day,
        begin: start,
        end: end,
        purpose: purpose,
        memberIds: [for (final member in _members) member.id],
      );
      if (!mounted) return;
      if (result.ok) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('预约成功')));
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _hint = _describe(result));
    } on StudyRoomException catch (error) {
      if (!mounted) return;
      setState(() => _hint = error.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _describe(StudyRoomResult result) {
    if (result.code == 4001042) {
      return '今天已经约过一次了（撤销也不退还次数），明天再来';
    }
    if (result.message.isNotEmpty) return result.message;
    return '预约失败，请稍后再试';
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.availability.room;
    final secondary = AppColors.textSecondary(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(room.name.isEmpty ? '预约研讨室' : room.name),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + bottomSafePadding(context)),
        children: [
          Text(
            '开放 ${widget.availability.openAt}–${widget.availability.closeAt}'
            ' · ${room.minCount}-${room.maxCount} 人 · 单次最长 3 小时',
            style: TextStyle(fontSize: 12, height: 1.5, color: secondary),
          ),
          const SizedBox(height: 14),
          _Section(
            title: '选择时间',
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _startCode,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '开始',
                      isDense: true,
                    ),
                    items: [
                      for (final code in _startOptions)
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _startCode = value;
                        _endCode = null;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _endCode,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: '结束',
                      isDense: true,
                    ),
                    items: [
                      for (final code in _endOptionsFor(_startCode))
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: _startCode == null
                        ? null
                        : (value) => setState(() => _endCode = value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: '用途',
            subtitle: '管理员会审核，请如实填写',
            child: TextField(
              controller: _purposeController,
              maxLength: 40,
              decoration: const InputDecoration(
                hintText: '例如：小组讨论课程作业',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: '组员',
            subtitle:
                '至少 ${room.minCount} 人（含你自己），最多 ${room.maxCount} 人',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _memberController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: '输入组员学号',
                          isDense: true,
                        ),
                        onChanged: _onMemberChanged,
                        onSubmitted: (_) => unawaited(_addMember()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _searching ? null : () => unawaited(_addMember()),
                      child: _searching
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('添加'),
                    ),
                  ],
                ),
                if (_previewLoading ||
                    _previewError != null ||
                    _previewMember != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 2),
                    child: _buildMemberPreview(context),
                  ),
                if (_members.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final member in _members)
                        InputChip(
                          label: Text('${member.name} ${member.code}'),
                          onDeleted: () =>
                              setState(() => _members.remove(member)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (_hint != null) ...[
            const SizedBox(height: 14),
            Text(
              _hint!,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _submitting ? null : () => unawaited(_submit()),
              child: _submitting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : const Text('提交预约'),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '预约成功后须在开始前 10 分钟至后 30 分钟内刷卡进入，'
            '使用完记得签退；未刷卡或未签退会记违约。',
            style: TextStyle(fontSize: 11, height: 1.55, color: secondary),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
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
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(context),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
