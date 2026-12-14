import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/zxzx_consult.dart';
import '../viewmodels/zxzx_consult_view_model.dart';
import '../widgets/app_field.dart';
import '../widgets/app_form.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/app_toast.dart';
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
      _snack('请选择部门和类型');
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
    AppToast.show(context, message);
  }

  /// 与项目其它页面一致，圆角、描边与提示字号见 `widgets/app_field.dart`。
  InputDecoration _field(String label, {String? hint}) {
    return appFieldDecoration(
      context,
      labelText: label,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ).copyWith(counterText: '');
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
              AppFormSection(
                title: '部门与类型',
                children: [
                  Text(
                    _loadingDictionaries ? '正在加载部门和类型…' : '部门和类型暂时不可用，请重试。',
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
              AppFormSection(
                title: '部门与类型',
                children: [
                  _dropdown(
                    label: '部门',
                    value: _zoneId,
                    entries: zones,
                    onChanged: (value) => setState(() => _zoneId = value),
                  ),
                  _dropdown(
                    label: '类型',
                    value: _typeId,
                    entries: types,
                    onChanged: (value) => setState(() => _typeId = value),
                  ),
                ],
              ),
            AppFormSection(
              title: '问题',
              children: [
                AppTextField(
                  controller: _title,
                  labelText: '标题',
                  hintText: '一句话概括，20 字以内',
                  textInputAction: TextInputAction.next,
                  maxLength: 20,
                ),
                AppTextField(
                  controller: _content,
                  labelText: '问题内容',
                  hintText: '内容可能会被公开，切勿上传或发布隐私内容',
                  maxLines: 5,
                  maxLength: 200,
                ),
              ],
            ),
            if (_isComplaint)
              AppFormSection(
                title: '投诉补充信息',
                children: [
                  AppTextField(
                    controller: _complaintRequest,
                    labelText: '投诉诉求（必填）',
                    hintText: '请说明希望学校如何处理，例如整改、解释或联系核实',
                    maxLines: 4,
                    maxLength: 200,
                  ),
                ],
              ),
            AppFormSection(
              title: '联系方式 可选',
              children: [
                AppTextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  labelText: '联系方式（不会公开展示）',
                  hintText: '手机号，便于部门与你确认细节',
                ),
              ],
            ),
            AppFormSection(
              title: '配图 可选（最多 $_maxImages 张）',
              children: [
                AppPhotoPicker(
                  images: [for (final image in _images) image.$1],
                  maxImages: _maxImages,
                  picking: _pickingImage,
                  onPick: _pickImage,
                  onRemove: (index) => setState(() => _images.removeAt(index)),
                  onTapImage: (index) => showImagePreview(
                    context,
                    bytes: _images[index].$1,
                    title: '配图 ${index + 1}',
                  ),
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: AppFormSubmitBar(
          label: '提交',
          submitting: _submitting,
          onPressed: _submit,
        ),
      ),
    );
  }
}
