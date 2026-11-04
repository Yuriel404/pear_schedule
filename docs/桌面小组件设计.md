# 桌面小组件（Android）

> 状态：**已实现，暂停继续打磨**（2026-10-29）。
> 三套小组件可以安装、添加、按时间刷新，但 4x4 周课表在 4x4 尺寸下的可读性仍未达到预期，用户决定先保留现状。本文记录当前设计、数据链路与已知问题，供后续接手。

## 一、已实现的三套组件

| 组件 | 类 | 布局 | 尺寸 |
| --- | --- | --- | --- |
| 状态卡 | `TodayScheduleWidgetProvider` | `res/layout/widget_today.xml` | 4x2 |
| 单课卡 | `NextCourseWidgetProvider` | `res/layout/widget_next.xml` | 2x2 |
| 周课表 | `WeekOverviewWidgetProvider` | `res/layout/widget_week.xml` | 4x4（7 天 × 13 小节） |

共享代码在 `android/app/src/main/kotlin/com/njustschedule/njust_schedule/widget/`：

- `WidgetData.kt`：数据模型、读取 `FlutterSharedPreferences`、日期换算；
- `WidgetState.kt`：4x2 的状态机与文案；
- `WidgetScheduler.kt`：`WidgetUpdater.updateAll` 与 AlarmManager 调度。

Manifest 注册三个 `receiver`，`updatePeriodMillis` 一律为 `0`。

## 二、数据链路

Flutter 侧 `lib/services/today_widget_sync.dart`：

1. 监听 `ScheduleRepository` 与 `SettingsRepository`，变化后防抖 2 秒；
2. 把课表展开成「日期 → 当天课程」，覆盖过去 7 天到未来 30 周；
3. 写入 `shared_preferences` 的 `widget_schedule_v1`；
4. 通过 `njust_schedule/today_widget` 通道通知原生立即重绘。

JSON 结构：

```json
{
  "v": 1,
  "term": "2025-2026-1",
  "hasStartDate": true,
  "days": [
    {
      "date": "2026-10-29",
      "courses": [
        {
          "title": "电力系统继电保护",
          "location": "IV-101",
          "start": "14:00",
          "end": "15:35",
          "online": false,
          "startSection": 4,
          "sectionCount": 2,
          "color": 4291493823
        }
      ]
    }
  ]
}
```

原生读取的是 `FlutterSharedPreferences` 文件里的 `flutter.widget_schedule_v1`（Flutter 会自动加 `flutter.` 前缀）。

**没有开学日期时** `hasStartDate=false`、`days=[]`，小组件提示「先设置开学日期」；**数据过期**（最新日期早于今天）提示「课表需要更新」。

## 三、刷新机制

- 关闭 `updatePeriodMillis`，避免系统 30 分钟周期刷新把精确调度覆盖掉；
- `WidgetScheduler.schedule` 找出下一个「上课 / 下课」时刻，用 `AlarmManager.setExactAndAllowWhileIdle` 预约；
- 另外每天 00:05 触发一次，处理跨天；
- Android 12+ 没有精确闹钟权限、或抛 `SecurityException` 时，退化为 `setAndAllowWhileIdle`（可能延迟十几分钟）；
- 收到 `WIDGET_TICK` 后调用 `WidgetUpdater.updateAll`，刷新三个小组件并重新预约。

## 四、4x2 状态机

按优先级：冲突 > 正在上 > 课间/清晨 > 今日结束/无课 > 未配置。

覆盖状态与文案：

| 状态 | 示例 |
| --- | --- |
| 清晨 | `周三 今日共 3 节` / `下午首节 大学物理` / `14:00 - 15:35 / 四教 201` / `距上课 2 小时` |
| 即将上课 | `周三 即将上课` / 课程名 / `14:00 开始 / 四教 201` / `剩余 18 分钟 请尽快前往` |
| 上课中 | `周三 上课中` / 课程名 / `10:40 - 12:15 / 三教 402` / `下一节 14:00 大学物理` |
| 即将下课 | `周三 即将下课` / 课程名 / `12:15 下课 / 三教 402` / `准备前往 四教 201` |
| 最后一节 | `周三 最后一节` / 课程名 / `16:00 - 17:35 / 实验楼 301` / `下课后今日日程已清空` |
| 午休 / 大课间 | `周三 午休中` / `下午首节 大学物理` / `14:00 - 15:35 / 四教 201` / `距上课 1 小时 45 分钟` |
| 课间赶课 | `周三 课间赶课` / 课程名 / `14:00 开始 / 四教 201` / `跨楼换教室 剩余 12 分钟` |
| 课程冲突 | `周三 课程冲突` / `A / B` / `14:00 - 15:35 / 教室重叠` / `点击进入应用确认教室` |
| 今日已结束 | `周四 今天已结束` / `早点休息吧` / `明日 14:00-15:35 电力系统继电保护 IV-101` / `　　15:50-18:15 高等数学 IV-601` |
| 今日无课 | `周三 今日无课` / `享受无课时光` / `明天 08:00 高等数学` / `明天共 3 门课程` |
| 连休 | `周三 无课日` / `暂无课程安排` / `最近一节 周一 08:00` / `距离下节课还有 4 天` |
| 周末 | `周六 周末无课` / `本周课程已全部结束` / `下周一 08:00 开始上课` / `享受周末假期` |
| 网课 | `周三 网课` / 课程名 / `网课` / `今天共 1 门` |
| 未配置 | `欢迎使用` / `尚未导入课程表` / `点击同步教务系统数据` / `导入后自动生成日程` |
| 未设开学日期 | `待设置` / `先设置开学日期` / `打开梨课程 设置学期开始日期` / `设置后自动生成日程` |

