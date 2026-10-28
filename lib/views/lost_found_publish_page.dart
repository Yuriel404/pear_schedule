import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/lost_found_item.dart';
import '../viewmodels/lost_found_view_model.dart';

/// 发布失物 / 招领。
///
/// 字段与学校移动端一致；联系方式固定带 `86-` 前缀由服务层补。图片可选，
/// 选了会先上传、绑定，再把 fileToken 作为 WPZP 提交。
class LostFoundPublishPage extends StatefulWidget {
  const LostFoundPublishPage({super.key, this.editing, this.editingType});

  /// 非空时进入编辑模式：预填原记录，提交时带 WID。
  final LostFoundDetail? editing;

  /// 编辑时的招领 / 失物类型（详情接口不返回 type）。
  final LostFoundType? editingType;

  @override
  State<LostFoundPublishPage> createState() => _LostFoundPublishPageState();
}

class _LostFoundPublishPageState extends State<LostFoundPublishPage> {
  late final LostFoundViewModel _viewModel = AppScope.of(context).lostFound;
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _contactName = TextEditingController();
  final _contactPhone = TextEditingController();
  final _pickup = TextEditingController(text: '线下联系自取');
  final _place = TextEditingController();
  final _time = TextEditingController();
  final _note = TextEditingController();

  LostFoundType _type = LostFoundType.found;
  String _category = 'WP_QT';
  String _contactType = 'LXFS_SJ';
  String _campus = '南京';

  static const _campuses = ['南京', '江阴', '其他'];
  Uint8List? _imageBytes;
  String _imageName = 'image.jpg';
  bool _submitting = false;

