# 梨课程 UI/UX 审查报告

> 审查对象：`njust_schedule` 1.2.2+10126（基线 commit `66e6467`，2026-12-12）
> 审查范围：`lib/app`、`lib/views`、`lib/widgets` 共 117 个 UI 文件（约 2.3 MB Dart 源码）
> 审查方法：静态代码审查 + 设计令牌统计 + WCAG 对比度计算 + FlClash（`concord-net/FlClash` main，2026-12）源码与官方预览图对标
> 局限：未在真机/模拟器上批量截图，涉及「观感」的结论建议在 360dp / 412dp / 840dp 三档宽度复核；行号以基线 commit 为准，后续改动会漂移。

---

## 0. 结论摘要

**这套 UI 的主要问题不是「没有设计」，而是「设计系统只完成了一半」。**

项目里已经有一套相当完整的规范雏形：

- `AppColors` 把主题色、文字色、卡片色、课程色收在一处；
- `AppRadius` / `AppSpacing` / `AppElevation` 定义了圆角、间距、阴影；
- `MotionSpec` 定义了时长、曲线、页面转场与 reduced motion；
- `AppEmptyState`、`ListSkeleton`、`AppDialog`、`AppSectionCard`、`AppTextField` 都做过「统一多个页面手写实现」的尝试；
- `docs/主题与配色设计规范.md` 把红线写得比多数商业项目还清楚。

但这些规范**没有成为默认路径**。最直接的证据是采用率：

| 统一组件 / 规范 | 现有调用 | 绕过它的手写实现 | 说明 |
|---|---:|---:|---|
| `AppSectionCard` | 16 处 / 11 个页面 | 约 115 处直接写 `color: AppColors.card(context)` 的卡片 | 圆角 16/20/22/24/26 各自为政 |
| `AppTextField` / `appFieldDecoration` | 4 / 12 处 | 62 个 `TextField`、40 个手写 `OutlineInputBorder` | 登录框甚至还是 18 圆角 |
| `showAppDialog` / `AppDialog` | 4 / 0 处（仅内部使用） | 53 个 `AlertDialog` | 两套弹窗动效、圆角、按钮语义 |
| `PressScale` | 1 处（底部导航） | 79 个 `InkWell`、29 个 `GestureDetector` | 只有导航有「按下缩小」的物理感 |
| `MotionSpec` | 50 处引用 | 仍有散落的 220/240ms 动画硬编码，以及 900/2200ms 的反馈时长 | 规格存在，但未强制 |
| 字号令牌 | 不存在 | 950 处 `fontSize:`，28 种不同字号 | 只有 20 处用到 `textTheme` |

**一句话评价**：功能、文案、空态与异常恢复做得比多数同类校园 App 好；视觉与动效的完成度停留在「有规范、少数页面执行」，离 FlClash 那种「每一屏都像同一套系统长出来的」还有明显距离。

### 评分（相对成熟商业产品标准，不是相对同类校园 App）

| 维度 | 评分 | 判断依据 |
|---|---:|---|
| 视觉一致性 | 5.0 / 10 | 三套紫色并存、22 种圆角、28 种字号 |
| 品牌与风格 | 5.0 / 10 | 有品牌紫，但 Hero、按钮、FAB、开关不是同一套色 |
| 动效 | 3.5 / 10 | 有 `MotionSpec`，但共享元素、弹层连续性、数值动画基本缺席 |
| 人机交互 | 6.0 / 10 | 主流程顺、异常文案好；隐藏手势、状态丢失、点击区偏小拉低分数 |
| 无障碍 | 3.5 / 10 | 对比度系统性不达标、语义标签少、文本缩放未验证 |
| 大屏 / 自适应 | 2.0 / 10 | 桌面与平板只是「手机布局拉宽」，已有待办未实施 |
| 设计系统落地 | 4.0 / 10 | 令牌齐全，组件采用率低，缺少强制与回归测试 |
| **综合** | **4.1 / 10** | 简单平均，未加权；工程底子好，视觉执行与交互细节欠账多 |

### 最该先做的七件事

1. **修对比度**：深色底部导航选中态只有 **1.22:1**，浅色 Hero 白字 **2.99:1**，浅主色按钮 **2.94:1**。
2. **收敛成一套强调色**：`AppColors.primary` / `accentDeep` / `ColorScheme.primary` 目前是三种紫。
3. **给课表正文设下限**：手机竖屏下周课表正文只有 **7.5–8.5px**，中文几乎不可读。
4. **切 tab 不要销毁页面**：`AnimatedSwitcher` 让「日程/课表」临时状态、滚动位置、编辑态全部重置。
5. **把「回到本周」做成看得见的按钮**：现在只有双击底部「课表」这个隐藏手势。
6. **统一弹窗与底部弹层**：53 个 `AlertDialog` vs 4 个 `showAppDialog`，29 个 sheet 圆角 20/28/32 三种、0 个支持 snap。
7. **建立字号与字重阶梯**：950 处硬编码、w700 用了 271 次，中文小字加粗会糊成一团。

---

## 1. 对标基线：FlClash 2026 的设计语言

FlClash 是 Flutter 写的多平台代理客户端，产品类型与梨课程不同，但它在「Flutter 应用如何做得像成熟商业产品」这件事上，是一个很好的参照。以下事实来自其 README、`lib/` 源码与官方预览图（`snapshots/preview.png` / `preview-dark.png`）：

### 1.1 它做对了什么

| 维度 | FlClash 的做法 | 对梨课程的启示 |
|---|---|---|
| 强调色 | 一颗 seed 派生全局，支持系统动态取色（`dynamic_color` 插件）；浅色蓝、深色橙是同一套语义角色 | 强调色必须是「一个系统」，不是「几个常量」 |
| 表面层级 | 卡片用色调分层（tonal surface），几乎不靠阴影；大圆角 + 连续圆角（README 明确写 continuous corners，源码用 `AppShape` 令牌） | 去掉「白卡 + 淡阴影」的单一层级，建立 surface ladder |
| 排版 | 大数字（203.0.113.42、50.6 KB/s）与 10–12px 标签形成强对比；数字统一 tabular | 课表 App 也需要「一眼可读」的数字层级（周次、节次、成绩、倒计时） |
| 动效 | `context.motionDuration(...)` + `context.disableAnimations` 在 20+ 处统一使用；12 个 `AnimationController`、7 个 `AnimatedSwitcher`、6 个 `TweenAnimationBuilder` 给关键组件做定制过渡 | 动效规格要成为唯一入口，且 reduced motion 是默认分支 |
| 弹层 | 底部弹层有 detents / snap（`snapSheetDetents`），支持在弹层内继续 push 下一页（`pushNestedPage`） | 长列表选择器、课表详情、备份恢复都适合 snap + 嵌套 |
| 自适应 | `ViewScope.isMobileOf(context)` 区分手机/桌面，桌面是侧栏 + 仪表盘网格 | 梨课程有 Web/Windows/macOS/Linux 构建，却仍是手机壳 |
| 图标 | 自带 `AppGlyphs` 字形（约 55 KB），不使用零散 Material Icons | 应用中心 24 个入口，最适合做一套统一字形 |
| 可配置 | 字体、字号缩放、纯黑模式、液态玻璃、侧栏模糊都可调 | 不必全抄，但「文本缩放」值得纳入设置 |

### 1.2 关键差距

| 维度 | FlClash | 梨课程现状 | 差距性质 |
|---|---|---|---|
| 一套强调色 | 全局一套，随平台/主题派生 | 三套紫并存（见 V-01） | 系统级 |
| 表面语言 | 色调分层、大圆角、几乎无阴影 | 白卡 + 7% 阴影，深色卡片与页面 1.12:1 | 系统级 |
| 字号 | 大数字 + 小标签的清晰层级 | 950 处硬编码、28 种字号、正文 10–13px | 系统级 |
| 动效 | 关键组件定制过渡 + 全局 reduced motion | `MotionSpec` 覆盖有限，课程卡→详情、列表→详情几乎瞬变 | 执行级 |
| 弹层 | 一套 detents + 嵌套 | 29 个 sheet 三种圆角、0 snap | 组件级 |
| 大屏 | 手机/桌面双形态 | 手机布局拉宽 | 架构级 |
| 图标 | 自定义字形 | 218 个 Material Icons，rounded/outlined 混用 | 品牌级 |