文案规范：不使用括号与中点，维度之间用空格、`-`、`/` 分隔；Header 为并列短语；Primary 放课程名或主要状态。

## 五、4x4 周课表（当前实现）

- 7 列（周一到周日）× 13 行（1-13 小节），行高按小节等分；
- 左侧固定节次标签 `1`…`13`；
- 课程占哪几节就填哪几行，跨节时只有第一小节写文字；
- 格子文字 6sp 两行：开始时间 + 教室；
- 背景是课程色压暗 12%，文字按亮度自动选黑/白（阈值 0.62）；
- 空课格子 `#F5F5FA`；
- 今天列的表头用品牌紫高亮；
- 同一格多门课时只显示第一门。

## 六、已知问题（接手优先看这里）

1. **4x4 可读性不达标**：4x4 卡片高度约 250dp，13 行每行约 16dp，6sp 文字偏小；把组件拉高会好转，但默认尺寸下仍挤。这是暂停的主要原因。
2. **周课表颜色反复调整仍未满意**：从 20% 淡化底 → 原色底 → 压暗 12% + 自动黑白字，始终在「看不见课程名」和「太浅/太深」之间摇摆。
3. **课程名只能截 5-6 字**：研究生课程名很长（如「新能源发电研究中的机器学习方法」），格子里只能看到开头，无法区分相近课程。
4. **同一格多门课只显示第一门**，没有 `+N` 提示。
5. **4x2「今日已结束」一行信息密度高**：`明日 14:00-15:35 电力系统继电保护 IV-101` 在长课程名下会被省略，教室可能被截掉。
6. **iOS 未实现**：Windows 环境无法编译 WidgetKit，需要 Mac 与 Xcode target；`TodayWidgetSync` 目前只在 Android 写入。
7. **锁屏 / 常显组件不可行**：Android 12 起已移除锁屏小组件 API，`widgetCategory="keyguard"` 不再生效。
8. **法定节假日 / 调休无数据源**：只有开学日期与课表，无法判断国庆、校历调休与补课。
9. **考试周模式未接入**：需要把 `exam_entries` 写进小组件数据并做日期匹配。
10. **点击卡片只打开 App**：没有按状态跳转到成绩页、考试页或具体课程。

## 七、验证方法

```powershell
# 构建与安装
cd f:\Github\schedule
& 'G:\flutter\bin\flutter.bat' build apk --debug --target-platform android-arm64
adb -s <设备> install -r build\app\outputs\flutter-apk\app-debug.apk

# 确认三个 provider 已注册
adb shell dumpsys appwidget | Select-String 'njustschedule'

# 手动触发刷新（不打开 App）
adb shell am broadcast -a com.njustschedule.njust_schedule.WIDGET_TICK `
  -n com.njustschedule.njust_schedule/.widget.TodayScheduleWidgetProvider
```

写入测试数据（会覆盖真实课表，验证后打开 App 即可恢复）：

```powershell
# 1. 备份
adb shell run-as com.njustschedule.njust_schedule cp `
  shared_prefs/FlutterSharedPreferences.xml `
  shared_prefs/FlutterSharedPreferences.backup.xml

# 2. 用 run-as 写回修改后的 XML（替换 flutter.widget_schedule_v1）
# 3. 停进程避免 SharedPreferences 缓存
adb shell am force-stop com.njustschedule.njust_schedule
```

注意：`RemoteViews` 不支持 `android.view.View`，色条必须用 `ImageView` 或 `TextView`；否则 Launcher 会提示「载入窗口小部件时出现问题」。

## 八、相关提交

- `39c1b79` 新增 Android 桌面小组件：今日课程与下一节课按时间自动切换
- `5e1577a` 小组件扩展为三套，补齐状态文案与本周概览
- 之后对 4x4 的多次调整（颜色、行数、节次标签）与 4x2 的「今日结束」文案，合并为暂停前的收尾提交。继续改之前建议先通读本文第六节。