  static const _contactTypes = <(String, String)>[
    ('LXFS_SJ', '手机'),
    ('LXFS_WX', '微信'),
    ('LXFS_QQ', 'QQ'),
    ('LXFS_YX', '邮箱'),
  ];

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      _fillFromDetail(editing);
      return;
    }
    _time.text = _today();
    _loadUser();
  }

  String _today() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  void _fillFromDetail(LostFoundDetail detail) {
    _type = widget.editingType ?? LostFoundType.found;
    _title.text = detail.title;
    _contactName.text = detail.contactName;
    _contactPhone.text = detail.contactPhone.replaceFirst('86-', '');
    final parsed = _parseTemplate(detail.description);
    _description.text = parsed['详细描述'] ?? detail.description;
    _place.text = parsed['地点'] ?? '';
    _time.text = parsed['时间'] ?? _today();
    _note.text = parsed['补充说明'] ?? '';
    _campus = parsed['校区'] ?? '南京';
    _category = _categoryCodeOf(detail.categoryLabel);
  }

  /// 把发布时拼的【】模板拆回各字段；拆不出来时返回空表。
  Map<String, String> _parseTemplate(String text) {
    final result = <String, String>{};
    final matches = RegExp(
      r'【([^】]+)】([\s\S]*?)(?=【[^】]+】|$)',
    ).allMatches(text);
    for (final match in matches) {
      result[match.group(1)!.trim()] = match.group(2)!.trim();
    }
    return result;
  }

  String _categoryCodeOf(String label) {
    for (final category in LostFoundCategory.all) {
      if (category.label == label) return category.code;
    }
    return 'WP_QT';
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _contactName.dispose();
    _contactPhone.dispose();
    _pickup.dispose();
    _place.dispose();
    _time.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    try {
      final user = await _viewModel.fetchUser();
      if (!mounted) return;
      if (user.name.isNotEmpty) _contactName.text = user.name;
      if (user.phone.isNotEmpty) {
        _contactPhone.text = user.phone.replaceFirst('86-', '');
      }
    } catch (_) {
      // 预填失败不影响手动填写。
    }
  }

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() {
      _imageBytes = bytes;
      _imageName = file.name.isEmpty ? 'image.jpg' : file.name;
    });
  }

  /// 按学校常用模板拼完整描述，表单只负责收集各段。
  String _buildDescription() {
    final category = _type == LostFoundType.found ? '招领' : '寻物';
    final contact = [
      _contactName.text.trim(),
      _contactPhone.text.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    return [
      '【分类】$category',
      '【校区】$_campus',
      '【物品】${_title.text.trim()}',
      '【地点】${_place.text.trim()}',
      '【时间】${_time.text.trim()}',
      '【详细描述】',
      _description.text.trim(),
      if (contact.isNotEmpty) ...['【联系方式】', contact],
      if (_note.text.trim().isNotEmpty) ...['【补充说明】', _note.text.trim()],
    ].join('\n');
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _title.text.trim();
    final description = _description.text.trim();
    final name = _contactName.text.trim();
    final phone = _contactPhone.text.trim();
    if (title.isEmpty ||
        description.isEmpty ||
        _place.text.trim().isEmpty ||
        name.isEmpty ||
        phone.isEmpty) {
      _snack('标题、描述、地点、联系人和联系方式都要填');
      return;
    }
    setState(() => _submitting = true);
    try {
      final editing = widget.editing;
      String? token;
      // 编辑只改文字：不传 WPZP，服务端会保留原图。
      if (editing == null) {
        final bytes = _imageBytes;
        if (bytes != null) {
          token = await _viewModel.uploadImage(bytes, _imageName);
        }
      }
      await _viewModel.publish(
        type: _type,
        title: title,
        description: _buildDescription(),
        categoryCode: _category,
        contactName: name,
        contactPhone: phone,
        contactType: _contactType,
        pickupPlace: _pickup.text.trim().isEmpty
            ? '线下联系自取'
            : _pickup.text.trim(),
        imageToken: token,
        wid: editing?.wid,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _snack(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing == null ? '发布' : '编辑'),
        backgroundColor: Colors.transparent,
        actions: [
          TextButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.editing == null ? '提交' : '保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          SegmentedButton<LostFoundType>(
            segments: const [
              ButtonSegment(
                value: LostFoundType.found,
                label: Text('招领'),
                icon: Icon(Icons.volunteer_activism_outlined, size: 17),
              ),
              ButtonSegment(
                value: LostFoundType.lost,
                label: Text('失物'),
                icon: Icon(Icons.search_off_rounded, size: 17),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (value) {
              if (value.isEmpty) return;
              setState(() => _type = value.first);
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textInputAction: TextInputAction.next,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: '标题',
              hintText: '例如 学生证丢失',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _description,
            maxLines: 4,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: '物品描述',
              hintText: '写清颜色、特征、丢失或捡到的地点',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(
              labelText: '物品类型',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final category in LostFoundCategory.all)
                if (category.code != 'all')
                  DropdownMenuItem(
                    value: category.code,
                    child: Text(category.label),
                  ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _category = value);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _campus,
            decoration: const InputDecoration(
              labelText: '校区',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final campus in _campuses)
                DropdownMenuItem(value: campus, child: Text(campus)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _campus = value);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contactName,
                  decoration: const InputDecoration(
                    labelText: '联系人',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _contactType,
                  decoration: const InputDecoration(
                    labelText: '联系类型',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final item in _contactTypes)
                      DropdownMenuItem(value: item.$1, child: Text(item.$2)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _contactType = value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contactPhone,
            keyboardType: TextInputType.text,
            decoration: const InputDecoration(
              labelText: '联系方式',
              hintText: '手机号 / 微信号 / QQ / 邮箱',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _place,
                  decoration: const InputDecoration(
                    labelText: '地点',
                    hintText: '三教 402',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _time,
                  decoration: const InputDecoration(
                    labelText: '时间',
                    hintText: '2026-10-29',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pickup,
            decoration: const InputDecoration(
              labelText: '领取地点',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: '补充说明 选填',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.editing == null ? '配图 可选' : '配图',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          if (widget.editing != null)
            Text(
              '编辑只修改文字，原图会保留。',
              style: TextStyle(fontSize: 12, color: secondary),
            )
          else if (_imageBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                _imageBytes!,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                  label: const Text('换一张'),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _imageBytes = null),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('移除'),
                ),
              ],
            ),
          ] else
            OutlinedButton.icon(
              onPressed: _pickImage,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('选择图片'),
            ),
          const SizedBox(height: 16),
          Text(
            '发布后可在学校失物招领页面看到；App 只做提交，不提供编辑与删除。',
            style: TextStyle(fontSize: 11.5, color: secondary, height: 1.5),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('发布'),
          ),
        ],
      ),
    );
  }
}