### 1.3 可以借鉴 / 不该照搬

**可以借鉴**

- 一种强调色 + 中性表面 + 大圆角的「安静」基底；
- 卡片靠色调而非阴影分层；
- 弹层 snap、共享元素、reduced motion 作为默认能力；
- 桌面/平板用侧栏或双栏，不再把手机壳拉宽；
- 应用中心用一套自定义字形建立识别度。

**不该照搬**

- FlClash 的仪表盘是「指标密集」的产品，梨课程是「时间密集」的产品，不能为了好看塞进一堆统计卡；
- FlClash 的大量主题自定义（字体、液态玻璃）会增加维护面，梨课程优先把默认主题做对；
- 深色霓虹/高饱和强调色不适合校园工具，梨课程应保持低饱和、长时间阅读不累。

### 1.4 建议的方向：安静、层级、连续

**安静**：一种强调色、少阴影、低饱和表面。课表本身已经有 40 色课程盘，界面外壳不要再抢色；强调色只留给「当前选中」「主操作」「关键状态」。

**层级**：用 3 层表面（page / card / overlay）+ 2 档字号对比（标题 / 正文）建立秩序，而不是靠「所有卡片都浮起来」。一屏只允许一个视觉焦点（Hero、主按钮或当前课程）。

**连续**：高频路径（课程卡 → 详情、周次切换、tab 切换、弹层展开）要有空间连续性；低频路径（设置、关于）可以安静地淡入。动效不是装饰，是告诉用户「我从哪里来、要到哪里去」。

这三点可以作为后续 UI 改动的评审问题：**这个改动让界面更安静、更有层级、还是更连续？** 如果都不是，就不做。

---

## 2. 现状：已经做得好的部分

审查不是只挑毛病。以下这些是梨课程明显高于同类项目的地方，后续改动不要把它们改坏：

1. **异常与空态文案**：登录失败、WebVPN 失败、单处登录、时钟偏移、缓存展示、开学日期缺失，都能说清「发生了什么 / 为什么 / 下一步」，不是一句「操作失败」。
2. **课表本身的信息设计**：7 列 + 时间轴、午休/晚休格、重叠课程错位、当前时刻线、考试按真实钟点定位、单课/单周/单次颜色覆盖，这些是真正的领域设计，不是模板能套出来的。
3. **主题色的 context-aware API**：`AppColors.textSecondary` 的对比度修正是有数据支撑的（6.18:1），`darkCourseSurface` 用亮度反解而不是手写 40 色表，这个思路很对。
4. **空态与骨架**：`AppEmptyState` 40 处使用，`ListSkeleton` 明确说明「不做闪烁」的理由，比无脑 shimmer 更克制。
5. **弹窗无障碍**：`AppDialog` 的 `scopesRoute` / `namesRoute` / `barrierLabel` / autofocus 做得比很多商业 App 完整。
6. **性能意识**：大量 deferred import、无大图资源、背景视频有生命周期暂停、分享图离屏渲染，说明作者在意启动与内存。
7. **文档**：`docs/主题与配色设计规范.md`、`docs/弹窗迁移待办.md`、`docs/平板与大屏适配待办.md` 把取舍写清楚了，这在个人项目里非常少见。

**问题在于**：这些「正确的事」大多停留在文档和少数页面，没有变成全项目的默认写法。

---

## 3. 设计系统成熟度

| 层级 | 现状 | 成熟度 | 说明 |
|---|---|---:|---|
| 颜色令牌 | 有 `AppColors`，覆盖率高（1522 处引用） | 3 / 5 | 语义有缺口：success/warning/danger 未收口，品牌色三套 |
| 形状令牌 | 有 `AppRadius` / `AppSpacing` / `AppElevation` | 2 / 5 | 22 种圆角、24 处 blur 18 说明令牌没被执行 |
| 排版令牌 | 无 | 1 / 5 | 950 处硬编码、28 种字号、20 处 textTheme |
| 动效令牌 | 有 `MotionSpec`，50 处引用 | 3 / 5 | 入口存在，但共享元素、弹层、数值动画缺失 |
| 组件库 | 有 8–10 个统一组件 | 2 / 5 | 采用率 10%–30%，大量页面手写 |
| 响应式 | 有零散断点 | 1 / 5 | 无窗口尺寸类、无 NavigationRail、无内容限宽 |
| 无障碍 | 有弹窗语义 | 2 / 5 | 对比度、点击区、语义标签、文本缩放都有欠账 |
| 文档 | 完整 | 5 / 5 | 规范、待办、边界都写清楚了 |

**诊断**：这是一个「Level 2.5」的设计系统——有文档、有令牌、有少量组件，但缺少**强制力**（lint / review / golden test）与**默认路径**（新页面不假思索就会用的组件）。

---

## 4. 问题清单

严重度定义：

- **P0**：用户可感知的可读性/可用性缺陷，建议本迭代修；
- **P1**：一致性、动效、反馈、自适应等高优问题，建议 1–2 个迭代内处理；
- **P2**：打磨项，随功能迭代顺手做。

共 33 个问题：**P0 6 条 / P1 17 条 / P2 10 条**（另有 A-04、A-06 两条为 I-03、M-04 的交叉引用）。P0 全部集中在颜色、字号与导航状态，不是功能缺失——这意味着修复成本低、收益直接。

### 4.1 视觉与样式

#### V-01 品牌强调色实际有三套（P0）

**现象**：同一个界面里，按钮、FAB、开关、导航、弹窗可能呈现三种不同的紫色。

**证据**：

- `lib/app/app.dart:148` 用 `ColorScheme.fromSeed(seedColor: AppColors.primary)` 生成主题，`colorScheme.primary` 是 M3 的 tone 40，不是 `#7F6DCE`；
- `lib/app/app_colors.dart:25` 的 `accentDeep` 默认返回 `#7F6DCE`，`accent` 默认返回 `#9A8AE6`；
- `lib/views/exams_page.dart:68` 的 `FloatingActionButton.extended` 没有自定义颜色，用的是 `colorScheme.primaryContainer`；
- `lib/views/settings_page.dart:186` 的 `FilledButton` 用 `AppColors.accent(context)`（`#9A8AE6`）；
- `lib/widgets/floating_nav_bar.dart:303` 的选中态用 `AppColors.accentDeep(context)`（`#7F6DCE`）；
- `lib/widgets/app_dialog.dart:313` 的主按钮用 `colorScheme.primary`。

**影响**：品牌不稳定。用户改主题色后，默认紫分支与自定义 seed 分支的卡片、文字、按钮还会整体换一套观感；同一个 App 里出现「三种紫」会直接拉低精致感。

**建议**：

1. 新增 `AppBrandColors extends ThemeExtension<AppBrandColors>`，至少定义 `brand` / `onBrand` / `brandContainer` / `onBrandContainer` / `success` / `warning` / `danger`；
2. `ThemeData` 里用 `ColorScheme.fromSeed(...).copyWith(primary: brand, onPrimary: onBrand, primaryContainer: brandContainer, onPrimaryContainer: onBrandContainer)`，让 Material 默认组件（FAB、Switch、Checkbox、Slider、AppDialog）自动落到品牌色；
3. 逐步把 `AppColors.accent*` 改为读 extension，最终只保留一个入口；
4. 加一条 golden test：同一页面在默认紫/自定义青/深色三种下，主按钮、FAB、选中导航必须是同一色相。

> 这件事与 `docs/弹窗迁移待办.md` 4.1 的「两套色板」是同一个根因，只是范围更大：不止弹窗，而是全站。

#### V-02 对比度系统性不达标（P0）

**现象**：品牌紫系的多个前景/背景组合低于 WCAG AA 的 4.5:1（正文）或 3:1（大字/UI 组件）。

