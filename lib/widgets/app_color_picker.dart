import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/course_color_sets.dart';
import 'app_dialog.dart';

/// 全应用统一的取色器：色相条 + 饱和度/明度面板 + HEX 手动输入。
///
/// 之前课程颜色走色轮、主题色走面板，两套实现各自维护同一件事，手感还不一样。
/// 现在只保留这一份：所有「选颜色」的入口都调 [showAppColorPicker]。
///
/// 返回值是**不透明**颜色（alpha 固定 FF）：课表卡片透出背景网格、主题 seed
/// 带透明度都会被后续计算忽略，留着只会制造误解。返回 `null` 表示取消。
Future<Color?> showAppColorPicker(
  BuildContext context, {
  required Color initial,
  String title = '自定义颜色',
}) {
  final picked = ValueNotifier<Color>(_opaque(initial));
  return showAppDialog<Color>(
    context: context,
    title: title,
    icon: Icons.colorize_rounded,
    showCloseButton: true,
    barrierDismissible: true,
    content: _ColorPickerBody(
      initial: initial,
      onChanged: (color) => picked.value = color,
    ),
    actions: [
      AppDialogAction(
        label: '取消',
        onPressed: () => Navigator.of(context).pop(),
      ),
      AppDialogAction(
        label: '使用此颜色',
        variant: AppDialogActionVariant.primary,
        onPressed: () => Navigator.of(context).pop(picked.value),
      ),
    ],
  ).whenComplete(picked.dispose);
}

Color _opaque(Color color) => Color(0xFF000000 | (color.toARGB32() & 0xFFFFFF));

String _hexOf(Color color) => '#${formatHexColor(color)}';

class _ColorPickerBody extends StatefulWidget {
  const _ColorPickerBody({required this.initial, required this.onChanged});

  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_ColorPickerBody> createState() => _ColorPickerBodyState();
}

class _ColorPickerBodyState extends State<_ColorPickerBody> {
  late HSVColor _hsv = _initialHsv();
  late final TextEditingController _hexController = TextEditingController(
    text: _hexOf(_opaque(widget.initial)),
  );
  final FocusNode _hexFocus = FocusNode();
  bool _hexInvalid = false;

  HSVColor _initialHsv() {
    final hsv = HSVColor.fromColor(_opaque(widget.initial));
    return HSVColor.fromAHSV(1, hsv.hue, hsv.saturation, hsv.value);
  }

  @override
  void initState() {
    super.initState();
    // 输入框拿到/失去焦点时同步一次：正在输入时不要被面板拖动覆盖掉，
    // 离开焦点时把非法输入纠正回当前颜色。
    _hexFocus.addListener(() {
      if (!_hexFocus.hasFocus) _commitHex();
    });
  }

  @override
  void dispose() {
    _hexController.dispose();
    _hexFocus.dispose();
    super.dispose();
  }

  Color get _color => _hsv.toColor();

  void _emit() => widget.onChanged(_color);

  void _setHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexInvalid = false;
    });
    // 用户没在编辑 HEX 时，跟着面板一起更新输入框。
    if (!_hexFocus.hasFocus) {
      _hexController.text = _hexOf(_color);
    }
    _emit();
  }

  void _setHue(double hue) => _setHsv(_hsv.withHue(hue));

  void _setSaturationValue(double saturation, double value) =>
      _setHsv(_hsv.withSaturation(saturation).withValue(value));

  /// 输入过程中只尝试解析，不把用户的原文改掉（否则删到一半就被填回去）。
  void _onHexChanged(String raw) {
    final parsed = _parseUserHex(raw);
    if (parsed == null) {
      setState(() => _hexInvalid = raw.trim().replaceAll('#', '').isNotEmpty);
      return;
    }
    final hsv = HSVColor.fromColor(parsed);
    setState(() {
      _hsv = HSVColor.fromAHSV(1, hsv.hue, hsv.saturation, hsv.value);
      _hexInvalid = false;
    });
    _emit();
  }

  /// 结束编辑时归一：合法就回写标准格式，非法就退回当前颜色。
  void _commitHex() {
    final parsed = _parseUserHex(_hexController.text);
    final text = _hexOf(parsed ?? _color);
    if (_hexController.text != text) {
      _hexController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    if (_hexInvalid) setState(() => _hexInvalid = false);
  }

  /// 接受 `#9A8AE6` / `9A8AE6` / `#9ae`，也接受从设计工具复制来的 8 位
  /// `FF9A8AE6`（丢掉 alpha，本应用不需要透明度）。
  Color? _parseUserHex(String raw) {
    var text = raw.trim().replaceAll('#', '').replaceAll(' ', '').toUpperCase();
    if (text.length == 8) text = text.substring(2);
    return parseHexColor(text);
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    final onColor = ThemeData.estimateBrightnessForColor(color) ==
            Brightness.dark
        ? Colors.white
        : Colors.black87;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 预览 + HEX 输入：色块用来确认"就是它"，输入框用来精确输入。
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.08),
                ),
              ),
              child: Icon(Icons.palette_outlined, size: 20, color: onColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _hexController,
                focusNode: _hexFocus,
                key: const Key('app_color_picker_hex'),
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: 'HEX',
                  hintText: 'RRGGBB',
                  isDense: true,
                  errorText: _hexInvalid ? '格式应为 RRGGBB' : null,
                  helperText: '可直接输入或粘贴，支持 #ABC 与 8 位 ARGB',
                  helperMaxLines: 2,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F#]')),
                  LengthLimitingTextInputFormatter(9),
                ],
                onChanged: _onHexChanged,
                onSubmitted: (_) => _commitHex(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SaturationValuePanel(
          hue: _hsv.hue,
          saturation: _hsv.saturation,
          value: _hsv.value,
          onChanged: _setSaturationValue,
        ),
        const SizedBox(height: 12),
        _HueStrip(hue: _hsv.hue, onChanged: _setHue),
      ],
    );
  }
}

