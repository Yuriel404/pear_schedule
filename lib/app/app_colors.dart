import 'package:flutter/material.dart';

import '../data/course_color_sets.dart';
import 'app_scope.dart';
import 'course_color_shading.dart';

class AppColors {
  static const primary = Color(0xFF9A8AE6);
  // #7F6DCE 在白底上的白字对比度只有 4.22:1（低于 WCAG AA 4.5:1），
  // 链接 / 强调文字的 3.89:1 同样不达标；整体压深一档到 #6F5CBF 后
  // 白字 5.29:1、白底上的文字 4.86:1，色相不变。
  static const primaryDeep = Color(0xFF6F5CBF);
  static const primaryTint = Color(0xFFE9E3FF);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// 主色。默认紫返回 1.1.8 的品牌紫；自定义主题色时跟随 `colorScheme.primary`。
  static Color accent(BuildContext context) {
    if (_hasCustomSeed(context)) return Theme.of(context).colorScheme.primary;
    return primary;
  }

  /// 深主色（按钮、链接、图标线条）。默认紫返回 1.1.8 的 [primaryDeep]。
  ///
  /// 不能直接用 `colorScheme.primary`：M3 会在浅色下取 tone 40，比原来的
  /// `#7F6DCE` 暗一大截，个人页的按钮和链接会明显「变了一个紫」。
  static Color accentDeep(BuildContext context) => accentDeepFor(
    Theme.of(context).colorScheme,
    customSeed: _hasCustomSeed(context),
  );

  /// [accentDeep] 的取值本体，供没有 [BuildContext] 的地方调用（同 [cardSoftFor]）。
  ///
  /// 深色模式下 `primaryDeep` 压在新压暗的淡底上几乎不可读（实测约 1.5:1），
  /// 改走 M3 dark `primary`（默认紫约 #CFC2FF），淡底按钮、提示图标与链接均跟随。
  static Color accentDeepFor(ColorScheme scheme, {required bool customSeed}) {
    if (scheme.brightness == Brightness.dark) return scheme.primary;
    return customSeed ? scheme.primary : primaryDeep;
  }

  /// 跟随当前主题色的浅色调，替代原先写死的 [primaryTint]。
  ///
  /// 自定义主题色时与应用中心图标底色共用一套低饱和减淡算法，避免出现
  /// M3 `primaryContainer` 那种鲜亮浅蓝；未设置主题色时保持默认紫原样。
  /// 深色主题下会压暗，保证配 M3 浅色 primary 文字仍可读。
  static Color accentTint(BuildContext context) => _secondarySurface(context);

  /// 用户是否设过自定义主题色。
  ///
  /// 默认紫必须和 1.1.8 完全一致：M3 从同一颗种子生成的 surface / onSurface
  /// 偏中性灰紫，和原来手写的「纯白卡片 + 紫黑字」明显不同，老用户一升级就会
  /// 觉得整块界面换了颜色。所以只有设过主题色时才走 colorScheme 派生。
  static bool _hasCustomSeed(BuildContext context) =>
      _themeSeedOrNull(context) != null;

