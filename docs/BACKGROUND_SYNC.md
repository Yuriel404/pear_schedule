# 后台同步（Android WorkManager）

> 面向维护者。用户视角的说明在 `README.md`「后台检查（Android）」，架构约定在
> `ARCHITECTURE.md`「7. 后台同步（Android WorkManager）」。

## 1. 要什么，不要什么

**要**：App 没打开时，在**系统允许的条件下**定期检查新的考试与成绩，有新内容就发通知。

**不要**（写死在代码里的边界，改动前请先想清楚）：

- 不要常驻进程、不要高频轮询、不要 `Timer.periodic` / `while (true)`；
- 不用前台 Service，不申请 `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`、后台定位、自启动；
- 不因为一次失败就停用后台同步，也不无限重试；
- 不重新实现登录、网络、模型、通知里的任何一个——前后台必须共用同一套。

## 2. 平台边界

| 平台 | 行为 |
| --- | --- |
| Android | WorkManager 周期任务，真正生效 |
| iOS | **不注册**。`BackgroundSyncController.supported` 为 false（BGTaskScheduler 没有可控周期任务） |
| Web / 桌面 | **不注册**。走 `background_sync_scheduler_stub.dart` 的空实现 |

`supported` 默认取 `defaultTargetPlatform == TargetPlatform.android`，可在构造时注入以便测试。

## 3. 调度参数（为什么是这些值）

```dart
// lib/background/background_sync_config.dart
const String backgroundSyncTaskName = 'njust_background_sync';
const Duration backgroundSyncInterval = Duration(minutes: 15);
```

| 参数 | 取值 | 理由 |
| --- | --- | --- |
| 任务名 | `njust_background_sync` | **上线后不要改**：改了等于注册新任务，旧任务永远留在系统里 |
| 周期 | 15 分钟 | WorkManager 的硬下限，写更小会被系统自动抬上来 |
| flexInterval | 5 分钟 | 让系统在周期末尾自行挑省电的时刻；不给反而更耗电、更容易被限制 |
| 约束 | `NetworkType.connected` | 没网时执行注定失败，白白唤醒一次系统 |
| 策略 | `ExistingPeriodicWorkPolicy.keep` | 每次启动 App 都重复注册会把首次执行时间无限往后推，任务可能永远跑不到 |
| 退避 | 指数，起始 10 分钟 | 只有网络类失败与超时会用到；上限由系统掌握 |
| 单次请求量 | 1 次考试 + 1 次成绩（间隔 1s，jitter 3~5s） | 沿用既有错峰习惯，不给教务添压力 |

## 4. 执行流程

```
WorkManager 唤醒
  └─ backgroundSyncDispatcher（顶层函数 + @pragma('vm:entry-point')）
       └─ Workmanager().executeTask
            └─ createBackgroundSyncService()   // 后台 isolate 里重新装配最小依赖
                 └─ BackgroundSyncService.run()
                      1. 开关           关 → disabled（一个请求都不发）
                      2. 协议状态       未同意 → 结束
                      3. 本地凭据       无（已退出登录）→ signedOut
                      4. 本地学期名     空 → missingSemester（不为学期多打一次教务处）
                      5. 静默登录       失败 → sessionUnavailable
                      6. 查考试 → 空列表保护 → 写回 exam_entries → 去重 → 通知 → 标记已读
                      7. （间隔 1s）
                      8. 查成绩 → 同上（score_entries）
                      9. 写同步状态
                     10. 返回 true（结束）/ false（仅网络类与超时才重试）
```

整体 3 分钟超时兜底（WorkManager 给单个任务的时间上限是 10 分钟）。任何漏出来的异常在
dispatcher 里被兜住并按“本次结束”返回，**绝不把异常抛给 WorkManager**。

## 5. 复用了哪些既有能力（不要重写）

| 需要 | 复用 |
| --- | --- |
| 登录 / 会话恢复 / 静默重登重放 | `NjustJwcService.login()` + `_withSessionRecovery()` |
| 网络抖动重试 | `network_retry.dart`（连接层退避） |
| 新增判定与已读去重 | `ExamScoreAlertService`（前后台同一套 key 与基线） |
| 通知 | `AppNotificationService`（频道、Android 13 权限、失败即静默） |
| 模型与存档 | `ExamEntry` / `ScoreEntry` 与既有 `exam_entries` / `score_entries` |
| 本地学期名 | `semester_name`（`LocalScheduleRepository.semesterStorageKey`） |

