import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/zxzx_consult.dart';
import '../viewmodels/zxzx_consult_view_model.dart';
import '../widgets/wrapping_dropdown_form_field.dart';

/// 提问（发布咨询）。
///
/// 服务端限制：标题 ≤20 字、内容 ≤200 字、配图 ≤3 张。选择「投诉」类型时
/// 自动增加学校要求的处理诉求（`HOW_TODO`）字段并作为必填项提交。
class ZxzxConsultAskPage extends StatefulWidget {
  const ZxzxConsultAskPage({super.key});

  @override
  State<ZxzxConsultAskPage> createState() => _ZxzxConsultAskPageState();
}

class _ZxzxConsultAskPageState extends State<ZxzxConsultAskPage> {
  late final ZxzxConsultViewModel _viewModel = AppScope.of(context).zxzxConsult;
  final _title = TextEditingController();
  final _content = TextEditingController();
  final _phone = TextEditingController();
  final _complaintRequest = TextEditingController();

  String? _zoneId;
  String? _typeId;
  final List<(Uint8List, String)> _images = [];
  bool _submitting = false;
  bool _loadingDictionaries = false;
  bool _pickingImage = false;

  static const int _maxImages = 3;

  bool get _hasDraft =>
      _title.text.trim().isNotEmpty ||
      _content.text.trim().isNotEmpty ||
      _complaintRequest.text.trim().isNotEmpty ||
      _images.isNotEmpty;

  ZxzxConsultType? get _selectedType {
    final typeId = _typeId;
    if (typeId == null) return null;
    for (final type in _viewModel.types) {
      if (type.wid == typeId) return type;
    }
    return null;
  }

  bool get _isComplaint => _selectedType?.isComplaint ?? false;

  @override
  void initState() {
    super.initState();
    if (_viewModel.zones.isEmpty || _viewModel.types.isEmpty) {
      _reloadDictionaries();
    }
    _title.addListener(_onDraftChanged);
    _content.addListener(_onDraftChanged);
    _phone.addListener(_onDraftChanged);
    _complaintRequest.addListener(_onDraftChanged);
    _loadUser();
  }