**实测**（详见附录 A）：

| 组合 | 场景 | 对比度 | AA |
|---|---|---:|---|
| `#7F6DCE` on `#FFFFFF` | 主色文字、TextButton | 4.22 | 不达标 |
| `#7F6DCE` on `#F8F4FF` | 页面底色上的主色文字 | 3.89 | 不达标 |
| `#7F6DCE` on `#E9E3FF` | 选中胶囊、Chip 上的文字 | 3.39 | 不达标 |
| `#9A8AE6` on `#FFFFFF` | 浅主色文字/描边按钮 | 2.94 | 不达标 |
| `#FFFFFF` on `#9988E6` | 课表 Hero 白字 | 2.99 | 不达标 |
| `#FFFFFF` on `#7F6DCE` | 主按钮白字 | 4.22 | 不达标 |
| `#B42318` on `#2A263D` | 深色模式错误文字 | 2.21 | 严重不达标 |
| `#7F6DCE` on `#6F6A84` | 深色导航选中态 | 1.22 | 严重不达标 |

**影响**：低视力用户、阳光下看手机、深色模式夜间使用都会明显吃力；Hero 上的姓名/状态文字（12–14px）是最直接的受害者。

**建议**：

- 把 `accentDeep` 调整到 `#7763C8` 附近（白底 4.77:1，白字 4.77:1），或至少保证「主色文字 on 白」≥ 4.5；
- Hero 二选一：把底色压到 `#7561CB`（白字 4.85:1），或改用深色墨字（`#241F35` on `#9988E6` = 5.31:1）；
- 主按钮统一用 `accentDeep` 作背景，或定义 `onAccent` 并验证；
- 错误色一律走 `colorScheme.error`（深色模式会自动取 tone 80），不要再写 `#B42318`；
- 把附录 A 的对比度脚本纳入 CI 或设计复查清单。

#### V-03 深色模式底部导航选中态几乎不可见（P0）

**现象**：深色下选中的 tab 反而比未选中更暗、更难看见。

**证据**：

- `lib/widgets/floating_nav_bar.dart:302-304`：选中文字/图标用 `AppColors.accentDeep(context)`；
- `lib/widgets/floating_nav_bar.dart:332-334`：选中胶囊底色是 `AppColors.accentTint(context).withValues(alpha: dark ? 0.34 : 0.9)`；
- `lib/app/app_colors.dart:134-138`：默认紫分支下 `accentTint` 恒返回 `primaryTint`（`#E9E3FF`），**不区分深浅色**；
- 合成结果：`#E9E3FF` 34% 叠在 `#302C45` 上 ≈ `#6F6A84`，文字 `#7F6DCE` → **1.22:1**。

**影响**：深色模式用户看不出当前在哪个 tab；这是导航层面的可用性缺陷，不是「不够好看」。

**建议**：

```dart
// 语义化，而不是在两个页面各自 alpha 兜底
final selectedFg = dark ? const Color(0xFFD8CDF8) : AppColors.accentDeep(context);
final selectedBg = dark
    ? Colors.white.withValues(alpha: 0.10)
    : AppColors.accentTint(context).withValues(alpha: 0.9);
```

或者直接用 `colorScheme.secondaryContainer` / `onSecondaryContainer`，并补一条深色模式的对比度测试。

> 同类问题在 `lib/widgets/course_week_change_card.dart:31-40` 已有手工兜底，说明作者已经局部感知到「默认紫在深色下不能直接用浅 tint」，但没有在 `AppColors` 层统一修。

#### V-04 没有字号阶梯，正文偏小，课表正文只有 7.5–8.5px（P0）

**现象**：

- 全项目 950 处 `fontSize:`，28 种不同字号（8.5 / 9 / 9.5 / 10 / 10.5 / 11 / 11.5 / 12 / 12.5 / 13 / 13.5 / 14 / 14.5 / 15 / 15.5 / 16 / 16.5 / 17 / 18 / 19 / 20 / 21 / 22 / 23 / 30 / 34 / 44 / 56）；
- 只有 20 处使用 `Theme.of(context).textTheme`，`ThemeData` 里没有自定义 `textTheme`；
- 字重偏高：`FontWeight.w700` 出现 271 次、`w600` 151 次，很多 11–12px 正文也在用 700，中文小字会糊；
- 字体族未声明：中文走系统 fallback、拉丁/数字走 Roboto，字重与字形不匹配；不必打包中文字体，但应在 `ThemeData` 显式声明 `fontFamilyFallback`（如 `PingFang SC` / `Noto Sans SC` / `HarmonyOS Sans SC`），避免不同平台观感漂移；
- 课表网格在手机竖屏（360dp）下：`dayColumnWidth ≈ 47dp`，`compactMode = true`，标题字号 clamp 到 **8.5px**，正文字号 clamp 到 **7.5px**（`lib/widgets/schedule_grid.dart:1218`、`1247-1252`）。

**影响**：

- 中文在 7.5–8.5px 下已经接近「不可读」，不是「有点小」；
- 11–12px 的正文加上 `w700`，在低 DPI 屏上会糊；
- 没有统一的 `body` / `caption` / `title` 层级，页面之间的「同级标题」大小不一。

**建议**：

1. 新增 `lib/app/app_typography.dart`，定义 8–10 个语义样式（见附录 C），在 `ThemeData.textTheme` 里一次性挂上；
2. 中文正文不低于 13px，阅读型页面 14–15px；9–11px 只允许出现在角标、图表轴、极短标签；
3. 字重收敛为 3 档：正文 400/500、标题 600、强调 700；不要给 11–12px 正文加 700；
4. 课表网格设下限：正文不小于 10px；手机竖屏默认切「日程/单日」或 5 天视图，而不是把 7 天硬压到 47dp；
5. 引入 `TextScaler` 后，网格字号不要再用 `clamp` 死值，改为按可用宽度与缩放联动（现有 `schedule_row_height.dart` 已有类似计算，可复用）。

#### V-05 圆角与阴影漂移（P1）

**现象**：

- 22 种 `BorderRadius.circular` 取值：2/3/4/5/6/7/8/9/10/11/12/13/14/16/18/19/20/22/24/26/28/999；
- 卡片圆角同时存在 16（`AppSectionCard`）、20（应用中心列表容器）、22（考试卡）、24（考试页汇总卡）、26（应用中心大卡）、28（空态、Hero）；
- 底部弹层圆角同时存在 20（教室课表）、28（日程）、32（课程详情、日程编辑器）；
- 24 处 `blurRadius: 18` 的卡片阴影，offset 都是 `(0, 10)`，靠复制粘贴扩散。

**影响**：同一屏内两张卡片「不是同一个 App」；圆角越大越显得柔和，但 16/22/26 混排会让边界看起来抖动。

**建议**：

- 收敛为 4 档：`8`（小控件）/`12`（次级容器）/`16`（内容卡）/`28`（弹层、Hero、空态）；
- 大表面（≥24）可考虑 `ContinuousRectangleBorder`（Flutter 内置，接近 iOS 连续圆角），与 FlClash 的 continuous corners 对齐；
- 内容卡片**默认去掉阴影**，改用 `surfaceContainerLow` + 0.5px `outlineVariant`；阴影只留给悬浮导航、SnackBar、底部弹层；
- 用 grep 做 CI 检查：`BorderRadius.circular(1[3579]|2[1246])` 这类非令牌值出现即失败。

#### V-06 卡片层级单薄：白卡 + 7% 阴影，深色下几乎融在一起（P1）

**现象**：

- 浅色：卡片 `#FFFFFF` on 页面 `#F8F4FF`，对比度约 **1.12:1**，主要靠阴影区分；
- 深色：卡片 `#322E48` on 页面 `#2A263D`，对比度约 **1.12:1**，阴影 `#22000000` 几乎不可见；
- 结果是「所有卡片都浮着，但没有层级」。

**影响**：页面看起来像一堆同样的白色圆角块，主次不分；深色模式尤其平。