因此**不存在** `BackgroundExamModel` 这类平行模型；后台写回的数据前台 `restore()` 就能用。
三个缓存键已提为公开常量，避免前后台各写一份键名。

## 6. 登录态

- 只用本地保存的凭据（`saved_username` / 混淆后的 `saved_password`）静默登录：
  本地会话优先（绑学号、6 小时有效期），失效则 `_withSessionRecovery` 重登重放。
- 需要验证码、或凭据已失效 → `login()` 返回 false → 静默结束本次任务：
  **不弹窗、不发错误通知、不循环重试**，等下一次系统调度。
- 密码 / Cookie / 完整列表不进任何日志。

## 7. 去重与变更识别

复用 `ExamScoreAlertService` 的稳定 key（新增判定），再在后台服务里把“新增”与“变更”分开：

| | 稳定 key（判定是否提示过） | 身份（判定是新增还是变更） |
| --- | --- | --- |
| 考试 | 课程号\|名称\|时间\|地点 | 课程号 + 名称（**不含**时间/地点/座位——它们变了才叫变更） |
| 成绩 | 学期\|课程号\|名称\|分数\|修读方式 | 学期 + 课程号 + 名称（**不含**分数/修读方式） |

- 身份在本地存档里找不到 → **新增**（“梨课程-考试通知” / “梨课程-成绩通知”，id 3701 / 3702）
- 身份找得到、内容变了 → **变更**（“梨课程-考试安排调整” / “梨课程-成绩更新”，id 3703 / 3704）
- 两者同时存在时各发一条（不同 id，不会互相覆盖）

举例：

```
旧：高等数学 2026-12-20 09:00 A101   → 重复出现，不通知
新：线性代数 2026-12-25 14:00 B203   → 新增，通知
改：高等数学 09:00 → 14:00            → 变更，按“考试安排调整”通知（不是新考试）
出分：大学英语 87                     → 新增，通知
改分：大学英语 87 → 92                → 变更，按“成绩更新”通知
```

**通知真正发出去之后才标记已读**：权限被拒 / 平台不支持时不标记，留给前台弹窗补一次。

## 8. 本地状态与 schema 版本

`BackgroundSyncStateStore`（`lib/background/background_sync_state.dart`）只存状态，不存数据本体：

- `schemaVersion`（当前 1）：读不懂的旧数据一律按“没同步过”处理，不影响任何前台功能
- `lastRunAt` / `lastExamSyncAt` / `lastScoreSyncAt`
- `failure` + `message`（一句话结论，不含敏感内容）
- `newExams` / `newScores`（条数，不含科目名）
- `studentId`：归属学号，换号时据此清理

其中 `lastExamSyncAt` / `lastScoreSyncAt` 还承担一件事：前台回到前台时用
`backgroundSyncWroteNewerData()` 判断要不要把最新存档读回内存（后台 isolate 改的是磁盘，
前台内存副本不会自动变）。

## 9. 失败分类与重试策略

| 情况 | 分类 | 是否让 WorkManager 重试 |
| --- | --- | --- |
| 开关关闭 | `disabled` | 否（结束） |
| 无凭据 / 未同意协议 | `signedOut` | 否 |
| 需要验证码 / 静默重登失败 / `SessionExpiredException` | `sessionUnavailable` | 否 |
| Socket / DNS / 握手 / `TimeoutException` | `network` | **是**（指数退避） |
| 5xx、业务错误、429/403 | `server` | 否（等下一周期，避免触发风控） |
| 解析不出来（页面改版） | `parse` | 否 |
| 本地没有学期名 | `missingSemester` | 否 |
| 整体超时 | `timeout` | **是** |
| 兜底 | `unknown` | 否 |

判定入口是 `shouldRetryBackgroundSync()`；分类用 `looksLikeNetworkFailure()`（纯文本匹配，
不依赖 `dart:io`，Web 端也能编译）。

