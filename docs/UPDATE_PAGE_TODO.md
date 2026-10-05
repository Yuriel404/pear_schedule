# 「关于」与「检测更新」拆分 TODO（未排期）

目标：让「关于」只讲关于，把「检测更新」独立成一个页面；更新页在下载安装包时
显示**进度条**与**网速**。本文件只记录方案，不做实现。

## 现状（2026-09-29 梳理）

- `_showAboutDialog`（`lib/views/login_page.dart`）是一个弹窗，三类内容混在一起：
  - 关于信息：赞助卡片、`当前版本`、反馈链接、`软件日志`（v1.1.5 起逐版列出的
    更新条目，弹窗内占比最大的一块）；
  - 更新操作：`检查更新` 按钮。**2026-10-06 已收敛**：只做检查
    （`AboutViewModel.checkForUpdate`），检查到新版本就**关掉「关于」**、拉起与
    胶囊同一个 `showUpdateDialog`；下载与安装全部交给
    `NoticeViewModel.installPendingUpdate`，「关于」里不再有下载状态。
  - 排障与其它入口：诊断日志、网络诊断、反馈交流群。
  结果是"想看版本历史"与"想更新"共用一个弹窗，弹窗内还要承担下载的等待状态。
- 更新入口共三处。2026-10-06 起三处的**下载与进度已收敛到同一套**：
  1. 关于弹窗的 `检查更新` 按钮（检查 → 关关于 → 同一个弹窗）；
  2. 个人页右上角「发现新版本」胶囊（`_UpdateCapsule` → `showUpdateDialog`）；
  3. 启动 / 回前台自动检查后的更新弹窗（`NoticeViewModel.refreshIfStale`）。
- 下载编排只剩一套（`NoticeViewModel.installPendingUpdate`）：`AboutViewModel`
  不再持有 `isDownloadingUpdate` / `downloadProgress`，也不再调
  `prepareUpdateDownload` / `downloadAndOpenUpdateApk`；弹窗与胶囊共用同一把
  展示锁（`beginUpdatePrompt`），不会出现两层同名弹窗。
- 进度与速度已统一（2026-10-06）：`UpdateProgressTracker` 采样算速率，
  `UpdateProgressView` 显示"进度条 + 已下载 XX% + 网速 + 剩余时间"。
- 下载实现 `lib/services/app_update_service_io.dart` 的 `_downloadFile`：
  `client.send(request)` 后直接 `response.stream.pipe(sink)`，中途不统计任何字节；
  总大小 `response.contentLength` 也没被使用。
- Web 端 `shouldShowApkUpdate == false`，本来就不显示 APK 更新；`app_update_service_web.dart`
  的相关方法只会抛出异常。拆分与进度都只涉及 Android / 桌面端。

## 任务清单

### 1. 拆页面与入口

- [ ] 新增独立页面 `UpdatePage`（`lib/views/update_page.dart`），结构与既有
      `network_diagnostic_page.dart` / `diagnostic_page.dart` 一致：
      `Scaffold` + `AppBar` + `ListView`，不再是弹窗。
- [ ] 关于弹窗移除 `检测版本更新` 按钮与 `about.updateMessage` 文案；「关于」只保留：
      赞助卡片、当前版本（版本名 + 构建号）、反馈链接、软件日志（逐版更新条目）、
      诊断日志、网络诊断、反馈交流群。
- [ ] 更新页入口：关于弹窗里留一行「检查更新」跳转（或按最终版式放到设置/个人页），
      个人页胶囊 `_UpdateCapsule` 的点击也改为打开该页。
- [ ] 自动检查发现新版本时的弹窗（`showUpdateDialog`）保留，但其中「立即更新」
      要么复用同一份进度状态，要么跳转到更新页继续——不允许出现"弹窗里下载中、
      更新页毫不知情"的两份状态。
- [ ] 更新页需要能显示"当前已是最新版本"的确切结论：用
      `NoticeRepository.remoteUpdate()` 取远端指针、`hasNewerVersion()` 判断本机
      是否落后（`checkVersionUpdate` / `VersionCheckResult` 已随收敛删除），
      不要另写一套比较逻辑。

### 2. 进度与速度的数据层

- [ ] `AppUpdateService.downloadAndOpenUpdateApk` 增加进度回调（或改成返回
      `Stream<UpdateProgress>`），`_downloadFile` 把 `stream.pipe(sink)` 改为
      `await for (final chunk in response.stream) { sink.add(chunk); ... }`，
      累计已下载字节并回调。
- [ ] 总大小取 `response.contentLength`：CDN 缺失该响应头时按"未知总大小"处理，
      进度条退化为不定长，不报错。