**建议**：

- 建立 3 层表面：`page` / `surfaceContainerLow`（内容卡）/ `surfaceContainerHigh`（弹层、悬浮）；
- 内容卡用 0.5px 描边而非阴影；Hero 用品牌淡色（accentTint/tonal）与内容卡区分；
- 一屏最多一个「强调表面」（Hero 或主操作卡），其余退到中性。

#### V-07 输入框、弹窗、底部弹层是三套形态（P1）

**现象**：

- 输入框：全局 `InputDecorationTheme` 已统一到圆角 14（`lib/app/app.dart:290`），但登录页 `_InputField` 仍写死圆角 18、自己填 `cardSoft`（`lib/views/login_page.dart:2453-2455`）；62 个 `TextField` vs 4 个 `AppTextField`；
- 弹窗：53 个 `AlertDialog` vs 4 个 `showAppDialog`，圆角、遮罩、动效、按钮语义两套；
- 底部弹层：29 个 `showModalBottomSheet`，18 个有 drag handle，14 个 `isScrollControlled`，7 个 `useSafeArea`，**0 个 snap**；圆角 20/28/32 三种。

**影响**：用户在不同页面看到的「同一个动作」长得不一样；动效节奏也不一样（AppDialog 250ms emphasized，AlertDialog 默认约 150ms，sheet 默认 250ms）。

**建议**：

- 完成 `docs/弹窗迁移待办.md` 的迁移，并把 `AppDialog` 的 reduced motion 补上（见 M-04）；
- 新增 `showAppSheet` 统一封装：`isScrollControlled: true` + `useSafeArea: true` + `showDragHandle: true` + `shape: 28` + `clipBehavior`；
- 长列表选择器（周次、课程、备份版本）用 `DraggableScrollableSheet` 或自带 detents 的实现，支持半屏/全屏两档；
- 新页面禁止直接 `showModalBottomSheet` / `AlertDialog`，CI 加白名单。

#### V-08 图标体系混用（P2）

**现象**：

- 518 处 `Icons.*` 引用，218 个不同图标；
- 390 处 `_rounded`、120 处 `_outlined`、8 处默认 filled；
- 同一语义在不同页面用不同风格：`Icons.query_stats_rounded`（成绩）vs `Icons.edit_calendar_outlined`（自定义课程）vs `Icons.fact_check_outlined`（考试）。

**影响**：应用中心 24 个入口排在一起时，线宽与圆角不一致，像从不同图标库拼出来的。

**建议**：

- 全项目统一到 `_rounded`（或统一 outlined），同一语义只保留一个图标；
- 应用中心做一套 12–16 个自定义字形（FlClash 的 `AppGlyphs` 是很好的参照），至少让入口区有识别度；
- 图标尺寸收敛为 16/18/20/24 四档，与字号阶梯绑定。

#### V-09 页面标题层级不统一（P2）

**现象**：

- 应用中心 / 个人页标题用 `headlineMedium`（28sp，`lib/views/apps_page.dart:142`、`lib/views/login_page.dart:347`）；
- 二级页 `AppBar` 没有设置 `titleTextStyle`，走默认 `titleLarge`（22sp）；
- 课表页没有页面标题，Hero 里是 14–16sp 的学期/周次。

**影响**：三个主 tab 的标题层级不一致；二级页与主 tab 的「页面感」不同。

**建议**：在 `AppBarTheme` 里设置 `titleTextStyle: AppType.pageTitle`；主 tab 用 `AppType.display`（24–28）；Hero 是特殊表面，单独定义。

#### V-10 数字排版不统一（P2）

**现象**：`FontFeature.tabularFigures()` 只在番茄钟、电费、主题色卡、取色器 4 处使用；成绩、周次、节次、倒计时、统计数字大多没有 tabular。

**影响**：数字跳动时宽度变化，倒计时/成绩表会「抖」；数字与中文混排时基线不齐。

**建议**：所有数字型文本统一 `fontFeatures: [FontFeature.tabularFigures()]`，并给数字单独的字重（600–700）。

### 4.2 动效

#### M-01 缺少共享元素与「容器变换」（P1）

**现象**：

- `MotionSpec.hero = 450ms` 定义了却从未使用（`lib/app/motion_spec.dart:30-31` 注释写「预留给后续课程卡 → 详情」）；
- 全项目 **0 个 `Hero(` widget**；
- 课程卡点开是普通 `showModalBottomSheet`（`lib/widgets/course_detail_sheet.dart:47`），没有从卡片位置生长出来的连续感；
- 应用中心图标 → 功能页、成绩列表 → 学期报告，也都是普通路由。

**影响**：用户点击后「页面换了」，但不知道新页面从哪里来；这是 FlClash 与成熟 App 最明显的动效差距之一。

**建议**：

- 课程卡 → 课程详情用 `Hero` / `OpenContainer`（容器变换），至少让卡片颜色块与标题连续；
- 应用中心入口 → 页面用共享轴（shared axis）转场；
- 成绩条目 → 成绩详情/报告用 Hero 数字或卡片；
- 先做 1–2 个高频路径，不要全站铺开。

#### M-02 转场类型单一，所有页面都「淡入 + 3% 上移」（P1）

**现象**：`AppPageTransitionsBuilder` 对 Android/桌面统一 `FadeTransition + SlideTransition(0, 0.03)`，300ms（`lib/app/motion_spec.dart:74-101`）。

**影响**：

- 「打开详情」「打开设置」「进入全屏」看起来是同一种关系；
- 返回时反向播放，方向语义弱；
- 与底部弹层的「从下往上」不是一套空间语言。

**建议**：

- 定义 3 种转场：`sharedAxisX`（详情/下一步）、`sharedAxisZ`（全屏/沉浸）、`fadeThrough`（tab/同级切换）；
- 弹层与页面转场共用同一套「从触发点生长」的逻辑；
- 返回时用 `reverseTransitionDuration` 略短于进入（现有 `MotionSpec` 已有 enter/exit 曲线，可直接用）。

#### M-03 底部弹层没有 snap / 高度档位（P1）

**现象**：29 个 `showModalBottomSheet`，0 个 `snap` / `DraggableScrollableSheet`；长列表（周次 25 项、课程选择、备份版本）只能全屏或固定高度。

**影响**：

- 用户打开选择器后，不能「半屏看一眼、再拉全屏」；
- 关闭只能下滑或点遮罩，长列表滚动与关闭手势容易冲突；
- 与 FlClash 的 detents 体验差距明显。

**建议**：

- 封装 `showAppSheet`，默认 detents `[0.5, 0.92]`；
- 选择器类默认半屏，内容多时自动支持全屏；
- 弹层内继续 push 下一页时，用 nested navigator，不要关掉再开。

#### M-04 reduced motion 覆盖不全（P1）

**现象**：

- `showAppDialog` 的 `transitionDuration: MotionSpec.medium` 没有判断 `MotionSpec.reduced(context)`（`lib/widgets/app_dialog.dart:359-364`）；
- `course_query_widgets.dart:256` 的 `AnimatedContainer` 硬编码 220ms，没有 reduced 分支；
- `agenda_page.dart:73` 的 `animateToPage` 硬编码 240ms，没有 reduced 分支；
- 好在：页面转场、底部导航、`AnimatedEllipsis`、`PressScale` 都做了 reduced 处理。

**影响**：开启「减少动态效果」的用户仍会看到弹窗放大、页面滑动、容器渐变，违背系统设置。

**建议**：

- 所有动画入口统一走 `MotionSpec.durationOf(context, ...)`，包括 `showGeneralDialog` 的 `transitionDuration`；
- 给 `MotionSpec` 加一个 `Duration zeroIfReduced` 的 lint 规则或封装；
- 在测试里注入 `MediaQuery(disableAnimations: true)`，断言关键动画时长为 0。

#### M-05 数值与进度缺少连续动画（P2）

**现象**：番茄钟的圆环 `CircularProgressIndicator(value: ...)` 每秒跳一次（`lib/views/pomodoro_page.dart:126-132`）；成绩统计、完成数、周次切换后的数字都是瞬变。