  @override
  void dispose() {
    _title.removeListener(_onDraftChanged);
    _content.removeListener(_onDraftChanged);
    _phone.removeListener(_onDraftChanged);
    _complaintRequest.removeListener(_onDraftChanged);
    _title.dispose();
    _content.dispose();
    _phone.dispose();
    _complaintRequest.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _reloadDictionaries() async {
    if (_loadingDictionaries) return;
    setState(() => _loadingDictionaries = true);
    await _viewModel.reloadDictionaries();
    if (!mounted) return;
    setState(() => _loadingDictionaries = false);
  }

  Future<void> _loadUser() async {
    try {
      final user = await _viewModel.fetchUser();
      if (!mounted) return;
      // 手机号可留空：填了学校才能联系你，是否填由用户决定。
      if (_phone.text.isEmpty) {
        _phone.text = user.phone.replaceFirst(RegExp(r'^86-'), '');
      }
    } catch (_) {
      // 预填失败不影响手动填写。
    }
  }

  Future<void> _pickImage() async {
    if (_pickingImage || _images.length >= _maxImages) return;
    setState(() => _pickingImage = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _images.add((bytes, file.name.isEmpty ? 'image.jpg' : file.name));
      });
    } on PlatformException {
      if (mounted) _snack('无法读取相册，请检查系统的照片权限');
    } catch (_) {
      if (mounted) _snack('图片读取失败，请换一张重试');
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('放弃本次填写？'),
        content: const Text('已填写的标题、内容和配图都不会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续填写'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _handleBlockedPop() async {
    if (_submitting) {
      _snack('正在提交，完成前不能离开');
      return;
    }
    if (!_hasDraft) {
      Navigator.of(context).pop();
      return;
    }
    if (await _confirmDiscard() && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _title.text.trim();
    final content = _content.text.trim();
    if (_zoneId == null || _typeId == null) {
      _snack('请选择咨询区和咨询类型');
      return;
    }
    if (title.isEmpty || content.isEmpty) {
      _snack('标题和问题内容都要填');
      return;
    }
    final complaintRequest = _isComplaint ? _complaintRequest.text.trim() : '';
    if (_isComplaint && complaintRequest.isEmpty) {
      _snack('请填写投诉诉求或希望的处理方式');
      return;
    }
    setState(() => _submitting = true);
    try {
      await _viewModel.ask(
        title: title,
        content: content,
        zoneId: _zoneId!,
        typeId: _typeId!,
        phone: _phone.text.trim(),
        complaintRequest: complaintRequest,
        images: List.of(_images),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _snack(_viewModel.messageOf(error));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 统一的输入框外观：填充底色、无边框、聚焦时主色描边。
  InputDecoration _field(String label, {String? hint}) {
    final secondary = AppColors.textSecondary(context);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: color == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: color, width: width),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: AppColors.cardSoft(context),
      labelStyle: TextStyle(fontSize: 12.5, color: secondary),
      floatingLabelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.accentDeep(context),
      ),
      hintStyle: TextStyle(fontSize: 12.5, color: secondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(Colors.transparent, 0),
      enabledBorder: border(Colors.transparent, 0),
      focusedBorder: border(AppColors.accentDeep(context), 1.2),
    );
  }

  /// 分区卡片：白底圆角，组内字段顺序排列。
  Widget _section({String? title, required List<Widget> children}) {
    final textPrimary = AppColors.textPrimary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 10),
            ],
            for (var index = 0; index < children.length; index += 1) ...[
              if (index > 0) const SizedBox(height: 10),
              children[index],
            ],
          ],
        ),
      ),
    );
  }

  Widget _dropdown({
    required String label,
    required String? value,
    required List<({String wid, String name})> entries,
    required ValueChanged<String?> onChanged,
  }) {
    return WrappingDropdownFormField<String>(
      label: label,
      value: value,
      options: [
        for (final entry in entries) (value: entry.wid, label: entry.name),
      ],
      decoration: _field(label),
      dropdownColor: AppColors.dropdownSurface(context),
      onChanged: onChanged,
    );
  }

  Widget _counter(int current, int max) {
    return Text(
      '$current/$max',
      style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final zones = [
      for (final zone in _viewModel.zones) (wid: zone.wid, name: zone.name),
    ];
    final types = [
      for (final type in _viewModel.types) (wid: type.wid, name: type.name),
    ];
    return PopScope(
      canPop: !_submitting && !_hasDraft,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBlockedPop());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('提问'),
          backgroundColor: Colors.transparent,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (zones.isEmpty || types.isEmpty)
              _section(
                title: '咨询区与类型',
                children: [
                  Text(
                    _loadingDictionaries
                        ? '正在加载咨询区和类型…'
                        : '咨询区或类型没有加载出来，提交前需要先拿到它们。',
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                  if (!_loadingDictionaries)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _reloadDictionaries,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('重新加载'),
                      ),
                    ),
                ],
              )
            else
              _section(
                title: '咨询区与类型',
                children: [
                  _dropdown(
                    label: '咨询区（部门）',
                    value: _zoneId,
                    entries: zones,
                    onChanged: (value) => setState(() => _zoneId = value),
                  ),
                  _dropdown(
                    label: '咨询类型',
                    value: _typeId,
                    entries: types,
                    onChanged: (value) => setState(() => _typeId = value),
                  ),
                ],
              ),
            _section(
              title: '问题',
              children: [
                TextField(
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  maxLength: 20,
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => _counter(currentLength, 20),
                  decoration: _field('标题', hint: '一句话概括，20 字以内'),
                ),
                TextField(
                  controller: _content,
                  maxLines: 5,
                  maxLength: 200,
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => _counter(currentLength, 200),
                  decoration: _field('问题内容', hint: '写清时间、地点、事项经过'),
                ),
              ],
            ),
            if (_isComplaint)
              _section(
                title: '投诉补充信息',
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.accentTint(context).withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.assignment_outlined,
                          size: 18,
                          color: AppColors.accentDeep(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '投诉类型需要额外填写你的诉求。学校会把问题内容和'
                            '处理诉求一起交给受理部门。',
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.5,
                              color: AppColors.textSecondary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextField(
                    controller: _complaintRequest,
                    maxLines: 4,
                    maxLength: 200,
                    buildCounter:
                        (
                          context, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => _counter(currentLength, 200),
                    decoration: _field(
                      '投诉诉求',
                      hint: '请说明希望学校如何处理，例如整改、解释或联系核实',
                    ),
                  ),
                ],
              ),
            _section(
              title: '联系方式 可选',
              children: [
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: _field('手机号', hint: '便于部门与你确认细节'),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '咨询内容默认全校公开；手机号只提供给受理部门，不对外展示。',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            _section(
              title: '配图 可选（最多 $_maxImages 张）',
              children: [
                if (_images.isEmpty)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _pickImage,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accentDeep(context),
                        backgroundColor: AppColors.cardSoft(context),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 18,
                      ),
                      label: const Text('选择图片'),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var index = 0; index < _images.length; index += 1)
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.memory(
                                _images[index].$1,
                                width: 84,
                                height: 84,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: Semantics(
                                button: true,
                                label: '移除第 ${index + 1} 张配图',
                                child: IconButton(
                                  onPressed: () =>
                                      setState(() => _images.removeAt(index)),
                                  tooltip: '移除配图',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 32,
                                    height: 32,
                                  ),
                                  padding: const EdgeInsets.all(4),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black54,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (_images.length < _maxImages)
                        Semantics(
                          button: true,
                          label: '添加配图',
                          child: InkWell(
                            onTap: _pickingImage ? null : _pickImage,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                color: AppColors.cardSoft(context),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: _pickingImage
                                  ? const Center(
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      Icons.add_rounded,
                                      color: AppColors.textSecondary(context),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            Text(
              '提交后可在「我的咨询」里查看或删除。'
              '选择“投诉”时会额外提交处理诉求，字段会随类型自动切换。',
              style: TextStyle(fontSize: 11.5, color: secondary, height: 1.5),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentDeep(context),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('提交'),
            ),
          ),
        ),
      ),
    );
  }
}