- [ ] 速度：用滑动窗口（例如最近 1–2 秒的字节增量）算瞬时速度，避免单块抖动；
      同时保留平均速度（总字节 / 总耗时）作为兜底显示。
- [ ] 进度同步节流：回调可能每块都来，UI 侧按 ~100–200ms 合并一次 `notifyListeners()`，
      避免高频重建。
- [ ] 状态收敛为一个更新状态模型（建议字段）：
      `phase`（idle / checking / downloading / installing / done / failed）、
      `downloadedBytes`、`totalBytes?`、`bytesPerSecond`、`startedAt`、`message`。
- [ ] 合并两套下载编排：`AboutViewModel.checkAndInstall` 与
      `NoticeViewModel.installPendingUpdate` 收敛到同一个 ViewModel（或让后者转调
      前者），页面与弹窗都只观察它，避免逻辑与文案再次分叉。
- [ ] 进度状态放在共享 ViewModel 而不是页面 State：下载中离开更新页再回来，
      仍能看到当前进度。

### 3. UI：进度条与网速条

- [ ] 进度条：`LinearProgressIndicator(value: downloaded / total)`；总大小未知时
      `value: null` + 已下载字节数文本。
- [ ] 网速条：速度文本（如 `1.2 MB/s`）+ 一条随速度变化的指示（横向条形或最近
      若干采样点的迷你柱状图）。注意速率量级跨度大（KB/s 到 MB/s），需要非线性
      映射，否则慢速时条形几乎不可见。
- [ ] 辅助信息：`已下载 12.4 MB / 38.8 MB`、预计剩余时间（仅总大小已知时显示）、
      当前阶段文案（检查中 / 下载中 / 等待系统安装 / 已完成 / 失败原因）。
- [ ] 单位与格式统一：`KB` / `MB` 换算、保留一位小数、速度与体积用同一套格式化函数。
- [ ] 深浅色主题下都能看清（沿用 `AppColors` 的既有取色，不新造颜色）。
- [ ] （可选）取消下载：`http.Client` 侧主动 abort + 删除半截文件；做的话要考虑
      "取消后是否算失败"的文案与按钮状态。

### 4. 边界情况

- [ ] 断网 / CDN 超时：目前 `_downloadFile` 没有超时设置，加超时并给出可重试的失败态。
      （`DNS_RESILIENCE_TODO.md` 里关于"网络失败要给明确文案"的结论同样适用。）
- [ ] 下载中途切后台再回前台：与 `NoticeViewModel.resumeTtl` 的刷新机制不冲突。
- [ ] 同名半截文件：现有实现是写之前 `file.delete()`，改造后必须保留这一步。
- [ ] 长时间零字节（服务器挂起）：按速度停滞超时判定失败，而不是无限等待。
- [ ] 已下载安装包的管理（`downloadedUpdatesBytes` / `clearDownloadedUpdates`）
      与新进度状态的关系：更新页可顺带显示"已下载的安装包占用"，复用存储清理页的入口。

### 5. 文档与测试

- [ ] `../README.md` / `../RELEASE_NOTES.md` 中描述「关于」页面构成的部分同步更新。
- [ ] 单测：进度回调的分块累计、总大小未知、速度窗口计算、节流合并；
      页面状态机（检查 → 下载 → 完成 → 失败）与重试路径。

## 明确不做

- 不做后台静默下载与自动安装：下载仍由用户主动发起（与现有
  `AboutViewModel` / `NoticeViewModel` 的边界一致）。
- 不做断点续传与多线程分块下载：安装包是 CDN 上的静态文件，收益有限、复杂度高。
- 不为进度引入 `dio` 等新依赖：现有 `http` 的流式响应足以统计进度。
- 不在 Web 端展示 APK 更新（`shouldShowApkUpdate == false` 的行为保持不变）。
- 不把「关于」里的诊断日志 / 网络诊断一并搬进更新页——它们是排障入口，留在关于/
  设置里即可。

## 验收标准

- 「关于」里不再出现任何"检查更新 / 下载安装包"的操作按钮；两个页面职责不重叠。
- 更新页一页内完成：检查 → 展示版本说明 → 下载（进度条 + 网速 + 已下载/总大小）
  → 拉起系统安装 → 结果反馈。
- 总大小未知时进度条退化为不定长且不报错；下载失败有明确原因与重试入口。
- 下载过程中离开更新页再回来，进度仍在继续显示；自动检查弹出的更新弹窗与更新页
  看到的是同一份状态。
- 全程不新增第三方依赖，Web 端行为不变。