**影响**：计时类界面显得「卡」；数字变化没有「正在发生」的感觉。

**建议**：

- 圆环用 `TweenAnimationBuilder<double>` 在 1 秒内平滑推进；
- 大数字用 `AnimatedFlipCounter` 或 `TweenAnimationBuilder<int>`；
- 只给「用户正在盯着的数字」加动画，列表里的数字不要动。

#### M-06 触觉反馈稀疏（P2）

**现象**：全项目 5 处 `HapticFeedback`：导航选中、课表长按、番茄钟完成、校园工具两处。开关、收藏、删除确认、下拉刷新成功都没有触觉。

**建议**：

- 建立触觉语言：选择（selectionClick）、轻操作（lightImpact）、破坏性确认（mediumImpact）、成功（lightImpact）；
- 至少在「收藏/取消收藏」「删除确认」「切换周次」三处补上；
- 提供设置开关（部分用户不喜欢震动）。

#### M-07 反馈时长不统一（P2）

**现象**：SnackBar 时长散落 2s / 2.2s / 3s / 5s / 6s；`schedule_page.dart:768` 用 900ms 做「已经是第 25 周」的提示，其他页面用 SnackBar。

**建议**：统一为 2s（普通确认）/ 4s（带操作）/ 6s（错误且需阅读）；把「已经是第 25 周」也并入同一套。

#### M-08 全屏 `AnimatedSwitcher` 的性能与状态代价（P1，与 I-02 同源）

**现象**：`lib/views/root_page.dart:837-878` 用 `AnimatedSwitcher` 交叉淡入两个全屏页面，`StackFit.expand`。

**影响**：

- 切换期间两棵完整页面树同时 layout/paint，课表网格（183KB 源码、复杂 CustomPaint）在低端机上可能掉帧；
- 旧页面在动画结束后被 dispose，新页面重建（见 I-02）。

**建议**：改用 `IndexedStack`（保状态）+ 轻量淡入（或 `PageTransitionSwitcher` 的 fade-through），不要在两棵全屏树之间做透明度动画。

### 4.3 人机交互

#### I-01 「回到本周」只存在于隐藏手势（P0）

**现象**：

- 用户在周次下拉里翻到第 20 周后，界面上**没有任何**「回到当前周」的可见入口；
- 唯一方式是双击底部「课表」tab（`lib/views/root_page.dart:720-734`），双击窗口 300ms，且只有当前已经在课表 tab 时生效；
- 周次下拉（`lib/widgets/week_selector.dart:43`）只显示 25 个「第 X 周」，没有标记「本周」。

**影响**：这是课表 App 最高频的操作之一，却要求用户「知道一个隐藏手势」。新用户只能重新下拉找到当前周，或者凭记忆数周次。

**建议**：

- 当 `selectedWeek != currentWeek` 时，在 Hero 的周次旁显示「本周」胶囊，一键跳回；
- 周次下拉里给「本周」加一个 `本周` 前缀/徽标，并在顶部固定一行「回到本周」；
- 双击手势保留为快捷方式，但要有可见替代；
- 给「本周」胶囊加 `Semantics(label: '回到当前周')`。

#### I-02 切换 tab 会销毁页面状态（P0）

**现象**：

- `lib/views/root_page.dart:837-878` 用 `AnimatedSwitcher` + `ValueKey<int>(currentIndex)` 切换页面；
- 动画结束后旧页面被移除，切回来时是全新的 `State`；
- 课表页的 `_dayMode`（`lib/views/schedule_page.dart:62`）是局部状态，会重置为周视图；
- 应用中心的 `_editing`（`lib/views/apps_page.dart:60`）会重置；
- 全项目只有 `experiment_page.dart:351` 用了 `PageStorageKey`，其余滚动容器没有保存位置；
- `_peers` 每次切回课表都会重新 `_reloadPeers()`（`lib/views/schedule_page.dart:68`）。

**影响**：

- 用户从课表切到应用中心再回来，单日/周视图、编辑态重置；滚动位置没有显式保存（仅 `experiment_page` 使用 `PageStorageKey`），通常也会回到顶部；
- 正在看的周次虽然存在 ViewModel 里不会丢，但「看哪一屏」的上下文丢了；
- 切页时两棵全屏树同时构建，低端机可能卡顿。

**建议**（按成本从低到高）：

1. 最低成本：把 `_dayMode` / `_editing` 等临时状态移入对应 ViewModel，滚动容器加 `PageStorageKey`；
2. 推荐：用 `IndexedStack` 保活三个 tab（注意首屏懒加载，避免启动时构建课表网格）；
3. 若要保留淡入效果，用「截图占位 + 新页淡入」或 `PageTransitionSwitcher`，不要交叉淡入两棵活树。

#### I-03 点击目标小于平台规范（P1）

**现象**：

| 控件 | 实际尺寸 | 位置 |
|---|---|---|
| Hero 上的「叠加/隐藏姓名」图标 | 图标 15–16 + padding 1 ≈ **17–18dp** | `lib/views/schedule_page.dart:963-986` |
| Hero 右上「更多」 | **32×32** | `lib/views/schedule_page.dart:1093-1098` |
| 周次下拉触发器 | 约 **37dp 高** | `lib/widgets/week_selector.dart:35-38` |
| 课表/日程分段控件 | 约 **30–32dp 高** | `lib/views/schedule_page.dart:1518-1519` |
| 周次变化卡「关闭」 | **32×32** | `lib/widgets/course_week_change_card.dart:107-112` |

Android 建议 48dp、iOS 44pt、WCAG 2.2 最低 24×24。Hero 图标连 24 都不到。

**影响**：误触、点不中，尤其在大屏手机/单手操作时；对运动障碍用户不友好。

**建议**：

- 视觉尺寸可以保持小，但用 `SizedBox(width: 48, height: 48)` + `Center` 扩大命中区，或 `IconButton` 默认约束；
- 不要用 `MaterialTapTargetSize.shrinkWrap` 把命中区压到视觉大小；
- 加一条 UI 测试：遍历关键按钮，断言 `hitTest` 尺寸 ≥ 44。

#### I-04 登录表单：固定高度 + 嵌套滚动 + 无内联校验（P1）

**现象**：

- 账号/密码表单被包在 `SizedBox(height: 360)` 里，内部再套 `SingleChildScrollView`（`lib/views/login_page.dart:1339-1345`），外面还有一个页面级 `SingleChildScrollView`（`lib/views/login_page.dart:330`）；
- 没有 `Form` / `TextFormField` / `validator`，校验靠 ViewModel 返回的 `lastError`；
- 全项目 0 处 `keyboardDismissBehavior`，滚动页面时键盘不会自动收起；
- 登录失败同时弹 SnackBar（`lib/views/login_page.dart:1196-1208`）和页面底部红字（`lib/views/login_page.dart:1517-1527`），信息重复；
- 错误红写死 `#B42318`（`lib/views/login_page.dart:1524`），深色模式 2.21:1；
- 输入框圆角 18，与全局 14 不一致（`lib/views/login_page.dart:2453-2455`）。

**影响**：小屏 + 大字体 + 验证码出现时，固定 360 高度会挤压/滚动；错误提示位置不稳定；深色模式红字几乎看不见。

**建议**：

- 去掉固定 360，交给 `AnimatedSize` 与内容自然高度；
- 用 `Form` + `TextFormField` 做字段级校验，错误显示在字段下方；
- 页面 `SingleChildScrollView` 加 `keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag`；
- 错误只保留一处（字段下方或页面顶部汇总），SnackBar 只做成功/中性提示；
- 错误色走 `colorScheme.error`；
- 输入框统一 `AppTextField` / 主题 14。

#### I-05 反馈体系「SnackBar 化」（P1）

**现象**：

