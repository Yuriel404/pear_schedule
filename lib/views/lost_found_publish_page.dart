import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_colors.dart';
import '../app/app_dimens.dart';
import '../app/app_scope.dart';
import '../models/lost_found_item.dart';
import '../viewmodels/lost_found_view_model.dart';
import '../widgets/app_field.dart';
import '../widgets/app_form.dart';
import '../widgets/image_preview_dialog.dart';
import '../widgets/app_toast.dart';

/// 发布失物 / 招领。
///
/// 标题由「校区 + 类型 + 物品」自动拼接，描述**只放用户自己写的内容**，
/// 不再把表单字段拼成【】模板塞进去——那样用户想改描述时会被一堆标签缠住。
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

  /// 物品 / 事项的简述，最终会拼到标题尾部。
  final _title = TextEditingController();

  /// 最终提交的标题：默认自动拼接，用户改过之后以用户为准。
  final _finalTitle = TextEditingController();
  bool _titleEdited = false;

  final _description = TextEditingController();
  final _contactName = TextEditingController();
  final _contactPhone = TextEditingController();
  final _pickup = TextEditingController(text: '线下联系自取');

  /// 校区是自由文本：钟山 / 江阴 只作快捷填入，也允许写别处（如「无锡」）。
  ///
  /// 默认留空——校区属于必须由用户自己确认的信息，预填「钟山」会让
  /// 江阴校区的同学忘改就发出去。
  final _campus = TextEditingController();

  /// 丢失 / 捡到的具体地点，例如「二食堂」。留空就不进标题。
  final _place = TextEditingController();

  LostFoundType _type = LostFoundType.found;
  String _category = 'WP_QT';
  String _contactType = 'LXFS_SJ';

  /// 快捷填入的完整校区名：点了就直接用这个值，不做任何自动补全。
  static const _campusPresets = ['钟山校区', '江阴校区'];
  Uint8List? _imageBytes;
  String _imageName = 'image.jpg';
  bool _submitting = false;
  bool _pickingImage = false;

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
    // 打开就把默认标题填好，用户直接看到「钟山 招领」，再补物品名。
    _recomposeTitle();
    _loadUser();
  }

  /// 标题 = 校区 + 地点 + 动词 + 物品，例如「钟山校区二食堂丢失校园卡」。
  ///
  /// 中文不用空格分词，空缺的段落直接省略：
  /// 「钟山校区丢失校园卡」（无地点）、「二食堂捡到耳机」（无校区）。
  String get _composedTitle {
    final verb = _type == LostFoundType.found ? '捡到' : '丢失';
    return '${_campus.text.trim()}'
        '${_place.text.trim()}'
        '$verb'
        '${_title.text.trim()}';
  }

  /// 用户没手动改过标题时，让它跟随校区 / 类型 / 物品自动更新。
  void _recomposeTitle() {
    if (_titleEdited) return;
    final next = _composedTitle;
    if (_finalTitle.text == next) return;
    _finalTitle.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _selectType(LostFoundType type) {
    if (_type == type) return;
    setState(() {
      _type = type;
      _recomposeTitle();
    });
  }

  void _fillFromDetail(LostFoundDetail detail) {
    _type = widget.editingType ?? LostFoundType.found;
    final parsed = _splitTitle(detail.title);
    _campus.text = parsed.$1;
    _place.text = parsed.$2;
    _title.text = parsed.$3;
    // 编辑时保留原标题，不因为拆不出校区就改写它。
    _finalTitle.text = detail.title;
    _titleEdited = true;
    // 描述原样带回：它现在是用户自己写的内容，不该再被解析成字段。
    _description.text = detail.description;
    _contactName.text = detail.contactName;
    // 编辑时把存下来的国家码前缀剥掉，否则用户改完再发布会叠一层。
    _contactPhone.text = stripPhoneCountryPrefix(detail.contactPhone);
    _category = _categoryCodeOf(detail.categoryLabel);
  }

  /// 把「校区 类型 物品」拆回三段。
  ///
  /// 认不出校区时整串都当作物品名、校区留空让用户补：宁可空着，
  /// 也不要把物品名误当成校区。
  (String, String, String) _splitTitle(String raw) {
    var rest = raw.trim();
    var campus = '';
    for (final preset in _campusPresets) {
      if (rest.startsWith(preset)) {
        campus = preset;
        rest = rest.substring(preset.length);
        break;
      }
    }
    // 旧格式「校区 遗失 物品」与新格式「校区地点丢失物品」都在动词处切开：
    // 前面是地点，后面是物品名。
    for (final verb in const ['丢失', '捡到', '遗失', '招领']) {
      final index = rest.indexOf(verb);
      if (index < 0) continue;
      return (
        campus,
        rest.substring(0, index).trim(),
        rest.substring(index + verb.length).trim(),
      );
    }
    return (campus, '', rest.trim());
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
    _campus.dispose();
    _place.dispose();
    _finalTitle.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    try {
      final user = await _viewModel.fetchUser();
      if (!mounted) return;
      // 只预填姓名；手机号不回填——它会随发布内容全校公开。
      if (user.name.isNotEmpty) _contactName.text = user.name;
    } catch (_) {
      // 预填失败不影响手动填写。
    }
  }

  Future<void> _pickImage() async {
    if (_pickingImage) return;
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
        _imageBytes = bytes;
        _imageName = file.name.isEmpty ? 'image.jpg' : file.name;
      });
    } catch (_) {
      if (mounted) _snack('图片读取失败，请换一张重试');
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final title = _finalTitle.text.trim();
    final description = _description.text.trim();
    final name = _contactName.text.trim();
    final phone = _contactPhone.text.trim();
    if (_campus.text.trim().isEmpty) {
      _snack('请填写校区');
      return;
    }
    if (title.isEmpty) {
      _snack('请填写标题');
      return;
    }
    if (description.isEmpty || name.isEmpty || phone.isEmpty) {
      _snack('描述、联系人和联系方式都要填');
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
        description: description,
        categoryCode: _category,
        contactName: name,
        contactPhone: phone,
        contactType: _contactType,
        pickupPlace: _pickup.text.trim().isEmpty
            ? '线下联系自取'
            : _pickup.text.trim(),
        imageToken: token,
        wid: editing?.wid,
        // 编辑时带上原发布人，服务层会先校验归属再提交。
        ownerId: editing?.ownerId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _snack(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _snack(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing == null ? '发布' : '编辑'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          AppFormSection(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _PublishTypeCard(
                        icon: Icons.search_off_rounded,
                        title: '我丢了东西',
                        subtitle: '发布失物',
                        selected: _type == LostFoundType.lost,
                        onTap: () => _selectType(LostFoundType.lost),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _PublishTypeCard(
                        icon: Icons.volunteer_activism_outlined,
                        title: '我捡到了东西',
                        subtitle: '发布招领',
                        selected: _type == LostFoundType.found,
                        onTap: () => _selectType(LostFoundType.found),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          AppFormSection(
            title: '基本信息',
            children: [
              AppTextField(
                controller: _campus,
                labelText: '校区',
                hintText: '钟山 / 江阴，也可直接填其他校区',
                onChanged: (_) => setState(_recomposeTitle),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final preset in _campusPresets)
                    ChoiceChip(
                      label: Text(preset),
                      selected: _campus.text.trim() == preset,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.accentDeep(
                        context,
                      ).withValues(alpha: 0.12),
                      backgroundColor: AppColors.cardSoft(context),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _campus.text.trim() == preset
                            ? AppColors.accentDeep(context)
                            : secondary,
                      ),
                      side: BorderSide.none,
                      onSelected: (_) => setState(() {
                        _campus.text = preset;
                        _recomposeTitle();
                      }),
                    ),
                ],
              ),
              AppTextField(
                controller: _place,
                labelText: '地点（可选）',
                hintText: '例如 二食堂、图书馆三楼',
                onChanged: (_) => setState(_recomposeTitle),
                textInputAction: TextInputAction.next,
              ),
              AppTextField(
                controller: _title,
                labelText: '物品 / 事项',
                hintText: '例如 学生证、黑色耳机、校园卡',
                onChanged: (_) => setState(_recomposeTitle),
                textInputAction: TextInputAction.next,
                maxLength: 30,
              ),
              AppTextField(
                controller: _finalTitle,
                labelText: '标题',
                helperText: _titleEdited ? '已自定义，不再随上方变化' : '自动生成，可以直接修改',
                onChanged: (_) => setState(() => _titleEdited = true),
                maxLength: 40,
              ),
              if (_titleEdited)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      _titleEdited = false;
                      _recomposeTitle();
                    }),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text('恢复自动生成', style: TextStyle(fontSize: 12)),
                  ),
                ),
            ],
          ),
          AppFormSection(
            title: '详情',
            children: [
              AppTextField(
                controller: _description,
                labelText: '详细描述',
                hintText: '写清颜色、特征、丢失或捡到的经过',
                maxLines: 5,
                maxLength: 300,
              ),
              AppDropdownField<String>(
                value: _category,
                label: '物品类型',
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
            ],
          ),
          AppFormSection(
            title: '联系方式',
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: AppColors.cardSoft(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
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
                        '此内容全校公开可见，请谨慎填写',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AppFieldRow(
                children: [
                  Expanded(
                    flex: 3,
                    child: AppTextField(
                      controller: _contactName,
                      labelText: '联系人',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: AppDropdownField<String>(
                      value: _contactType,
                      label: '类型',
                      items: [
                        for (final item in _contactTypes)
                          DropdownMenuItem(
                            value: item.$1,
                            child: Text(item.$2),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _contactType = value);
                      },
                    ),
                  ),
                ],
              ),
              AppTextField(
                controller: _contactPhone,
                keyboardType: TextInputType.text,
                labelText: '联系方式',
                hintText: '手机号 / 微信号 / QQ / 邮箱',
              ),
              AppTextField(controller: _pickup, labelText: '领取地点'),
            ],
          ),
          AppFormSection(
            title: widget.editing == null ? '配图 可选' : '配图',
            children: [
              if (widget.editing != null)
                Text(
                  '编辑只修改文字，原图会保留。',
                  style: TextStyle(fontSize: 12, color: secondary),
                )
              else
                AppPhotoPicker(
                  images: _imageBytes == null ? const [] : [_imageBytes!],
                  maxImages: 1,
                  picking: _pickingImage,
                  onPick: _pickImage,
                  onRemove: (_) => setState(() => _imageBytes = null),
                  onTapImage: (_) => showImagePreview(
                    context,
                    bytes: _imageBytes,
                    title: '配图',
                  ),
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: AppFormSubmitBar(
        label: widget.editing == null ? '发布' : '保存',
        submitting: _submitting,
        onPressed: _submit,
      ),
    );
  }
}

/// 发布类型的两张自明选择卡。
///
/// 不再用「失物 / 招领 + 两行解释」：第一人称标题直接描述用户所处的情况，
/// 副标题只补充发布的是哪一类。整块可点，选中态用主色底 + 描边 + 对勾。
class _PublishTypeCard extends StatelessWidget {
  const _PublishTypeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentDeep(context);
    final secondary = AppColors.textSecondary(context);
    final textPrimary = AppColors.textPrimary(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '$title，$subtitle',
      child: Material(
        color: selected
            ? accent.withValues(alpha: 0.1)
            : AppColors.cardSoft(context),
        borderRadius: BorderRadius.circular(AppRadius.field),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.field),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.field),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.55)
                    : AppColors.divider(context),
                width: selected ? 1.2 : 0.8,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 20, color: accent),
                    const Spacer(),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 17,
                      color: selected ? accent : secondary,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
