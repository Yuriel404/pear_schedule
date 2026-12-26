# 梨课程 · Flutter MVVM 重构版

本项目由 `D:\wkspace\njust_schedule` 的当前代码迁移而来，包含原项目尚未提交的登录页面和依赖配置修改。原项目文件保持不变。

按照 [Flutter 官方架构指南](https://docs.flutter.dev/app-architecture/guide) 将应用分为 View、ViewModel、Repository、Services 四层。保留原有业务功能；按用户要求统一 IDS 登录，并修复课表卡片文字溢出及横向滚动。左侧小节与时间始终一起布局，高度不足时整体缩放。

## 版本更新说明

当前 Web 预览版 **v1.1.8preview**（构建号 10113）已发布到
[`NJUSTSchedule_WebPage`](https://github.com/NJUST-OpenLib/NJUSTSchedule_WebPage)，
供网页用户先行体验；Android / iOS 正式包仍按 v1.1.8 的发布流程准备（正式构建号
以 `tool/release_version.json` 为准）。本版主线是蹭课查询
（新拆的「教师课表查询」/「课程查询」两个入口）与「导出到日历」，另含课表页
下拉刷新、课表行高与「课表同步」设置、考试 / 成绩提醒、更新链路加固等。

完整的逐项更新日志、版本对照与发布状态见 [RELEASE_NOTES.md](RELEASE_NOTES.md)。
面向用户的更新提示文案分布在三处，措辞与 RELEASE_NOTES 保持一致：

- `RELEASE_NOTES.md`：完整的、按「新增功能 / 优化与调整 / 问题修复」分类的更新日志；
- `release/package_info.json`：远端版本指针，其 `version` / `versionCode` 与 `notes`
  驱动应用内「发现新版本」弹窗；
- `release/notice.json`：应用内公告（发布后展示的「欢迎使用 vX.Y.Z」提示）。
- `release/semester_dates.json`：云端学期开学日期源副本，发布时与公告一起上传 CDN。

## 启动与本地缓存

已同意使用协议时，应用先恢复本地课表、自定义课程、成绩、考试和设置；有课表缓存便立即展示课表。保存了账号时继续后台登录与同步，成功后更新数据，失败时仍保留缓存，后台认证状态变化不会打断用户正在查看的页面。没有缓存时先展示个人页面，首次同步取得课表后进入课表；如果用户已经主动切换页面，则保留其选择。

Web 代理配置及会话在首次网络请求时按需初始化，不再阻塞应用首屏。上述行为以应用已加载且本地存储可用为前提；首次访问网页仍需要加载应用资源。

## 退出登录与本地数据

退出登录只清除与本账号身份强相关的敏感数据：登录态、学号/密码凭据、账号类型与会话 Cookie。课程备注、自定义课程、课表/校历/成绩/考试缓存、设置与图片缓存均保留——它们不含凭据，同一学号重新登录后原样可用（实现见 `lib/repositories/account_repository.dart` 的 `logout`）。

上一次登录的学号也刻意保留，它承担两件事：

- 判断本次登录是否换了账号：同一学号重登不会被误判为换号而清空本地缓存；换了学号则绝不复用上一个账号的会话与缓存，防止串号；
- 作为本地数据「按学号分档」的命名空间：备注存档与自定义课程各归各的学号，不同学号之间互不读写。

会话 Cookie 本身也绑定学号持久化（`lib/services/session_persistence.dart`）：换号登录时上一个账号的会话一律作废，避免误把旧会话登进别人账号。

## Web 代理与直连测试结论

用户在 `https://course.simpleclover.top`（现线上地址为 `https://course.njust.store`）实测直连 IDS 登录页，浏览器报告学校响应缺少 `Access-Control-Allow-Origin`，请求被 CORS 策略拦截。因此已恢复默认 Web 代理，`assets/runtime_config.json` 中的代理配置重新生效。

正常运行或构建默认使用代理。诊断时仍可通过 `--dart-define=WEB_USE_PROXY=false` 临时启用直连；开关位于 `lib/services/web_network_options.dart`。当前自定义代理地址为 `https://proxy-service.njust.store/`。实测其 `/__proxy__/session` 会按请求来源回显 `Access-Control-Allow-Origin` 并返回 `Access-Control-Allow-Credentials: true`，因此本地 `flutter run -d chrome` 的来源也能直连该代理，不受 CORS 限制；完整的本科 IDS 登录流程尚未端到端验证。

## 运行

在本目录执行：

```powershell
flutter pub get
flutter run
```

使用 `flutter devices` 查看可运行的平台，或通过 `flutter run -d <设备ID>` 指定设备。已在 Flutter 3.47.4 / Dart 3.13.3 环境执行验证；`pubspec.yaml` 保留原项目 SDK 约束和业务依赖。

Web 构建和本地服务：

```powershell
dart run tool/sync_web_version.dart   # 同步加载页显示的版本号（见下）
flutter build web
dart run tool/web_server.dart --host=127.0.0.1 --port=8080
```

打开 `http://127.0.0.1:8080`。

`web/manifest.json` 的 `version` 决定加载页上「梨课程网页版 x.y.z」显示什么，以 `pubspec.yaml` 为唯一事实来源，由 `tool/sync_web_version.dart` 写入：`tool/release.dart` 发版时会自动调用，CI 的 Web 构建也已前置该步骤，不必再手工维护。脚本沿用文件原有的缩进与行尾风格，值相同时不写盘，不会留下无意义的 diff。`assets/runtime_config.json` 继承了原项目的自定义代理地址；如需使用上述服务器内置代理，将该文件配置为 `{"useCustomProxy": false, "proxyBaseUrl": ""}` 后重新构建。单独运行 Flutter Web 开发服务器并不会提供 `__proxy__` 接口。

`--web-root=<目录>` 可指定静态资源目录（默认 `build/web`）。这个服务器用纯 Dart 运行，不能引入 Flutter：`lib/services/njust_session_io.dart` 只依赖 `diagnostic_sink.dart` 这个纯 Dart 接口，改动它的 import 时要保持这一点，否则 `dart run` 会因 `dart:ui` 不可用而启动失败。

服务器的安全边界：

- 静态资源由 `shelf_static` 提供，带编码的 `..`（如 `/..%2f`）和指向根目录外的符号链接都返回 404；没有扩展名的前端路由回落到 `index.html`，缺失的资源文件仍是 404。
- 内置代理只转发到 `https://bkjw.njust.edu.cn`、`https://ids.njust.edu.cn`、`https://ehall2.njust.edu.cn`、`https://yjs.njust.edu.cn`、`https://error.njust.edu.cn` 这 5 个来源（协议、主机、端口都要一致），首个地址和每一跳重定向都要校验，不在名单内的返回 403。学校新增站点时，改 `tool/web_server.dart` 里的 `_allowedProxyOrigins`。

验证（会真实执行 `dart run tool/web_server.dart` 并请求 `/`，只访问本机）：

```powershell
flutter test test/tools/web_server_security_test.dart test/services/njust_session_redirect_test.dart
```

### Web 部署（`NJUSTSchedule_WebPage`）

线上地址：`https://course.njust.store`。静态站点由独立仓库
[`NJUST-OpenLib/NJUSTSchedule_WebPage`](https://github.com/NJUST-OpenLib/NJUSTSchedule_WebPage)
的 `main` 分支提供，源工程只负责构建与推送。首屏加载页是 `web/index.html`
里的纯 HTML/CSS（不是另建的静态页），随 `flutter build web` 一起产出，并从
`manifest.json` 读取 `version` 显示在「梨课程网页版」后面；当前线上为
`1.1.8preview`。本地部署克隆默认放在 `.codebuddy/webpage-deploy`
（已被 git 忽略），首次需手动克隆：

```powershell
git clone git@github-njust-openlib:NJUST-OpenLib/NJUSTSchedule_WebPage.git .codebuddy/webpage-deploy
```

发布（脚本会自动构建、覆盖产物、校验版本、提交；`--tag` 打标签）：

```powershell
# 正式版：版本名与构建号取自 pubspec.yaml
dart run tool/deploy_web.dart --tag

# 预览版：源版本用合法 semver（1.1.8-preview），产物展示名可写成 1.1.8preview
dart run tool/deploy_web.dart --display-version=1.1.8preview --tag

# 只把已有 build/web 推上去（不重新构建）
dart run tool/deploy_web.dart --no-build --display-version=1.1.8preview --tag

# 确认无误后推送（也可在 --push 时用 --push-url 指定 SSH 地址）
dart run tool/deploy_web.dart --no-build --display-version=1.1.8preview --tag --push `
  --push-url=git@github-njust-openlib:NJUST-OpenLib/NJUSTSchedule_WebPage.git
```

要点：

- `pubspec.yaml` 的版本名必须是 Flutter 能识别的合法 semver；预览版写
  `1.1.8-preview+10113`，构建时由脚本传 `--build-name=1.1.8preview`，因此
  `version.json` 与产物里的 `manifest.json` 都显示 `1.1.8preview`，而源文件、
  CI 的 `sync_web_version --check` 仍保持一致；
- **版本名里的 `preview` 不参与数字比较**：App 的 `compareAppVersions` 与后端的
  `VersionComparator` 都只取数字段，`1.1.8preview` 会被当成 `1.1.8`。因此任何
  更新判断都必须优先使用 `versionCode`（预览版 `10113` > `1.1.8` 的 `10112`），
  不能只看 `versionName`；
- **不要把 Web 预览版本写进 `release/package_info.json`**：那是 APK 更新指针，
  写了之后 Android 用户会被提示更新到一个只有 Web 产物、没有 APK 的版本。
  预览版只通过 `NJUSTSchedule_WebPage` 分发；
- 脚本整体覆盖部署仓库的产物，只保留 `.git`、`.nojekyll`、`README.md`、
  `CNAME`、`.gitignore`，避免上一版残留文件被带上线；
- 部署仓库的 `README.md` 说明站点结构、构建与回滚流程，改部署流程时两边都要更新；
- 推送需能访问 `NJUST-OpenLib/NJUSTSchedule_WebPage` 的凭据；本机按既有约定走
  SSH 别名 `github-njust-openlib`，不要用没有 `workflow` scope 的 HTTPS token。

### Web 产物体积的两处坑（图标与字体）

`web/` 下的图标 Flutter 不会自动缩放：曾直接把 1648×1648 的源图拷进去，`favicon.png` 和 `web/icons/*.png` 每个都是 1.7MB，浏览器还得按 `manifest.json` 声明的尺寸在设备侧再缩一次。现在由 `tool/gen_web_icons.py` 按声明尺寸重采样（512/192/maskable 512/192，favicon 64），合计约 320KB：

```powershell
python tool/gen_web_icons.py   # 需要 Pillow：pip install pillow
```

仅在 `assets/icon/app_icon.png` 变动后需要重跑，产物已入库。

字体方面，Web 端没有随包发布的中文字体：Skia 排版遇到缺字形时会按 `web/flutter_bootstrap.js` 里的 `FONT_FALLBACK_BASE_URL`（默认 `https://fonts.gstatic.com/s/`）下载缺失字形，中文拉的是 Noto Sans SC 分片、表情是 Noto Color Emoji，所以首屏文字要等这些下载完成才画得出来，`index.html` 里已用 `preconnect` 提前握手。

这里要注意：**Web 端做不到「用系统字体」**。文本由 CanvasKit/Skwasm 里的 Skia 自己排版，它拿不到浏览器的系统字体（Flutter 3.47 已移除 HTML renderer，`flutter build web` 也没有 `--no-web-font-fallback` 这类开关），缺字形的结果只能是豆腐块，而不是退回系统字体。真正能用的两条路是：

1. 换下载源：把 gstatic 上的 woff2 按原路径放到自己的静态目录（或 nginx 反代 + `proxy_cache`），构建时指定
   ```powershell
   flutter build web --web-define=FONT_FALLBACK_BASE_URL=https://你的域名/fonts/
   ```
   行为与默认完全一致，没有视觉差异。作为容量参考，产物里登记的分片：Noto Sans SC 101、TC 105、HK 109、JP 124、KR 124、Color Emoji 12、Roboto 1，运行时只按需拉用到的那几片。
2. 自带字体（pubspec `fonts:` + `fontFamily`）：这才相当于「固定成某一套字体」。代价是只能打 ttf/otf（Flutter 不吃 woff2），中文字体子集化后通常也要 1–3MB，且要在 Flutter 端统一 `fontFamily` 才会和移动端一致；动态文本（课程名、公告、姓名）可能撞上子集外的生僻字，且字形度量变了会影响换行密度，课表格子/大字号这类敏感布局需要重新目视确认。

除这两项之外，`main.dart.js`（约 4.4MB）与 CanvasKit（`canvaskit/*.wasm`，运行时按浏览器挑一份下载）是 Flutter Web 的固有体积，部署侧开 gzip/brotli 才有明显收益。

## 发布与签名

发布所需的签名密钥**不在仓库内**。新维护者必须先拿到它，否则构建出的 release 包无法安装到已有用户设备上。

完整的可复用发布步骤、踩坑记录与最近一次发布的实际数据见 [`docs/发布流程.md`](docs/发布流程.md)。

### 签名密钥（固定不变）

- 密钥：存放于仓库之外（备份见 `laptop-android-key.7z`，其中 `debug.keystore` 即发布密钥）
- 配置：`android/key.properties`，**不入库**（见 `.gitignore`），需要在本地放置后才能构建 release
- 证书指纹，构建后可用 `apksigner verify --print-certs <apk>` 核对，必须一致：

```text
SHA-256: 64:C3:4F:46:CD:C5:30:22:36:2C:F1:C7:70:D2:67:FB:66:74:49:B5:ED:A9:4E:D2:CF:15:39:FE:BC:42:5A:7F
```

**不要重新生成密钥。** 签名一旦变化，已安装用户会被系统拒绝升级（报「签名冲突」），只能卸载重装。缺少 `android/key.properties` 时 release 构建会**直接失败**并给出指引，不再退回 debug 签名 —— 早期版本正是用 debug 签名发布的，而 debug 密钥随机生成于每台机器，导致不同机器构建出的包签名互不相同。

已知断点：1.1.3 及更早版本由另一把已不可得的密钥（`5F059810…`）签署，因此**从 1.1.3 升级必须先卸载旧版**；1.1.4 及之后可直接更新。

### versionCode 自动递增

versionCode 由 `tool/release.dart` 统一管理，不要手工修改 `pubspec.yaml` 里的 `+` 编号：

```powershell
dart run tool/release.dart                    # 构建 release APK，按需分配 versionCode
dart run tool/release.dart --no-build         # 只更新版本号，不构建
dart run tool/release.dart --bump             # 强制递增（同一版本需要重新打包时）
dart run tool/release.dart --no-bump          # 不递增，仅使用已有编号
dart run tool/release.dart --format=appbundle # 改为构建 AAB（也可用 both）
dart run tool/release.dart --target-platform=android-arm64  # 只打 arm64，约 21MB（默认约 38MB）
dart run tool/release.dart --no-package-info  # 构建但不改 release/package_info.json
dart run tool/release.dart --start=<N> --step=<N>
dart run tool/release.dart --dry-run          # 只打印将要发生的变化，不写文件
dart run tool/release.dart --verify           # 校验 pubspec 与状态是否一致（适合 CI）
```

也可以用环境变量 `RELEASE_BUMP=1` 或 `RELEASE_BUMP=0` 代替 `--bump` / `--no-bump`。

规则：

- 编号与历史存放在 `tool/release_version.json`（起始值、步长、每个版本对应的编号、发布历史），**随版本一起提交**以便追溯
- **同一个 versionCode 不得分配给两个不同版本**（脚本在分配前查历史，撞号直接失败）；编号本身**允许跳号**，只要不与历史重复、且比已安装用户的更大即可
- 每次运行默认在当前编号上 `+步长`（默认 1）；同一版本号重复构建**不会**复用编号，需要沿用当前编号请显式加 `--no-bump`
- 构建 APK 后自动把 `version` / `versionCode` / `sha256` 写进 `release/package_info.json`（保留 `notes`），并回读校验摘要与产物一致；不想改指针时加 `--no-package-info`（地址不必写进指针：App 内置按版本名拼接的模板）
- 不走脚本的 `flutter build apk --release` **不会**改动任何版本号，日常调试不受影响
- 构建完成后会用 aapt2 读取产物实际的 versionCode，与分配值比对
- 默认只为 `android-arm` / `android-arm64` 构建（约 38MB）；`x86_64` 只有模拟器需要，放进发布包会多占约 21MB。**注意**：控制在 `build.gradle.kts` 里配 `ndk.abiFilters` 是无效的，会被 Flutter 的 `--target-platform` 覆盖，必须走脚本参数
- 只保留 `android-arm64` 可再降到约 21MB，代价是不再支持 32 位 ARM 老设备

发布流程：修改 `pubspec.yaml` 的版本号（例如 `version: 1.1.6`，`+编号` 可留空）→ 运行脚本 → 提交 `pubspec.yaml` 与 `tool/release_version.json`。

`+编号` 留空时脚本按「历史已分配的最大编号 + 步长」分配，**不会**退回起始值（否则 versionCode 变小，已安装用户装不上新包）。例如上一版是 `1.1.6+10107`，改成 `version: 1.1.7` 后脚本会分配 `10108`。

### 版本指针（发布给用户）

用户端检测更新、公告、云端校历与功能开关分别读 CDN 上的 `package_info.json`、
`notice.json`、`semester_dates.json` 与 `feature_flags.json`（**App 运行时只认 CDN，不读仓库**）：

```text
https://course-cdn.njust.store/NJUSTSchedule/package_info.json
https://course-cdn.njust.store/NJUSTSchedule/notice.json
https://course-cdn.njust.store/NJUSTSchedule/semester_dates.json
https://course-cdn.njust.store/NJUSTSchedule/feature_flags.json
```

这些文件的**源副本**放在仓库 `release/` 下：它们是人工维护、随版本提交的发布输入（便于追溯公告与校历改动），发布时改完再上传到 CDN。发布时除了把 APK 上传到 `.../releases/download/<版本>/app-release.apk`，还要把 `release/package_info.json` 的 `version` 改成新版本（例如 `v1.1.5`），上传公告与校历文件，并**刷新 CDN 缓存**。版本指针响应为 `Cache-Control: max-age=3600`，不刷新时用户可能一小时后才看得到新版本。`deploy/`（已被忽略）只用于临时存放构建出来的 APK。

#### `feature_flags.json` 的功能开关

控制审核中 / 灰度功能是否对用户可见。当前只有一个开关：

| 字段 | 作用 | 说明 |
| --- | --- | --- |
| `baiduNetdisk` | 百度网盘备份入口 | `true` 才开放；缺省 / `false` / 拉取失败一律置灰提示「即将开放」 |

百度网盘 OAuth 应用审核通过、CDN 文件改为 `true` 并**刷新缓存**后，用户重开备份页即可使用，无需发版。App 端有 10 分钟进程内缓存，开关变更不是秒级生效。

审核期需要验收功能时不必改 CDN：在「备份与恢复」页**长按「备份包含」标题**打开开发模式面板，把「百度网盘备份」切成「开启 / 关闭 / 跟随云端」即可，选择立即生效。面板同时显示云端当前值（「云端：开启 / 关闭」），方便判断是否被覆盖。开发模式只存在内存里，重启 App 自动恢复；正式包同样可用，入口是隐藏长按，避免普通用户误触。

#### `notice.json` 的字段

每条公告是 `items` 数组里的一项，除 `title` 外全部可选：

| 字段 | 作用 | 说明 |
| --- | --- | --- |
| `id` | 去重标识 | 看过一次就不再弹；不写时退化为 `title`。**改文案要换 id**，否则老用户看不到新文案 |
| `title` / `body` | 标题 / 正文 | `title` 必填，缺了整条被跳过；`body` 里用 `\n` 换行 |
| `url` | 「查看详情」链接 | 不写则不出现该按钮 |
| `level` | 写 `warning` 时按警告样式强调 | 用于停服维护一类 |
| `minVersion` / `maxVersion` | 只对某个版本区间投放 | 按版本名比较（`1.1.7-10109` 按 `1.1.7` 算），与时间窗是「并且」的关系 |
| `startAt` / `endAt` | 定时生效 / 定时下线 | ISO-8601 文本，**建议带时区**（`"2026-10-20T08:00:00+08:00"`）；两端都含该时刻 |

时间窗由客户端判断——远端是静态文件，不会到点自己改内容，所以：

- 定时生效/下线**不需要重新上传 CDN**，但用户要等到下一次检查才看得到变化（检查发生在启动与回到前台，后者 30 分钟内不重复）；
- 未到点的公告不会被记成已读，到点后仍会正常弹出；
- 时间写法解析不出（`"待定"`、`"10/20"`）或 `startAt` 晚于 `endAt` 时，整条按"不限时间"处理：宁可多展示，也不要让公告对所有人生效不了。

#### 网页端不做更新检查（约定，勿改回）

**Web 端没有、也不应该有「检查更新」入口和更新提示。** 这不是遗漏，是刻意设计：

- 网页端没有"安装新版本"这回事——用户刷新页面就是最新的，比对版本号没有意义；
- 若照样比对，就会弹出一个「立即更新」点了也装不了的更新弹窗（以及右上角「发现新版本」胶囊），属于纯干扰。

落地方式（改动的入口都在这里）：

| 位置 | 行为 |
| --- | --- |
| `AppUpdateService.shouldShowApkUpdate`（`app_update_service_web.dart`） | Web 端为 `false`，关于页据此隐藏「检查更新」按钮 |
| `NoticeViewModel.checksForUpdates` | Web 端为 `false`：**连请求都不发**，也不产出 `pendingUpdate` / `availableUpdate` |
| 右上角「发现新版本」胶囊（`login_page.dart`） | 取 `availableUpdate`，Web 端恒为空，因此不会出现 |
| 公告（`RemoteNotice`） | 与更新互不影响，Web 端照常展示 |

因此：新增任何与"版本更新"相关的提示时，都要先过 `checksForUpdates` 这道闸，否则会在网页端冒出来。单测 `test/viewmodels/notice_view_model_test.dart` 的「Web 端不检查也不提示更新，公告照常展示」守着这条约定。

桌面端（Windows / macOS / Linux）当前仍会提示更新，点「立即更新」会回显「当前平台不支持自动下载安装 APK」——这是已知行为，与 Web 端的"完全不提示"不同，不要混为一谈。

### 自动构建与发布（GitHub Actions）

三个 workflow，分工是「push 只检查、main 上出 dev 测试包、打标签才发布」：

| 文件 | 触发 | 做什么 |
| --- | --- | --- |
| `.github/workflows/ci.yml` | 任意分支的 push / PR | 依赖源检查、`flutter analyze`、全量 `flutter test`、`tool/release.dart --verify`。**不构建 APK、不产出任何发布物**（原生层编译由 dev-build / release 的真实出货路径验证） |
| `.github/workflows/dev-build.yml` | push 到 `main`；或手动 `workflow_dispatch` | 出 **dev 测试包**：先跑 analyze + test，通过后构建 debug APK（用 Secrets 里的发布密钥签名），挂到 [`dev` 预发布](https://github.com/Yuriel404/pear_schedule/releases/tag/dev)（历史包累积保留）。不产生 `v*` 标签、版本名带 `-dev.` 后缀、不递增 versionCode、不动 CDN 版本指针 |
| `.github/workflows/release.yml` | 推送 `v*` 标签；或手动 `workflow_dispatch` | 用 Secrets 里的密钥构建已签名 release APK，核对证书指纹，上传产物；打标签时同时创建 GitHub Release（手动触发默认只出内测产物，不建 Release） |

#### Dev 测试包（未打正式标签的版本）

dev 包解决「想在正式发布前把当前 main 装到设备上试」的问题：

- **debug 构建 + 发布签名**：与正式包同一签名，`adb install -r` 可直接覆盖正式包安装并保留应用数据；构建前会用 apksigner 核对证书指纹，与正式包不一致直接失败；
- **版本名区分、编号不跳**：dev 包版本名为 `<正式版本名>-dev.<日期>.<短哈希>`（如 `1.1.7-dev.20260930.abc1234`，构建时经 `--build-name` 注入，不改任何文件）；versionCode 沿用 pubspec 已提交值——不递增、不消费发布编号，正式发布不会因 dev 包出现编号跳跃。「构建信息」面板里看到 `-dev.` 后缀即知是测试包；
- **更新检测行为**（有单测锁定）：dev 包比同号正式包「新」，发布同版本正式包时不会对 dev 用户催更；下一个正式版（如 v1.1.8）发布后仍正常提示升级；
- 产物文件名用「日期 + 提交短哈希」区分（`pear-schedule-dev-YYYYMMDD-abcdef.apk`）；
- **历史保留**：每次构建以「日期 + 提交短哈希」独立资产名追加到 `dev` 预发布页，历次 dev 包持续累积、不过期（`--clobber` 仅保证同一次构建重跑时幂等覆盖）。刻意**不上传 Actions Artifacts**——那是 500 MB 私有仓库存储配额的消耗大户，且与 Release 页完全重复；
- Release 标记为 prerelease 且不标 latest，不会被用户端更新检测误认——`package_info.json` 指向的正式地址不含它；
- 注意：dev 包的 versionCode 与正式包相同，正式包发新版后要再装旧的 dev 包会被系统拒绝降级，先装新 dev 或等下一版即可。

### 本地 push 前把关（git 钩子）

希望「本地测试没有问题才允许 push」：仓库提供 `githooks/pre-push`，push 前自动跑 `flutter analyze --no-pub` 与 `flutter test --no-pub`，任一失败则中止 push。启用（每个克隆执行一次）：

```powershell
git config core.hooksPath githooks
```

说明：

- 钩子只在本地生效，GitHub 无法在 push 前拦截，`ci.yml` 仍是服务端兜底；两边跑的是同一套命令；
- 确实需要绕过时（例如只推文档）：`git push --no-verify`，CI 会替你把关；
- 日常本地习惯不变：改完代码照常 `flutter analyze` / `flutter test`，钩子只是防忘。

推荐节奏：`dev` 上开发 → 合并 `main`（**合并本身不发布**，半成品进来也不会被发出去；合并后 dev-build.yml 自动出 dev 测试包供安装验证）→ 认为可以发了再打标签：

```powershell
# 1. 在 dev 上分配新版本号（同时更新 pubspec.yaml 与 tool/release_version.json）
dart run tool/release.dart --no-build
git add pubspec.yaml tool/release_version.json
git commit -m "chore(发布): 分配 v1.1.6 编号"

# 2. 合并进 main，然后打标签（标签必须落在 main 上，CI 会校验）
git checkout main; git merge --no-ff dev; git push origin main
git tag -a v1.1.6 -m "v1.1.6"
git push origin v1.1.6
```

CI 依次拦住四类错误，全部通过才创建 Release：

1. `pubspec.yaml` 的编号与 `tool/release_version.json` 不一致（手改了 `+编号`）；
2. 标签名与 `pubspec.yaml` 的版本名不一致（例如标签 `v1.1.7` 而版本还是 `1.1.6`）；
3. 标签所在提交不在 `main` 上（从半成品分支误发）；
4. 产物签名指纹与本文档记录的 SHA-256 不符（签名变化会让老用户无法升级）。

需要配置的 Secrets（仓库 Settings → Secrets and variables → Actions）：

| Secret | 内容 |
| --- | --- |
| `KEYSTORE_BASE64` | 发布密钥（`laptop-android-key.7z` 里的 `debug.keystore`）的 base64 |
| `KEYSTORE_PASSWORD` | keystore 口令 |
| `KEY_ALIAS` | 密钥别名 |
| `KEY_PASSWORD` | 密钥口令 |

生成 `KEYSTORE_BASE64`（PowerShell）：

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("D:\path\to\debug.keystore")) | Set-Clipboard
```

再加一道保险：在 Settings → Environments 里给 `release` 环境配置 Required reviewers，推送标签后需要人工批准才真正执行构建发布。

构建完成后 Job Summary 会列出仍需人工完成的步骤：确认 CDN 上能下载到该 APK（若 CDN 未镜像 GitHub Release，需手动上传）、把 `package_info.json` 的 `version` 改成 `v<版本>`、刷新该路径缓存。Web 产物由同一次运行的 `web-dist` artifact 提供，按上文「Web 部署（`NJUSTSchedule_WebPage`）」用 `tool/deploy_web.dart` 发布。

### 学期开学日期（云端校历）

学生端自定义的 CDN JSON：**一个文件里包含全部学期的开学日期**（源副本见
`release/semester_dates.json`，格式示例见 `semester_dates.sample.json`）：

```text
https://course-cdn.njust.store/NJUSTSchedule/semester_dates.json
```

- `semesters[].term` 用教务系统下拉框的取值（`xnxq01id`，例如 `2026-2027-1`）；写成可读名称（`2026-2027学年第1学期`）也能匹配
- `semesters[].startDate` 为该学期第 1 周周一的日期，`2026-08-24` / `2026/8/24` 均可
- 缺少某个学期不算错误：App 只提示「云端暂未提供该学期」，学生仍可手动设置
- 拉不到、格式不对一律静默（同更新检测与公告的契约），不产生任何用户可见的错误

### 依赖源

`pubspec.lock` 记录的是 pub.dev 官方源。若环境中设置了 `PUB_HOSTED_URL` 指向镜像，`pub get` 会把上百个包的地址改写成镜像地址，产生大量无关改动。提交前请确认 `pubspec.lock` 中只出现 `https://pub.dev`。

## 导出到日历（约定）

设置 → 课表显示 → 导出到日历：把当前学期的教务课程、自定义课程与考试生成标准 iCalendar（.ics）文件，交给系统分享面板由日历应用导入（实现见 `lib/services/calendar_export_service.dart`）。

不直接写系统日历是有意的：那需要申请日历读写权限、Web 端完全不可用，且各家系统日历行为差异很大；导出 .ics 则是一份纯 Dart 代码覆盖 Android / iOS / 桌面 / Web，也不需要任何权限。改这条链路前请确认不会把 Web 端落下。

- 日期由「学期开始日期」推算：`第 N 周星期 X = 学期开始日期 + (N-1)×7 天 + 星期序号`（0 = 周一）。没有设置开学日期时不提供导出，避免算出错误日期。
- 每门课按生效周次展开成具体日期的 VEVENT，不用 `RRULE` 描述「每周重复」：单双周、中途停课这类不连续周次用重复规则表达很容易被日历应用算错。
- 时间写成 `TZID=Asia/Shanghai` 并附带 VTIMEZONE，设备跨时区也不会错点。
- UID 由「课程 ID + 周次」生成且保持稳定：重复导入同一份课表覆盖旧日程，不会叠出重复课表。
- 第 14 小节是「网课」，没有钟点，退化为全天日程且不设闹钟。
- 描述（周次、节次、教师、地点、备注）默认每条一行：换行按 RFC 5545 写成 `\n`，华为、Google、Apple 日历都能还原成真实换行。导出页另有「单行 · 分隔」一档，给不还原 `\n`、会把字面量 `\n` 显示出来的日历应用兜底。
- 页面底部的按钮与末项内容都要叠一层 `bottomSafePadding(context)`（`lib/widgets/bottom_safe_area.dart`）：老式三键导航会在屏幕底部压掉一条系统栏，不留出来按钮会被盖住或点错。已有 `SafeArea` 的 `root_page` / `teacher_schedule_page` / `free_classrooms_page` 不用重复处理。

## 统一登录

本科生、研究生共用学号与 IDS 密码输入，不再手动选择身份。去除学号两端空白、剥掉开头的字母前缀后，首位为 `9` 使用本科教务，其余使用研究生教务（`JY9123…`、`A9123…` 都是本科）。前缀不写死某几个字面量：学校出现过不止 `JY` 一种字母开头。旧缓存中的身份选项不再决定登录入口。

认证流程参考 `D:\wkspace\njust_sso_dart`：先通过 IDS 登录服务大厅，本科再访问 `http://bkjw.njust.edu.cn/njlgdx/indexsso.jsp`，消费 CAS 票据和教务服务端生成的一次性令牌，确认进入个人主页。研究生沿用服务大厅授权及研究生入口。两类账号均支持验证码；密码被拒绝后停止提交，重新操作时获取新的认证上下文。

本科业务接口统一使用 `bkjw.njust.edu.cn`。虽然它与原 `202.119.81.112:9080` 指向同一服务器，Cookie 仍按域名隔离，因此请求不混用这两个地址。本地 Dart 代理已增加本科域名，并与原生客户端共用 Cookie/跳转处理；自建代理可选 Go 版（`subprojects/go_proxy/`）或 Cloudflare Workers 版（`subprojects/cf-proxy/`），两者协议一致。自定义远程代理也必须能访问本科域名。

已保存的本科密码若属于旧教务系统且与 IDS 密码不同，需在统一登录页面改填 IDS 密码。

本地保存的凭据不做明文落盘：学号明文（非机密，便于排查与兼容旧版本），密码经混淆后存储（`lib/services/credential_obfuscation.dart`）。会话与凭据均绑定学号，杜绝账号间串用。

## 后台检查（Android）

考试安排会在学期中随时公布或调整、成绩也会陆续出分，只靠"打开 App 时刷新"容易漏看。因此 Android 端增加了一条后台通道：**在系统允许的条件下周期性检查考试与成绩，发现新增就发通知**。

- 开关：设置 → 隐私 → 数据收集与隐私政策 →「允许后台检查」，**默认关闭**（需用户本人打开）。它与「允许数据收集」是两件独立的事：后台查的是用户自己的考试与成绩、只存本机，不涉及匿名统计上报。
- 调度：`workmanager` 插件 + Android WorkManager，唯一任务名 `njust_background_sync`，周期 15 分钟（系统硬下限）并带 5 分钟 flex，只在有网络时运行。**实际执行时机完全由系统决定**：省电策略、Doze、应用待机分组都会让它延后，可能几小时才跑一次；不承诺"每 15 分钟一定执行"，也不用高频 Timer / 前台 Service 去逼近它。
- 请求量：每次执行只发两次请求（一次考试、一次成绩），沿用既有的错峰延时；不会轮询、不会常驻后台。
- 登录：只用本地保存的凭据静默登录（优先复用本地会话，失效则静默重登）。需要验证码或凭据失效时**静默结束**本次任务——不弹窗、不发错误通知、不循环重试，等下一次系统调度。
- 去重：复用前台同一套"新增判定"（`ExamScoreAlertService`），提示过的不再提示；考试改时间 / 改地点、成绩改分单独识别为"调整 / 更新"，用不同文案，不会被说成一场新考试或一门新出分的课。
- **提醒的两层各自一个开关**：「检查新考试 / 检查新成绩」决定后台查什么；「打开应用时弹窗提醒」与「发送系统通知」决定查到之后怎么告诉你。四项互不绑定：只想安静的人可以关掉通知只留进 App 时的弹窗，也可以反过来。两层状态分开记录，所以**通知发过一次之后，进 App 仍会再提醒一次**，不会出现"只剩通知栏一条"的情况。
- **检查记录可查**：每次后台运行都会留下一条记录（时间、结果、耗时、有没有新内容），在「检查记录」页查看；页面上还显示最近一次的结果。想立刻验证不必等 15 分钟，点「立即检查」跑的就是同一套代码。
- 失败处理：网络抖动与超时才让 WorkManager 退避重试；其余失败安全结束。教务返回空列表而本地有数据时判定为异常，**不覆盖本地存档**，不会把历史考试 / 成绩抹掉。
- 生命周期：关闭开关或退出登录都会取消任务；换号先清掉上一个账号的同步状态再注册，绝不把 A 的成绩提醒串到 B 名下。
- 权限：不申请电池优化豁免、自启动、后台定位，不使用前台服务（Manifest 里的 `FOREGROUND_SERVICE` 是 `workmanager` 插件合并进来的，本应用未开启前台服务）。

实现与约定见 [ARCHITECTURE.md](ARCHITECTURE.md)「后台同步（Android WorkManager）」；
调度参数、失败分类、去重规则与真机验证步骤见 [docs/后台同步.md](docs/后台同步.md)。

## 代码入口

```text
lib/
  main.dart                    启动应用（不等待网络）
  app/app.dart                 应用主题与根界面
  app/app_scope.dart           构造、注入、释放依赖
  background/                  后台周期同步（Android WorkManager）
  views/                       页面、路由、弹窗、输入控制器
  widgets/                     可复用界面组件与课表布局
  viewmodels/                  页面状态、筛选、计算、用户命令
  repositories/                数据接口、缓存、持久化与业务数据
  services/                    教务网络、存储、平台插件
  models/                      跨层数据对象
  data/                        课程时刻和颜色等静态配置
test/                          离线回归测试与替身
```

具体的分层职责、迁移映射和验证范围见 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 第三方开源许可

[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) 是第三方组件索引，覆盖四类来源：

| 来源 | 数量 | 是否随包分发 |
| --- | --- | --- |
| Dart / Flutter 运行时依赖（`pubspec.lock`） | 133 | 是 |
| Android 原生依赖（`gradlew :app:dependencies`） | 131 + 4 个 Flutter 引擎 AAR | 是 |
| 服务端与工具链（express、@edgeone/pages-blob；Go 无第三方模块） | 2 | 否 |
| 开发与构建期依赖（Dart dev + cf-proxy 构建工具） | 20 + 3 | 否 |

由脚本生成，不要手工编辑：

```powershell
flutter pub get
python tool/gen_third_party_notices.py                  # 生成
python tool/gen_third_party_notices.py --check          # 校验是否过期（CI 用）
python tool/gen_third_party_notices.py --scan-android   # 依赖变化后刷新 Android 快照
```

**许可证全文不在这份文件里重复**：Flutter 构建时会把 Dart 依赖的 LICENSE 汇总进产物中的
`NOTICES`（Web 端位于 `assets/NOTICES`）随包分发；Android 库的许可声明随各库 POM/AAR 分发。
应用内「账号页 → 关于 → 开源许可」走 Flutter 自带的 `LicensePage`，读的也是同一份数据。

另外一处需要留意：`flutter_blue_plus` 自 2.0.0 起把许可证换成了自制的 FlutterBluePlus License
（对营利性组织使用要求商业许可），本项目仍锁定在仍是 BSD-3-Clause 的 1.36.8，升级前先确认使用场景。

## 检查

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build web --no-pub
```

测试使用内存存储、模拟教务服务和 HTML 样本，不需要真实账号。真实本科/研究生登录、学校网络连通性、图片选择及 Android 安装更新仍需在目标设备上验证。

提交前建议本地跑一遍上述三条命令；CI（`.github/workflows/ci.yml`）会在每次 push / PR 时重复同样的检查。

为保留升级兼容性，Dart 包名、原生应用标识和持久化键延续原项目；新目录并不意味着设备上的独立应用身份。账号存储方式也保持原有 SharedPreferences 实现。

Web 通用代理的**完整说明**（协议规范、会话模型、CORS 处理、三份实现逐项对照、客户端接入与排障）见 [docs/Web代理.md](docs/Web代理.md)。服务端实现见 [subprojects/go_proxy/README.md](subprojects/go_proxy/README.md)（Go 版）与 [subprojects/cf-proxy/README.md](subprojects/cf-proxy/README.md)（Cloudflare Workers 版，协议与 Go 版一致）；另有 [tool/web_server.dart](tool/web_server.dart) 提供静态站托管 + 内置代理一体的 Dart 本地版。Web 端代理的初始化与配置读取见 `lib/services/web_proxy_*.dart`。

三份实现都有**目标源白名单**，但配置方式不同：Dart 本地版硬编码 `_allowedProxyOrigins`；CF 版读 `ALLOWED_TARGETS`（未配置拒绝全部）；Go 版读 `--allowed-targets` / `PROXY_ALLOWED_TARGETS`（未配置拒绝全部）。前端与代理不同源时，Go 与 CF 版还要各自配置来源白名单（`--allowed-origins` / `ALLOWED_ORIGINS`）。详见 [docs/Web代理.md](docs/Web代理.md) 第 5.1 节。其它附属服务见 [subprojects/README.md](subprojects/README.md)。