/// 从已布局的 render object 读取控件实际宽度。
///
/// 不能用 LayoutBuilder：弹窗会在布局前算 intrinsic 尺寸，该阶段不允许
/// LayoutBuilder 存在（会抛异常）。
double _widthOf(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is RenderBox &&
      renderObject.hasSize &&
      renderObject.size.width > 0) {
    return renderObject.size.width;
  }
  return 300.0;
}

/// 色相条：点击或拖动选取 0–360 的色相。
class _HueStrip extends StatelessWidget {
  const _HueStrip({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  static const _height = 24.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('app_color_picker_hue'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (detail) =>
          onChanged(_hueAt(detail.localPosition.dx, _widthOf(context))),
      onPanUpdate: (detail) =>
          onChanged(_hueAt(detail.localPosition.dx, _widthOf(context))),
      child: CustomPaint(
        painter: _HueStripPainter(hue: hue),
        child: const SizedBox(width: double.infinity, height: _height),
      ),
    );
  }

  double _hueAt(double dx, double width) => (dx / width).clamp(0.0, 1.0) * 360;
}

class _HueStripPainter extends CustomPainter {
  const _HueStripPainter({required this.hue});

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFFF0000),
            Color(0xFFFFFF00),
            Color(0xFF00FF00),
            Color(0xFF00FFFF),
            Color(0xFF0000FF),
            Color(0xFFFF00FF),
            Color(0xFFFF0000),
          ],
        ).createShader(rect),
    );
    canvas.restore();

    final center = Offset(
      (hue / 360).clamp(0.0, 1.0) * size.width,
      size.height / 2,
    );
    final thumb = Rect.fromCircle(center: center, radius: 9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumb, const Radius.circular(9)),
      Paint()
        ..color = HSVColor.fromAHSV(1, hue, 1, 1).toColor()
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumb, const Radius.circular(9)),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _HueStripPainter old) => old.hue != hue;
}

/// 饱和度 / 明度面板：横轴饱和度 0→1，纵轴明度 1→0。
class _SaturationValuePanel extends StatelessWidget {
  const _SaturationValuePanel({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onChanged,
  });

  final double hue;
  final double saturation;
  final double value;
  final void Function(double saturation, double value) onChanged;

  static const _height = 160.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('app_color_picker_sv'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (detail) => _emit(detail.localPosition, _widthOf(context)),
      onPanUpdate: (detail) => _emit(detail.localPosition, _widthOf(context)),
      child: CustomPaint(
        painter: _SaturationValuePainter(
          hue: hue,
          saturation: saturation,
          value: value,
        ),
        child: const SizedBox(width: double.infinity, height: _height),
      ),
    );
  }

  void _emit(Offset position, double width) {
    onChanged(
      (position.dx / width).clamp(0.0, 1.0),
      (1 - position.dy / _height).clamp(0.0, 1.0),
    );
  }
}

class _SaturationValuePainter extends CustomPainter {
  const _SaturationValuePainter({
    required this.hue,
    required this.saturation,
    required this.value,
  });

  final double hue;
  final double saturation;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    canvas.drawRect(
      rect,
      Paint()..color = HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
    );
    // 先横向叠白（左饱和度最低），再纵向叠黑（下明度最低）。
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Colors.white, Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Colors.black],
        ).createShader(rect),
    );
    canvas.restore();

    final center = Offset(
      saturation.clamp(0.0, 1.0) * size.width,
      (1 - value.clamp(0.0, 1.0)) * size.height,
    );
    final thumbColor = HSVColor.fromAHSV(1, hue, saturation, value).toColor();
    canvas.drawCircle(center, 11, Paint()..color = thumbColor);
    canvas.drawCircle(
      center,
      11,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _SaturationValuePainter old) =>
      old.hue != hue || old.saturation != saturation || old.value != value;
}