- 198 处 `SnackBar(` 构造、99 处 `showSnackBar`；
- 成功、失败、提示、确认都用同一种 SnackBar；例如「课表已同步」「登录成功」「已复制」「链接打开失败」；
- 只有少数带 `SnackBarAction`（撤销/不再提示），多数破坏性操作没有 undo；
- 登录失败同时有 SnackBar 与红字（见 I-04）。

**影响**：

- 成功提示过多会变成噪音，用户逐渐忽略所有 SnackBar，真正的错误也被忽略；
- 没有 undo 的删除（自定义课程、日程、考试）只能重新创建；
- SnackBar 在悬浮导航上方弹出，会遮挡内容。

**建议**：

- 建立 `AppFeedback` 三类：
  - `inline`：表单/卡片内错误，靠近来源；
  - `toast`：短暂成功/中性确认（2s，不遮挡导航）；
  - `dialog`：需要用户决策/破坏性确认；
- 删除类操作优先「立即删除 + SnackBar 撤销 5s」，而不是先弹确认框；
- 失败提示带「重试」action；
- 统一 duration 与位置（见 M-07）。

#### I-06 加载态分裂：17 处整页转圈 vs 7 处骨架（P1）

**现象**：

- 17 处整页 `Center(child: CircularProgressIndicator())`（分布在考试、成绩、选课、空闲教室、失物招领、咨询等约 12 个页面）；
- 只有 7 个页面用 `ListSkeleton` / `StudyRoomSkeleton`；
- 30 个 deferred import，`pushDeferredPage` 在 `await load()` 期间没有任何反馈（`lib/app/deferred_navigation.dart:35`），Web 端慢网时点击后像「没反应」。

**影响**：

- 整页转圈让页面看起来是空的，数据到达时布局跳动；
- 延迟加载的页面在 Web 上首点可能等 1–3 秒，没有任何进度，用户会重复点击。

**建议**：

- 列表型页面统一用与真实卡片同形的骨架（现有 `ListSkeleton` 已经很好）；
- `pushDeferredPage` 在 `await load()` 前先压一个轻量 loading 路由/骨架，或至少在按钮上显示进度；
- 对高频页面（成绩、设置）做 idle 预加载。

#### I-07 破坏性操作的确认与颜色不统一（P1）

**现象**：

- 考试删除用原生 `AlertDialog`，确认按钮是默认主色 `FilledButton`（`lib/views/exams_page.dart:85-101`），看起来像「推荐操作」；
- `AppDialog` 明明有 `AppDialogActionVariant.destructive`（`lib/widgets/app_dialog.dart:83`），但全项目**从未实际使用**（只出现在文档示例与 switch 分支里）；
- 多数删除没有 undo。

**影响**：用户容易误点；「删除」与「保存」视觉权重相同，违反破坏性操作应降权/变红的原则。

**建议**：

- 所有破坏性确认统一走 `showAppDialog` + `destructive`；
- 文案明确「删除什么、影响什么、能否恢复」；
- 本地可恢复的删除提供 5s undo；
- 高风险操作（清除缓存、退出登录、删除全部自定义课程）保留二次确认。

#### I-08 应用中心 24 个入口平铺，无分组/搜索（P1）

**现象**：

- `lib/app/feature_entries.dart:64-175` 共 24 个入口，本科生 24 个、研究生 16 个（8 个 `undergraduateOnly`）；
- 应用中心只有「常用 / 全部」两段，无分类、无搜索、无最近使用；
- 「常用」需要进入编辑态手动星标，新用户默认是空的。

**影响**：新用户面对 24 个同权重图标，找不到「成绩」「考试」；老用户每次都要滚动。

**建议**：

- 按场景分组：教务（成绩/考试/选课/空闲教室）、课程（课表/自定义/日程/番茄钟）、校园生活（电费/失物招领/图书馆/研讨室）、工具与设置；
- 顶部加一个轻量搜索（仅在入口 > 16 时出现）；
- 「最近使用」自动生成，不需要用户手动收藏；
- 默认把「成绩/考试/设置」放进常用，或按使用频率排序。

#### I-09 设置页信息架构过深，无搜索（P2）

**现象**：`lib/views/settings_page.dart` 单文件 2473 行，数十个开关/卡片，二级页面（网络、课表同步、时间轴、课程卡、小组件…）再嵌套。

**建议**：设置页顶部加搜索，按关键词过滤到具体开关/子页；把「主题」「网络」「课表显示」「通知」「隐私」「关于」做成可折叠分组；记住上次展开状态。

#### I-10 平板/桌面只是手机壳拉宽（P1）

**现象**：

- `NavigationRail` 实际使用 0 处；底部导航是 420dp 封顶的胶囊（`lib/widgets/floating_nav_bar.dart:23`）；
- 应用中心有 520/760/1100 的网格断点，但设置、个人、成绩等页面仍是单列铺满；
- 项目有 Web/Windows/macOS/Linux 构建，却没有对应的外壳与内容限宽；
- `docs/平板与大屏适配待办.md` 已列出方案，状态是「完成评估，暂不实施」。

**影响**：桌面用户看到 1200dp 宽的单列输入框、超长阅读行、被拉散的导航；Web 端首屏像「放大的手机」。

**建议**：按现有待办分阶段：先 `LayoutBreakpoints` + `NavigationRail` + 720 内容限宽，再做成绩/设置双栏；课表保持全宽。

#### I-11 Web 端没有深链与刷新恢复（P2）

**现象**：路由只给统计上报用 `RouteSettings(name: ...)`（`lib/app/page_view_observer.dart:59-66`），没有 URL 路由；刷新 Web 页面会回到首页，无法分享「成绩页/设置页」链接。

**建议**：若 Web 是正式分发形态，接入 `Router` / `go_router` 或至少用 `Navigator` 的 `restorationScopeId` + URL 同步；否则在文档中明确 Web 只作预览。

#### I-12 长按空白新增课程不可发现（P2）

**现象**：课表空白处长按会打开自定义课程编辑器（`lib/views/schedule_grid.dart` 的 `onLongPressStart`），但界面没有任何提示；「新建日程」藏在 Hero 的「更多」菜单里。

**建议**：首次进入课表时给一次轻量提示（Coach mark），或在「更多」菜单里保留「新建课程/日程」；不要只依赖长按。

### 4.4 无障碍与适配

#### A-01 对比度（P0）

同 V-02 / V-03。补充：`textSecondary`（6.18:1）与深色次要文字（9.32:1）是达标的，说明团队有能力做对，只是主色系没做完。

#### A-02 语义标签稀缺（P1）

**现象**：

- 11 处 `Semantics(`、5 处 `semanticLabel`；
- 课表网格只有 1 处语义（`lib/widgets/schedule_grid.dart:3339`，还是颜色选择器，不是课程卡）；
- 自定义绘制的课表卡、时间轴、当前时刻线没有语义；
- 图标按钮大多有 `tooltip`（90 处），但 `tooltip` 不等于读屏标签，且部分自绘 `InkResponse` 没有。

**影响**：TalkBack 用户进入课表只能听到零散文字，无法知道「星期几、第几节、什么课、在哪」。

**建议**：

- 给每张课程卡包 `Semantics(label: '高等数学，周一第 1-2 节，第 3 周，教室 IV-101')`；
- 给课表整体一个 `Semantics` 摘要（本周课程数、今天课程数）；
- 自绘控件补 `button` / `selected` / `label`；
- 异步状态变化（同步完成、登录失败）用 `SemanticsService.announce`。

#### A-03 文本缩放未验证（P1）

**现象**：

- 底部导航有 `floatingNavBarHeight` 按 `textScaler` 增高（`lib/widgets/floating_nav_bar.dart:26-29`），这是对的；
- 但登录表单固定 360 高、课表字号 `clamp` 死值、部分 `SizedBox` 固定高（如 56 的验证码图、48 的图标块）在 200% 缩放下可能溢出；
- 测试里 31 处 `textScaler`，但未见 200% 的整页快照测试。

**建议**：在 1.0 / 1.3 / 2.0 三档下跑五个主页面，检查 `RenderFlex overflowed` 与截断；给固定高容器换 `ConstrainedBox(minHeight:)`。