  static Color card(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.surfaceContainerLow;
    }
    return isDark(context) ? const Color(0xFF322E48) : Colors.white;
  }

  static Color cardSoft(BuildContext context) => cardSoftFor(
    Theme.of(context).colorScheme,
    customSeed: _hasCustomSeed(context),
  );

  /// 三层表面语义：页面底 → 内容卡（low）→ 弹层/悬浮（high）。
  ///
  /// 内容卡保持与 [card] 同色，靠 0.5px 描边区分；弹层用略高一级的
  /// [dropdownSurface]，避免「所有卡片都浮着、没有层级」。
  static Color surfaceLow(BuildContext context) => card(context);

  static Color surfaceHigh(BuildContext context) => dropdownSurface(context);

  /// [cardSoft] 的取值本体，供没有 [BuildContext] 的地方（主题构建期）调用。
  ///
  /// 输入框的填充色与它同一取值，主题要在 `MaterialApp` 里一次性给出，那里拿不到
  /// context，只能按「是否设过主题色」把同一套取值复刻出来。放在这里是为了让
  /// 字面色值只存在一处，免得两边慢慢对不上。
  static Color cardSoftFor(ColorScheme scheme, {required bool customSeed}) {
    if (customSeed) return scheme.surfaceContainer;
    return scheme.brightness == Brightness.dark
        ? const Color(0xFF3B3655)
        : const Color(0xFFF7F4FF);
  }

  static Color navBackground(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.surfaceContainer;
    }
    return isDark(context) ? const Color(0xFF302C45) : Colors.white;
  }

  static Color textPrimary(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.onSurface;
    }
    return isDark(context) ? const Color(0xFFF7F4FF) : const Color(0xFF30264C);
  }

  static Color textSecondary(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.onSurfaceVariant;
    }
    // 原来的 #7E719C 在白卡上只有 4.44:1、浅卡片 4.09:1、页面底 3.70:1，
    // 都低于 WCAG AA 对小字要求的 4.5:1。降到 #665C7E 后分别是
    // 6.18:1、5.69:1、5.14:1，全部达标且留有余量。
    // 深色模式原值 #D2CBE8 在深底上是 8.56:1，不动。
    // 自定义主题色走 M3 的 onSurfaceVariant，不受这里影响。
    return isDark(context) ? const Color(0xFFD2CBE8) : const Color(0xFF665C7E);
  }

  static Color divider(BuildContext context) => dividerFor(
    Theme.of(context).colorScheme,
    customSeed: _hasCustomSeed(context),
  );

  /// [divider] 的取值本体，供没有 [BuildContext] 的地方调用（同 [cardSoftFor]）。
  static Color dividerFor(ColorScheme scheme, {required bool customSeed}) {
    if (customSeed) return scheme.outlineVariant;
    return scheme.brightness == Brightness.dark
        ? const Color(0xFF4B4566)
        : const Color(0xFFE7E0F6);
  }

  static Color shadow(BuildContext context) =>
      isDark(context) ? const Color(0x22000000) : const Color(0x120F172A);

  /// 品牌主按钮（FilledButton）的底色。
  ///
  /// 浅色用与 [accentDeep] 相同的品牌深紫；深色模式必须再压深一档，
  /// 因为深色主题下 `accentDeep` 仍是中紫，白字只有 4.22:1（实测按钮
  /// 在深色下像禁用）。这一档在白字下是 5.7:1。
  static Color accentButtonSurface(BuildContext context) =>
      isDark(context) ? const Color(0xFF6B56B9) : primaryDeep;

  /// 底部导航选中项的文字 / 图标颜色。
  ///
  /// 深色模式不能继续用 [accentDeep]：#7F6DCE 落在深紫灰的导航胶囊
  /// （#302C45）上只有约 2.5:1，而选中项底下还有一层淡色胶囊，实测更差。
  /// 深色改用比品牌紫浅一档的紫，保证选中态可读；浅色维持原值。
  static const navSelectedLight = primaryDeep;
  static const navSelectedDark = Color(0xFFC9BCFF);
  static Color navSelected(BuildContext context) =>
      isDark(context) ? navSelectedDark : navSelectedLight;

  /// 语义色：错误 / 危险（删除、失败、授权失效等）。
  ///
  /// 浅色与深色分成两个常量而不是直接取 `colorScheme.error`：默认紫主题下
  /// M3 派生出的 error 会跟着自定义 seed 一起变，而「红=出错」是跨主题的语义，
  /// 不该随品牌色漂移。这两个值都按 WCAG AA 正文 4.5:1 校过：
  /// 浅色 #B42318 on 白 ≈ 5.9:1、on cardSoft ≈ 5.6:1；深色 #FFB4AB on #322E48
  /// ≈ 7.7:1。改动前深色模式直接用 #B42318，在深底上只有约 2.2:1。
  static const dangerLight = Color(0xFFB42318);
  static const dangerDark = Color(0xFFFFB4AB);
  static Color danger(BuildContext context) =>
      isDark(context) ? dangerDark : dangerLight;

  /// 语义色：成功（通过、可用、已完成）。
  static const successLight = Color(0xFF2E7D32);
  static const successDark = Color(0xFF8FD9A8);
  static Color success(BuildContext context) =>
      isDark(context) ? successDark : successLight;

  /// 语义色：警告 / 待处理（超时、部分失败、待办中）。
  static const warningLight = Color(0xFFA15C00);
  static const warningDark = Color(0xFFFFC46B);
  static Color warning(BuildContext context) =>
      isDark(context) ? warningDark : warningLight;

  static Color placeholderTint(BuildContext context) => _secondarySurface(context);

  static Color dropdownSurface(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.surfaceContainerHigh;
    }
    return isDark(context) ? const Color(0xFF433D61) : const Color(0xFFF7F4FF);
  }

  /// 当前自定义主题色 seed；没有 AppScope（如脱离 App 的组件测试）时按
  /// 「未设置」处理，退化到默认紫色。颜色查询属于可以安全降级的展示逻辑。
  static int? _themeSeedOrNull(BuildContext context) =>
      AppScope.maybeOf(context)?.settings.themeSeedColor;

  /// 全局统一的淡底。默认紫沿用 1.1.8 的 `primaryTint`；
  /// 自定义主题色时才走应用图标同款减淡派生。
  ///
  /// 深色模式必须压暗：此前深色仍返回浅紫 #E9E3FF，压在它上面的
  /// textPrimary（#F7F4FF）只有约 1.1:1，分享码、成绩单高亮等淡底区块
  /// 在深色下几乎看不见字。这里和自定义主题色一样过一遍
  /// [darkCourseSurface]，落到深色卡片亮度带，同时色相仍取自当前主题色。
  static Color _secondarySurface(BuildContext context) {
    if (isDark(context)) {
      final seed = _themeSeedOrNull(context) ?? primary.toARGB32();
      return secondarySurfaceFromAccent(Color(seed), dark: true);
    }
    final seed = _themeSeedOrNull(context);
    if (seed == null) return primaryTint;
    return secondarySurfaceFromAccent(Color(seed), dark: false);
  }

  /// 应用中心入口图标块的统一底色。
  ///
  /// **默认紫色不受自定义主题色影响**：没设过主题色时沿用原品牌淡紫
  /// （浅色 `primaryTint`，深色按原配方叠在深底上）。用户选了自定义主题色
  /// 才从 seed 派生「主题色减淡」的淡底，让图标颜色明确跟着主题色走。
  static Color appIconBackground(BuildContext context) {
    final seed = _themeSeedOrNull(context);
    if (seed == null) {
      if (!isDark(context)) return primaryTint;
      return Color.alphaBlend(
        primaryTint.withValues(alpha: 0.16),
        const Color(0xFF433D61),
      );
    }
    return appIconTintFromAccent(Color(seed));
  }

  /// 应用中心入口图标的前景色（线条色），与统一底色配套。
  ///
  /// 默认紫色沿用原深紫；自定义主题色时从 seed 派生「主题色加深」的深线条。
  static Color appIconForeground(BuildContext context) {
    final seed = _themeSeedOrNull(context);
    if (seed == null) {
      if (!isDark(context)) return const Color(0xFF4B3B82);
      return Color.lerp(primaryTint, const Color(0xFFD8CDF8), 0.55)!;
    }
    return appIconInkFromAccent(Color(seed));
  }

  /// 顶部信息区（Hero）的底色。
  ///
  /// 默认紫取品牌紫的深一档 `#7561CB`：原先的 `#9988E6` 上白字只有 2.99:1，
  /// 姓名/状态这类 12–14px 小字在阳光下基本看不清。压到 `#7561CB` 后白字
  /// 4.85:1，色相不变，观感仍是品牌紫。自定义主题色时走同一条亮度派生。
  static Color heroSurface(BuildContext context) {
    final seed = _themeSeedOrNull(context);
    if (seed == null) {
      return isDark(context)
          ? const Color(0xFF6F61A8)
          : const Color(0xFF7561CB);
    }
    return heroSurfaceFromAccent(Color(seed), dark: isDark(context));
  }

  /// Hero 上的前景色（标题、图标、脚注）。
  ///
  /// 底色压在中深亮度带，正常是白字；主题色极亮时自动转深色兜底。
  static Color heroOnSurface(BuildContext context) =>
      onDarkCourseSurface(heroSurface(context));

  static Color scheduleOverlay(BuildContext context) {
    if (_hasCustomSeed(context)) {
      return Theme.of(context).colorScheme.surface.withValues(alpha: 0.55);
    }
    return isDark(context) ? const Color(0x84322E48) : const Color(0x8CFBF8FF);
  }

  static Color scheduleGridBackground(BuildContext context) {
    if (_hasCustomSeed(context)) return Theme.of(context).colorScheme.surface;
    return isDark(context) ? const Color(0xFF322E48) : const Color(0xFFFBF8FF);
  }

  /// 课程卡片底色。
  ///
  /// 顺序是：先按当前配色集把「基准色」解析成浅色主题下的实际颜色，如果这门课
  /// 被单独指定过颜色则直接用它；深色主题再统一过一遍 [darkCourseSurface]。
  ///
  /// 深色这一层以前是一张 40 项手写色表 + `alphaBlend` 兜底，表外的颜色（其它
  /// 配色集的色、自定义色）会变成发灰的低对比色块，和旁边卡片明显不是一族。
  /// 现在统一按目标亮度反解，任意色值都有稳定的对比度和可辨认的色相。
  static Color courseCardColor(
    BuildContext context,
    Color lightColor, {
    CourseColorSet? colorSet,
    int? customColorValue,
  }) {
    final mappedLightColor = customColorValue == null
        ? (colorSet == null
              ? lightColor
              : courseColorInSet(lightColor, colorSet))
        : Color(customColorValue);
    if (!isDark(context)) {
      return mappedLightColor;
    }
    return darkCourseSurface(mappedLightColor);
  }
}