## 10. 空列表保护（重要）

教务偶发返回空页时，**绝不能把本地已有的考试 / 成绩抹掉**。规则：

- 返回空 且 本地有数据 → 判为异常：不覆盖存档、不发通知、记一条日志；
- 返回空 且 本地也是空的 → 正常，写空；
- 解析失败 → 不覆盖已有正确数据。

## 11. 生命周期

| 场景 | 处理 |
| --- | --- |
| 首次启动 | `initializeBackgroundSync()` + 按设置/登录态 `sync()` |
| 正常启动 | `ExistingPeriodicWorkPolicy.keep`，不产生第二个任务 |
| 打开开关 | 注册（幂等） |
| 关闭开关 | `cancelByUniqueName`，**不删任何考试/成绩数据** |
| 退出登录 | 取消任务 + 清空同步状态 + `ExamScoreAlertService.reset()` |
| 重新登录 | 按设置重新注册 |
| 换号 | 先清状态与已读记录再注册（A 的“已提醒过”绝不串到 B） |

触发点：`MyApp.initState` / `didChangeAppLifecycleState(resumed)`、`RootPage` 登录态变化、
设置页开关回调。

> 注：`ExamScoreAlertService.reset()` 此前**没有任何调用点**，是个已存在的串号隐患，
> 本次由 `BackgroundSyncController` 接上。

## 12. 日志与隐私边界

日志（走既有 `DiagnosticLog`）只记分类，一行一条：

```
[BackgroundSync] success（考试 1 · 成绩 0）
[BackgroundSync] session expired
[BackgroundSync] network unavailable
[BackgroundSync] timeout / disabled / signed out
```

**绝不记录**：学号、密码、Cookie、Token、完整考试列表、完整成绩列表。
后台查询的是用户自己的教务数据、只存本机，与“允许数据收集”（匿名统计上报）是两个独立开关。

## 13. Android 清单

`android/app/src/main/AndroidManifest.xml` **没有新增任何权限**。
`FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SHORT_SERVICE` 与
`androidx.work.impl.foreground.SystemForegroundService` 是 `workmanager` 插件在自己的
Manifest 里合并进来的（expedited work 走 shortService）；本项目既不传
`foregroundServiceConfig`，也不开 `enableDataSyncForegroundService`，**不会启动任何前台服务**。
保持插件默认值，避免它内部初始化失败。

依赖侧只需 `coreLibraryDesugaring`（原本已开）；插件 `minSdk 23` ≤ 项目 `minSdk 24`。

## 14. 测试与验证

单测（`test/background/`，18 例，离线可跑）：

- 开关关闭不发请求 / 无凭据 / 需要验证码 / 缺学期名
- 新考试通知一次，第二次不再通知；考试改时间走“调整”
- 成绩出分走“新增”，改分走“更新”
- 空列表保护（本地数据不被覆盖）
- 网络失败可重试、会话失效不重试
- 每次只查一次考试与一次成绩
- 状态落盘（含归属学号）
- 关闭开关 / 退出登录 / 换号的注册与清理行为
- `backgroundSyncWroteNewerData` 的四种情况

需要真机 / 手工验证（**尚未完成**，见下）：

```powershell
# 任务是否真的注册上（需已登录且打开开关）
adb shell dumpsys jobscheduler | Select-String njust_background_sync
# 手动触发一次（不必等 15 分钟）
adb shell cmd jobscheduler run -f com.njustschedule.njust_schedule <jobId>
# 通知与调度日志
adb logcat -v brief | Select-String "WM-|BackgroundSync"
```

## 15. 已知限制

1. 未在真机上跑通完整链路（模拟器无已登录账号），需在真机登录后按上一节复核。
2. iOS 不支持（代码中显式跳过）；若将来要 iOS 提醒，只能走服务端推送。
3. “考试变更”目前只区分新增 / 调整两种文案，没有展示前后差异。
4. 隐私政策网页（`privacyPolicyUrl`）尚未补充「后台检查」说明，需产品确认文案后同步更新。
5. 教务返回空列表只做保守“不覆盖”，没有进一步的上报或区分“维护中 / 改版 / 抽风”。