#### A-04 点击目标（P1）

同 I-03。

#### A-05 键盘与焦点（P2）

**现象**：`autofocus` 只出现在弹窗按钮；Web/桌面没有快捷键；`Shortcuts` / `Actions` 未使用。

**建议**：桌面端补 `Ctrl/Cmd+F` 搜索、`Esc` 关闭弹层、方向键切换周次；Web 端保证 Tab 顺序与可见焦点环（`Focus` 默认被主题色覆盖时检查）。

#### A-06 reduced motion（P1）

同 M-04。

---

## 5. 逐页速查

| 页面 | 主要问题 | 关联条目 |
|---|---|---|
| 课表 | 正文 7.5–8.5px；Hero 白字 2.99:1；「回到本周」不可见；Hero 图标 17dp；切 tab 丢单日状态 | V-02、V-04、I-01、I-02、I-03 |
| 应用中心 | 24 入口平铺；大卡圆角 26；标题 28；编辑态状态丢失 | V-05、V-09、I-02、I-08 |
| 个人 / 登录 | 固定 360 嵌套滚动；错误双反馈；输入框 18 圆角；深色红字 2.21:1 | V-02、V-07、I-04 |
| 设置 | 2473 行单文件；手写卡片；浅主色按钮 2.94:1；无搜索 | V-01、V-05、I-09 |
| 成绩 / 考试 | 整页转圈；删除按钮默认主色；FAB 用 scheme 色 | V-01、I-06、I-07 |
| 番茄钟 | 圆环每秒跳；主按钮 `#9A8AE6` + 白字 2.94:1；无阶段过渡动画 | V-02、M-05 |
| 备份 / 恢复 | 弹层圆角 20/28/32；硬编码错误红/浅灰头像底；加载态不统一 | V-05、V-07、I-06 |
| 失物招领 / 图书馆 / 研讨室 | 输入框与骨架不统一；部分页面无 `AppTextField` | V-07、I-06 |
| 日程 | `PageView` 240ms 硬编码；与课表手势语言不一致 | M-04、M-02 |
| 小组件设置 | 350ms 延时等待；小点击区；说明文字密集 | M-07、I-03 |
| 学期报告 | 数字未统一 tabular；图表颜色未走语义色 | V-10 |
| 诊断 / 网络诊断 | 硬编码状态色（红/蓝/绿）；工具页可接受，但深色下需检查 | V-02 |
| 教师 / 教室课表 | 与主课表共用网格但缺少「回到本周」；sheet 圆角 20 | I-01、V-05 |
| 分享 / 分享码 | 弹层与对话框两套；二维码区域对比度需检查 | V-07 |

---

## 6. 改进路线图

> 原则：先修「看得见的错」，再统一系统，最后做动效与自适应。每一批都能独立发布。

### 批次 0：P0 热修（0.5–1 天，风险低）

| 项 | 改动 | 验收 |
|---|---|---|
| 导航选中态 | 深色用 `white@10%` 底 + 浅紫前景；浅色保持 accentTint 但文字改 `#6B57B8` | 深/浅对比 ≥ 4.5 |
| Hero 对比度 | 底色压到 `#7561CB` 或改深墨字 | 白字 ≥ 4.5 |
| 主按钮 | 不用 `accent`（2.94），统一 `accentDeep`/`#7763C8` | 白字 ≥ 4.5 |
| 错误色 | 移除 `#B42318`，走 `colorScheme.error` | 深色 ≥ 4.5 |
| 「回到本周」 | Hero 周次旁加胶囊，选中非本周时显示 | 可点、可读、有语义 |
| 点击区 | Hero 图标、更多、周次、分段、关闭全部 ≥ 44/48 | 自动化 hitTest 断言 |

### 批次 1：设计系统落地（3–5 天，风险中）

| 项 | 改动 | 验收 |
|---|---|---|
| 排版令牌 | 新增 `AppType`，挂到 `ThemeData.textTheme`；替换主页面硬编码 | 主页面 80% 文本走 textTheme |
| 颜色令牌 | `AppBrandColors` ThemeExtension；品牌色/语义色收口 | 全站主按钮/选中态同色 |
| 形状/阴影 | 圆角收敛 4 档；内容卡去阴影 + 0.5 描边 | grep 无非令牌圆角 |
| 输入框 | 登录改 `AppTextField`；删除手写 18 圆角 | 全站 14 |
| 弹窗/弹层 | 迁移剩余 `AlertDialog`；新增 `showAppSheet` | 0 个裸 `AlertDialog`（白名单除外） |
| 图标 | 统一 rounded；应用中心做一套 12–16 个自定义图标 | 入口区风格一致 |

### 批次 2：交互与反馈（3–5 天，风险中）

| 项 | 改动 | 验收 |
|---|---|---|
| tab 保活 | `IndexedStack` + 懒加载，或状态上移 + PageStorageKey | 切 tab 不丢滚动/单日/编辑态 |
| 反馈体系 | `AppFeedback` inline/toast/dialog + undo | SnackBar 数量下降 60% |
| 加载态 | 列表页面骨架化；deferred 加载即时反馈 | 首屏无空白转圈 |
| 破坏性操作 | 统一 destructive + undo | 删除可撤销 |
| 应用中心 IA | 分组 + 最近使用 + 搜索 | 24 入口 3 秒内找到目标 |
| 表单 | `Form` + 字段错误 + 键盘收起 | 200% 字体无溢出 |

### 批次 3：动效与大屏（1–2 周，风险中高）

| 项 | 改动 | 验收 |
|---|---|---|
| 共享元素 | 课程卡 → 详情；应用入口 → 页面；成绩 → 报告 | 3 条高频路径连续 |
| 转场分类 | shared axis X/Z + fade through | 不同层级关系可感知 |
| 弹层 snap | `showAppSheet` detents + 嵌套页 | 长列表可半屏/全屏 |
| 数值动画 | 番茄钟圆环、统计数字 | 变化连续、无跳动 |
| 大屏 | `LayoutBreakpoints` + `NavigationRail` + 720 限宽 | 840/1200 两档不空不散 |
| 无障碍 | 课程卡语义、200% 文本、reduced motion 全覆盖 | TalkBack 可完整读课表 |

---

## 7. 验收清单

### 7.1 视觉

- [ ] 全站主按钮、选中态、FAB、开关使用同一品牌色。
- [ ] 所有正文文字对比度 ≥ 4.5:1；大字/图标 ≥ 3:1（附脚本输出）。
- [ ] 深色模式底部导航选中态清晰可辨（≥ 4.5:1）。
- [ ] 卡片圆角只出现 8/12/16/28 四档。
- [ ] 卡片在深色下与页面有可辨的层级（≥ 1.2:1 或 0.5px 描边）。
- [ ] 全站输入框圆角 14、高度一致。
- [ ] 页面标题字号只有 2 档（主 tab / 二级页）。

### 7.2 动效

- [ ] 所有动画时长来自 `MotionSpec`；`disableAnimations` 下为 0。
- [ ] 课程卡 → 详情、应用入口 → 页面有共享元素/共享轴。
- [ ] 长列表弹层支持半屏/全屏 snap。
- [ ] 番茄钟圆环与统计数字连续变化。
- [ ] 切 tab 不重建页面，滚动位置保留。
- [ ] 关键操作有触觉反馈（可关闭）。

### 7.3 交互

- [ ] 「回到本周」在非本周时可见、可点。
- [ ] 所有可点元素 ≥ 44×44（iOS）/ 48×48（Android）。
- [ ] 表单错误出现在字段附近，键盘可随滚动收起。
- [ ] 删除可撤销；不可撤销的有二次确认。
- [ ] 延迟加载页面点击后 100ms 内有反馈。
- [ ] 24 个入口可在 3 秒内找到目标（可用性测试 5 人）。

### 7.4 无障碍

- [ ] TalkBack 能读出「星期、节次、课程、教室、周次」。
- [ ] 200% 字体下五个主页面无溢出/截断。
- [ ] 所有图标按钮有语义标签（不只是 tooltip）。
- [ ] 动画遵循系统「减少动态效果」。
- [ ] 深色模式所有语义色对比度达标。

