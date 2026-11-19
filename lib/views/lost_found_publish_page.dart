import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_colors.dart';
import '../app/app_scope.dart';
import '../models/lost_found_item.dart';
import '../viewmodels/lost_found_view_model.dart';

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

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 统一的输入框外观：填充底色、无边框、聚焦时主色描边。
  ///
  /// 与项目其它页面一致——不再用 OutlineInputBorder 的硬方框。
  InputDecoration _field(
    String label, {
    String? hint,
    String? helper,
    Widget? suffix,
  }) {
    final secondary = AppColors.textSecondary(context);
    final radius = BorderRadius.circular(12);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: radius,
      borderSide: color == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: color, width: width),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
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
      helperStyle: TextStyle(fontSize: 11, height: 1.4, color: secondary),
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(Colors.transparent, 0),
      enabledBorder: border(Colors.transparent, 0),
      focusedBorder: border(AppColors.accentDeep(context), 1.2),
      errorBorder: border(const Color(0xFFB42318), 1),
      focusedErrorBorder: border(const Color(0xFFB42318), 1.2),
    );
  }

  /// 分区卡片：白底圆角，组内字段顺序排列。
  Widget _section({String? title, required List<Widget> children}) {
    final textPrimary = AppColors.textPrimary(context);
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

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final textPrimary = AppColors.textPrimary(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing == null ? '发布' : '编辑'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _section(
            children: [
              SegmentedButton<LostFoundType>(
                style: SegmentedButton.styleFrom(
                  backgroundColor: AppColors.cardSoft(context),
                  foregroundColor: textPrimary,
                  selectedBackgroundColor: AppColors.accentDeep(context).withValues(
                    alpha: 0.12,
                  ),
                  selectedForegroundColor: AppColors.accentDeep(context),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                segments: const [
                  ButtonSegment(
                    value: LostFoundType.lost,
                    label: Text('失物'),
                    icon: Icon(Icons.search_off_rounded, size: 17),
                  ),
                  ButtonSegment(
                    value: LostFoundType.found,
                    label: Text('招领'),
                    icon: Icon(Icons.volunteer_activism_outlined, size: 17),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (value) {
                  if (value.isEmpty) return;
                  setState(() {
                    _type = value.first;
                    _recomposeTitle();
                  });
                },
              ),
              Text(
                '失物：您自己丢了东西，希望找回\n招领：您捡到了别人的东西，等待失主认领',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.6,
                  color: secondary,
                ),
              ),
            ],
          ),
          _section(
            title: '基本信息',
            children: [
              TextField(
                controller: _campus,
                onChanged: (_) => setState(_recomposeTitle),
                decoration: _field(
                  '校区',
                  hint: '钟山 / 江阴，也可直接填其他校区',
                ),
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
                      selectedColor: AppColors.accentDeep(context).withValues(
                        alpha: 0.12,
                      ),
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
              TextField(
                controller: _place,
                onChanged: (_) => setState(_recomposeTitle),
                textInputAction: TextInputAction.next,
                decoration: _field(
                  '地点（可选）',
                  hint: '例如 二食堂、图书馆三楼',
                ),
              ),
              TextField(
                controller: _title,
                onChanged: (_) => setState(_recomposeTitle),
                textInputAction: TextInputAction.next,
                maxLength: 30,
                decoration: _field(
                  '物品 / 事项',
                  hint: '例如 学生证、黑色耳机、校园卡',
                ),
              ),
              TextField(
                controller: _finalTitle,
                onChanged: (_) => setState(() => _titleEdited = true),
                maxLength: 40,
                decoration: _field(
                  '标题',
                  helper: _titleEdited ? '已自定义，不再随上方变化' : '自动生成，可以直接修改',
                ),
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
                    label: const Text(
                      '恢复自动生成',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
          _section(
            title: '详情',
            children: [
              TextField(
                controller: _description,
                maxLines: 5,
                maxLength: 300,
                decoration: _field(
                  '详细描述',
                  hint: '写清颜色、特征、丢失或捡到的经过',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: _field('物品类型'),
                style: TextStyle(fontSize: 14, color: textPrimary),
                dropdownColor: AppColors.card(context),
                borderRadius: BorderRadius.circular(12),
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
          _section(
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
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _contactName,
                      decoration: _field('联系人'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: _contactType,
                      decoration: _field('类型'),
                      style: TextStyle(fontSize: 14, color: textPrimary),
                      dropdownColor: AppColors.card(context),
                      borderRadius: BorderRadius.circular(12),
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
              TextField(
                controller: _contactPhone,
                keyboardType: TextInputType.text,
                decoration: _field(
                  '联系方式',
                  hint: '手机号 / 微信号 / QQ / 邮箱',
                ),
              ),
              TextField(
                controller: _pickup,
                decoration: _field('领取地点'),
              ),
            ],
          ),
          _section(
            title: widget.editing == null ? '配图 可选' : '配图',
            children: [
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
                ),
            ],
          ),
          Text(
            '发布后可在学校失物招领页面看到；App 只做提交，不提供编辑与删除。',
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
                : Text(widget.editing == null ? '发布' : '保存'),
          ),
        ),
      ),
    );
  }
}
