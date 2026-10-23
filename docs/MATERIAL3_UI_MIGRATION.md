# Material 3 界面迁移记录

本文记录课表页逐步迁移到 Material 3 组件的过程。每次调整保持业务行为不变，
单独提交、构建安装、检查截图，并补充前后对比。

通用设计约束和项目执行规则见
[梨课程 Material 3 设计规范](design/MATERIAL3_DESIGN_GUIDELINES.md)。

## 2026-10-23：课表视图切换器

### 范围

- 只调整课表页顶部的「日 / 周 / 期」切换器。
- 未修改日视图的内容、布局和交互。
- 未改动周视图、整学期视图的业务逻辑。

### 前后对比

修改前：

![修改前的课表视图切换器](assets/material3/view-switch-before.png)

修改后：

![修改后的课表视图切换器](assets/material3/view-switch-after.png)

修改前截图保留了旧版本缓存中的课表数据；修改后为重新安装后的本地空课表。
两次截图使用同一台模拟器和同一尺寸，切换器本身的对比不受课表内容影响。

### 修改内容

- 将页面内定义的按钮尺寸、颜色、边框和文字样式移入应用级
  `SegmentedButtonThemeData`，由主题统一管理。
- 切换器高度统一为 36dp，并使用紧凑密度。
- 去掉原来包住三个分段的厚重外描边，降低它与课表页主色背景的视觉冲突。
- 选中态文字使用 `ColorScheme.primary`，其余文字使用前景色的次级透明度。
- 保留「日 / 周 / 期」顺序、默认周视图、选中语义和点击行为。

Flutter 3.47 的 `SegmentedButton` 会把每个分段的形状固定为矩形，主题中的
`shape` 只作用于整个控件的轮廓。因此本轮没有为了复刻参考稿的独立胶囊选中项
而替换标准组件，也没有继续在页面内叠加定制绘制。后续视觉优化仍优先使用
Material 组件的主题能力。

### 检查结果

- `dart analyze`：通过，无问题。
- `flutter test test/app/app_theme_test.dart`：通过。
- `flutter build apk --debug`：通过。
- 已通过 `adb install -r` 安装到 `emulator-5554` 并检查浅色主题页面。

### 下一步

按单点迁移的方式继续处理周次控制区。每次修改仍将独立提交，并补充构建、
安装、截图和前后对比记录。

## 2026-10-23：周次选择器

### 范围

- 只调整周视图顶部的周次选择器及其外层容器。
- 保留「上一周 / 下一周」按钮、周次范围和切换业务逻辑。
- 未修改日视图、整学期视图、课程数据与课程详情交互。

### 前后对比

修改前：

![修改前的周次选择器](assets/material3/week-controls-before.png)

修改后：

![修改后的周次选择器](assets/material3/week-controls-after.png)

展开菜单：

![展开后的 Material 3 周次菜单](assets/material3/week-menu-after.png)

修改前截图是在重新安装、清空应用数据后的未登录状态；修改后截图保留了测试账号
和课表数据。两组截图使用同一台模拟器和相同的 `1080×2400` 尺寸，对周次控件本身
仍可直接比较。

### 修改内容

- 将 `DropdownButton<int>` 替换为标准 Material 3 `DropdownMenu<int>`。
- 删除页面中额外包在周次选择器外面的自绘容器，避免同一控件重复绘制背景和边框。
- 使用胶囊形 `OutlineInputBorder`、紧凑的内容边距和主题前景色，使选择器与顶部
  信息区保持清晰层级。
- 菜单表面使用 `ColorScheme.surfaceContainerHigh`，关闭 surface tint，并使用
  1dp 轻抬升和 16dp 圆角。
- 保留第 1 至第 25 周的取值范围、禁用态、居中标签和「选择教学周」提示。
- 新增组件测试，覆盖菜单选择、禁用态，以及父组件更新周次后的显示同步。

当前颜色、边框和高度仍集中在本组件的 `DropdownMenuThemeData` 与
`InputDecorationThemeData` 中。后续只有出现第二个同类选择器时，再考虑抽取到
应用级主题，避免为单一场景增加抽象。

### 检查结果

- `dart format`：通过，无格式变化。
- `dart analyze`：通过，无问题。
- `flutter test test/widgets/week_selector_test.dart`：3 项通过。
- `flutter build apk --debug`：通过。
- 已通过 `adb install -r` 安装到 `emulator-5554`。
- 实机确认可从菜单切换到第 5 周，使用「下一周」切换到第 6 周，再通过
  「上一周」回到第 4 周；菜单、周标签和课表内容同步更新。

### 下一步

继续按单点迁移的方式处理「上一周 / 下一周」步进按钮。先核对现有尺寸、点击区域
和禁用边界，再决定使用 `IconButtonThemeData` 还是局部 `IconButton` 样式收敛。

## 2026-10-24：设置页组件迁移

### 范围

- 设置主页与各二级页共用的卡片、开关项、跳转项、按钮、选项 chip 与文字样式。
- 未修改任何设置项的存取行为与业务逻辑。

### 修改内容

- `app_theme.dart` 新增 Card / ListTile / Divider / Dialog / BottomSheet / Chip
  组件主题：卡片 0 投影 + `surfaceContainerLow` + 12dp Medium 圆角；对话框与
  底部面板使用 28dp Extra large 形状。