### 7.5 工程

- [ ] `flutter analyze` 0 issue。
- [ ] 新增 5 张 golden（课表/应用中心/个人/设置/弹窗，深色各一份）。
- [ ] CI 增加三条 grep：非令牌圆角、非令牌字号、裸 `AlertDialog`。
- [ ] 设计令牌采用率 ≥ 80%（`AppType` / `AppRadius` / `AppSpacing`）。

---

## 附录 A：对比度实测明细

计算方式：WCAG 2.x 相对亮度公式，sRGB，未做 gamma 近似。合成色按 sRGB 线性插值（与 Flutter `Color.alphaBlend` 一致）。

| 前景 | 背景 | 场景 | 对比度 | AA 正文 | AA 大字/UI |
|---|---|---|---:|---|---|
| `#665C7E` | `#FFFFFF` | 次要文字 | 6.18 | 通过 | 通过 |
| `#D2CBE8` | `#2A263D` | 深色次要文字 | 9.32 | 通过 | 通过 |
| `#4B3B82` | `#E9E3FF` | 应用中心图标 | 7.52 | 通过 | 通过 |
| `#7F6DCE` | `#FFFFFF` | 主色文字 | 4.22 | 不通过 | 通过 |
| `#7F6DCE` | `#F8F4FF` | 页面底色主色文字 | 3.89 | 不通过 | 通过 |
| `#7F6DCE` | `#E9E3FF` | 选中胶囊文字 | 3.39 | 不通过 | 通过 |
| `#7F6DCE` | `#EBE6FF` | 浅色导航选中态（90% 合成） | 3.47 | 不通过 | 通过 |
| `#9A8AE6` | `#FFFFFF` | 浅主色文字/描边按钮 | 2.94 | 不通过 | 不通过 |
| `#FFFFFF` | `#9988E6` | 课表 Hero 白字 | 2.99 | 不通过 | 不通过 |
| `#FFFFFF` | `#7F6DCE` | 主按钮白字 | 4.22 | 不通过 | 通过 |
| `#B42318` | `#2A263D` | 深色错误文字 | 2.21 | 不通过 | 不通过 |
| `#7F6DCE` | `#6F6A84` | 深色导航选中态（34% 合成） | 1.22 | 不通过 | 不通过 |

**修复目标**：

- `accentDeep` → `#7763C8`（白底 4.77、白字 4.77）或更深；
- Hero → `#7561CB`（白字 4.85）或深墨字；
- 深色导航 → 前景 `#D8CDF8`、底 `white@10%`；
- 错误/成功/警告 → `ColorScheme` 的 `error` / 语义扩展，不手写。

---

## 附录 B：统计口径

以下数字来自基线 commit 的静态 grep，用于横向比较，不构成「代码质量」结论：

| 指标 | 数值 | 口径 |
|---|---:|---|
| UI 文件 | 117（views 56 + widgets 61） | `lib/views`、`lib/widgets` |
| UI 源码 | 约 2.3 MB | 同上 |
| `fontSize:` 出现 | 950 | 所有 `lib/**.dart` |
| 不同字号 | 28 | 同上 |
| `textTheme` 引用 | 20 | 同上 |
| `FontWeight.w700` | 271 | 同上 |
| `BorderRadius.circular` 不同值 | 22 | 同上 |
| `blurRadius: 18` | 24 | 卡片阴影复制 |
| `TextField` / `AppTextField` | 62 / 4 | 同上 |
| `AlertDialog` / `showAppDialog` | 53 / 4 | 同上 |
| `showModalBottomSheet` | 29 | 其中 18 drag handle、14 scrollControlled、0 snap |
| `SnackBar` / `showSnackBar` | 198 / 99 | 同上 |
| `Semantics(` / `semanticLabel` | 11 / 5 | 同上 |
| `HapticFeedback` | 5 | 同上 |
| `Hero(` widget | 0 | 不含 `_buildHero` 方法名 |
| `PressScale` 使用 | 1（底部导航） | 不含定义 |
| 整页 `CircularProgressIndicator` | 17 | `Center(child: CircularProgressIndicator())` |
| deferred import | 30 | 其中 `apps_page.dart` 19 个 |
| 底部导航 tab | 3 | 应用 / 课表 / 个人 |

---

## 附录 C：建议的令牌草案

### C.1 排版

```dart
// lib/app/app_typography.dart
abstract final class AppType {
  static const display = TextStyle(
    fontSize: 28, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -0.3,
  );
  static const pageTitle = TextStyle(
    fontSize: 22, height: 1.3, fontWeight: FontWeight.w700,
  );
  static const section = TextStyle(
    fontSize: 17, height: 1.4, fontWeight: FontWeight.w600,
  );
  static const body = TextStyle(fontSize: 15, height: 1.55);
  static const bodyDense = TextStyle(fontSize: 14, height: 1.45);
  static const secondary = TextStyle(fontSize: 13, height: 1.5);
  static const caption = TextStyle(fontSize: 12, height: 1.4);
  static const micro = TextStyle(fontSize: 11, height: 1.3); // 仅角标
  static const number = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w700,
  );
}
```

在 `ThemeData` 中挂载：

```dart
textTheme: const TextTheme(
  headlineMedium: AppType.display,
  titleLarge: AppType.pageTitle,
  titleMedium: AppType.section,
  bodyLarge: AppType.body,
  bodyMedium: AppType.bodyDense,
  bodySmall: AppType.secondary,
  labelMedium: AppType.caption,
  labelSmall: AppType.micro,
),
```

### C.2 品牌色扩展

```dart
@immutable
class AppBrandColors extends ThemeExtension<AppBrandColors> {
  const AppBrandColors({
    required this.brand,
    required this.onBrand,
    required this.brandContainer,
    required this.onBrandContainer,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color brand, onBrand, brandContainer, onBrandContainer;
  final Color success, warning, danger;

  // copyWith / lerp 省略：按字段逐个拷贝、按 Color.lerp 插值
}
```

### C.3 动效

```dart
// 保留现有时长，补一个统一入口，禁止直接写 Duration
static Duration resolve(BuildContext context, Duration value) {
  final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return reduced ? Duration.zero : value;
}
```

### C.4 弹层

```dart
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  List<double> detents = const [0.5, 0.92],
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.card(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
    ),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: detents.first,
      maxChildSize: detents.last,
      snap: true,
      snapSizes: detents,
      builder: (context, controller) => builder(context),
    ),
  );
}
```

---

## 附录 D：与现有文档的关系

| 现有文档 | 本报告的关系 |
|---|---|
| `docs/主题与配色设计规范.md` | 保留其红线；本报告补充「三套色」「对比度」「深色 tint」三个新问题 |
| `docs/弹窗迁移待办.md` | 本报告 V-07 / I-07 与其一致，建议把「reduced motion」与「destructive 语义」加入迁移验收 |
| `docs/平板与大屏适配待办.md` | 本报告 I-10 与其一致，建议按批次 3 执行，不要与视觉重构并行 |
| `DEV_NOTES.md` 的「课表页顶部控件」 | 32dp 点击区是有意为之；本报告建议保留视觉尺寸，仅扩大命中区 |
| `docs/日程与待办设计.md` | 日程页的动效/手势问题见 M-02 / I-12 |

---

## 结语

梨课程最难得的是「愿意把复杂问题说清楚」：课表的午休格、单处登录、Web 代理、会话失效、后台同步，都有详细的取舍记录。UI 层现在缺的不是这种思考，而是**把思考变成默认路径的工程手段**。

如果只能做三件事，建议按这个顺序：

1. **对比度与字号下限**——这是可读性，不是审美；
2. **一套强调色 + 一套弹层/弹窗**——这是「像不像一个 App」；
3. **切 tab 保状态 + 可见的「回到本周」**——这是每天都会用到的交互。

做完这三件，再谈共享元素、snap sheet、NavigationRail，收益会大得多。