- 设置页 12 处「24dp 圆角 + 重阴影」的外层容器删除；四类卡片 helper（设置卡、
  开关卡、跳转卡、开关行）改用 `Card` + `ListTile` / `SwitchListTile`。
- 页内颜色从 `AppColors.*` 收敛到 `ColorScheme` 角色（onSurface /
  onSurfaceVariant / primary）；删除逐处覆盖的 chip 选中色，交给
  `chipTheme.selectedColor`（`secondaryContainer`）。
- 手拼字号全部替换为 `titleMedium` / `bodyMedium` / `bodySmall` / `titleLarge` /
  `labelLarge` 等类型角色；「查看校历」由手写 InkWell + Row 改为
  `TextButton.icon`；按钮不再手改底色与内边距。
- 设置卡此前从未渲染的 description 参数现在真正显示，避免说明文字只存在于代码。

### 检查结果

- `flutter analyze`：全仓无问题。
- `flutter test`：644 项全部通过。
- `flutter build apk --debug` + `adb install -r` 安装到 emulator-5554，实机查看
  设置页正常。
- 本轮未保留修改前截图，后续迁移补齐前后对比。

## 2026-10-24：周次控件条语义色收敛

### 范围

- 周视图「上一周 / 第 X 周 / 下一周」控件条的配色与文字样式。
- 不改周次切换逻辑与禁用边界。

### 修改内容

- 「第 X 周」下拉去掉 1px 白色描边与手拼的 13/15 号 w700 白字，文字改用
  `labelLarge`，颜色统一走 `onPrimary` 语义角色（禁用态 38% 透明度）。
- 「上一周 / 下一周」IconButton 的硬编码白色同样改为 `onPrimary`，填充层与
  选择器统一为 14%，整条控件是同一种「无描边 + 同一层 state layer」的语言。
- 展开菜单圆角 16→12（M3 Medium）、elevation 1→2，与其它菜单一致。

### 前后对比

修改后：

![周次控件条](assets/material3/week-controls-tonal-after.png)

展开菜单：

![展开菜单](assets/material3/week-menu-tonal-after.png)

### 检查结果

- `flutter analyze`、`flutter test test/widgets/week_selector_test.dart`（3 项）、
  build、`adb install -r` 均通过；实机确认展开菜单与选中态正常。

## 2026-10-24：课表页顶部信息区贴顶

### 范围

- 课表页顶部信息区（学期、学生信息、视图切换器、周次控件条）的容器形状与底色。
- 未修改信息区内部控件的布局与业务逻辑。

### 修改内容

- 顶部信息区从「页面外边距 + 22/28dp 外圆角的悬浮渐变卡片」改为贴顶 header：
  左右到屏幕边缘、顶部从最上沿开始绘制（状态栏 inset 由 RootPage 的 SafeArea
  统一处理），只在底部收 16dp 的 Large 圆角。
- 去掉装饰性渐变，底色改用 `colorScheme.primary`；页面边距只作用于 header
  下方的课表内容区。

### 前后对比

修改前：

![修改前的悬浮卡片](assets/material3/schedule-top-before.png)

修改后：

![修改后的贴顶 header](assets/material3/schedule-top-after.png)

### 检查结果

- `flutter analyze`、全量测试（644 项）、build、`adb install -r` 均通过；实机
  确认浅色主题下的贴顶效果与周视图显示正常。

## 2026-10-24：顶部信息区配色改为 primaryContainer 配对

### 背景

- 上一版把 header 底色改成 `colorScheme.primary`（深紫），但内部仍保留十几处
  为浅色渐变底设计的硬编码白（`white 10% / 22% / 76% / 78%` 描边与文字）和
  `placeholderTint` 浅紫，套在深紫底上对比失衡，颜色明显出错。
- 大面积 primary 满色填充本身也偏离 M3 对表面层级的用法（primary 只用于强调
  控件，顶部区域应使用 surface/容器层级）。

### 改动

- header 底色改用 `colorScheme.primaryContainer`（浅色主题下即原来的淡紫调性，
  深色主题下自动换成深紫容器色），文字、图标、描边全部走
  `onPrimaryContainer` 及其透明度层级（0.10 / 0.12 / 0.22 / 0.72 / 0.76 / 0.78），
  不再有任何硬编码白。
- 周次下拉（`WeekSelector`）与「上一周 / 下一周」IconButton 从 `onPrimary`
  改为 `onPrimaryContainer`；`segmentedButtonTheme` 未选中文字与按压层同步改，
  选中态维持白底 + primary 文字，在淡紫底上对比清晰。
- 深浅色模式由 `ColorScheme` 成对角色自动适配，不再需要逐处判断明暗。

### 前后对比

上一版（primary 深底 + 白色残留，问题状态）见提交 78c5220 附带的
`schedule-top-after.png`；本版修正后的截图已替换同名文件
`assets/material3/schedule-top-after.png`。

### 检查结果

- `flutter analyze` 无问题；`flutter test` 644 项全部通过。
- `flutter build apk --debug` + `adb install -r` 安装 emulator-5554，实机确认
  浅色主题下淡紫 header、周次控件与分段切换器的对比均正常。
