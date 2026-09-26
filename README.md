# 梨课程 · Flutter MVVM 重构版

本项目由 `D:\wkspace\njust_schedule` 的当前代码迁移而来，包含原项目尚未提交的登录页面和依赖配置修改。原项目文件保持不变。

按照 [Flutter 官方架构指南](https://docs.flutter.dev/app-architecture/guide) 将应用分为 View、ViewModel、Repository、Services 四层。保留原有业务功能；按用户要求统一 IDS 登录，并修复课表卡片文字溢出及横向滚动。左侧小节与时间始终一起布局，高度不足时整体缩放。

## 启动与本地缓存

已同意使用协议时，应用先恢复本地课表、自定义课程、成绩、考试和设置；有课表缓存便立即展示课表。保存了账号时继续后台登录与同步，成功后更新数据，失败时仍保留缓存，后台认证状态变化不会打断用户正在查看的页面。没有缓存时先展示个人页面，首次同步取得课表后进入课表；如果用户已经主动切换页面，则保留其选择。

Web 代理配置及会话在首次网络请求时按需初始化，不再阻塞应用首屏。上述行为以应用已加载且本地存储可用为前提；首次访问网页仍需要加载应用资源。

## Web 代理与直连测试结论

用户在 `https://course.simpleclover.top` 实测直连 IDS 登录页，浏览器报告学校响应缺少 `Access-Control-Allow-Origin`，请求被 CORS 策略拦截。因此已恢复默认 Web 代理，`assets/runtime_config.json` 中的代理配置重新生效。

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
flutter build web
dart run tool/web_server.dart --host=127.0.0.1 --port=8080
```

打开 `http://127.0.0.1:8080`。`assets/runtime_config.json` 继承了原项目的自定义代理地址；如需使用上述服务器内置代理，将该文件配置为 `{"useCustomProxy": false, "proxyBaseUrl": ""}` 后重新构建。单独运行 Flutter Web 开发服务器并不会提供 `__proxy__` 接口。

## 发布与签名

发布所需的签名密钥**不在仓库内**。新维护者必须先拿到它，否则构建出的 release 包无法安装到已有用户设备上。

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
dart run tool/release.dart --start=<N> --step=<N>
dart run tool/release.dart --dry-run          # 只打印将要发生的变化，不写文件
dart run tool/release.dart --verify           # 校验 pubspec 与状态是否一致（适合 CI）
```

也可以用环境变量 `RELEASE_BUMP=1` 或 `RELEASE_BUMP=0` 代替 `--bump` / `--no-bump`。

规则：

- 编号与历史存放在 `tool/release_version.json`（起始值、步长、每个版本对应的编号、发布历史），**随版本一起提交**以便追溯
- 同一版本号重复构建会**复用**已有编号，只有新版本号或 `--bump` 才递增，避免反复构建把编号推高
- 不走脚本的 `flutter build apk --release` **不会**改动任何版本号，日常调试不受影响
- 构建完成后会用 aapt2 读取产物实际的 versionCode，与分配值比对

发布流程：修改 `pubspec.yaml` 的版本号（例如 `version: 1.1.6`，编号可留空）→ 运行脚本 → 提交 `pubspec.yaml` 与 `tool/release_version.json`。

### 版本指针（发布给用户）

用户端检测更新所用的 `package_info.json` **不在仓库里**，位于 CDN：

```text
https://course-cdn.njust.store/NJUSTSchedule/package_info.json
```

发布时除了把 APK 上传到 `.../releases/download/<版本>/app-release.apk`，还要把该文件的 `version` 改成新版本（例如 `v1.1.5`），并**刷新该路径的 CDN 缓存** —— 其响应为 `Cache-Control: max-age=3600`，不刷新时用户可能一小时后才看得到新版本。本地可在 `deploy/`（已被忽略）保留一份待上传的副本。

### 学期开学日期（云端校历）

学生端自定义的 CDN JSON：**一个文件里包含全部学期的开学日期**（格式示例见 `semester_dates.sample.json`）：

```text
https://course-cdn.njust.store/NJUSTSchedule/semester_dates.json
```

- `semesters[].term` 用教务系统下拉框的取值（`xnxq01id`，例如 `2026-2027-1`）；写成可读名称（`2026-2027学年第1学期`）也能匹配
- `semesters[].startDate` 为该学期第 1 周周一的日期，`2026-08-24` / `2026/8/24` 均可
- 缺少某个学期不算错误：App 只提示「云端暂未提供该学期」，学生仍可手动设置
- 拉不到、格式不对一律静默（同更新检测与公告的契约），不产生任何用户可见的错误

### 依赖源

`pubspec.lock` 记录的是 pub.dev 官方源。若环境中设置了 `PUB_HOSTED_URL` 指向镜像，`pub get` 会把上百个包的地址改写成镜像地址，产生大量无关改动。提交前请确认 `pubspec.lock` 中只出现 `https://pub.dev`。

## 统一登录

本科生、研究生共用学号与 IDS 密码输入，不再手动选择身份。去除学号两端空白后，首字符为 `9` 使用本科教务，其余（含 `JY` 等字母前缀）使用研究生教务。旧缓存中的身份选项不再决定登录入口。

认证流程参考 `D:\wkspace\njust_sso_dart`：先通过 IDS 登录服务大厅，本科再访问 `http://bkjw.njust.edu.cn/njlgdx/indexsso.jsp`，消费 CAS 票据和教务服务端生成的一次性令牌，确认进入个人主页。研究生沿用服务大厅授权及研究生入口。两类账号均支持验证码；密码被拒绝后停止提交，重新操作时获取新的认证上下文。

本科业务接口统一使用 `bkjw.njust.edu.cn`。虽然它与原 `202.119.81.112:9080` 指向同一服务器，Cookie 仍按域名隔离，因此请求不混用这两个地址。本地 Dart 代理已增加本科域名，并与原生客户端共用 Cookie/跳转处理；随项目提供的 Go 代理已使用标准 CookieJar。自定义远程代理也必须能访问本科域名；本次未部署或验证远程代理。

已保存的本科密码若属于旧教务系统且与 IDS 密码不同，需在统一登录页面改填 IDS 密码。

## 代码入口

```text
lib/
  main.dart                    启动应用（不等待网络）
  app/app.dart                 应用主题与根界面
  app/app_scope.dart           构造、注入、释放依赖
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

## 检查

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build web --no-pub
```

测试使用内存存储、模拟教务服务和 HTML 样本，不需要真实账号。真实本科/研究生登录、学校网络连通性、图片选择及 Android 安装更新仍需在目标设备上验证。未执行 iOS/macOS/Android 原生打包或发布。

2026-09-14 验证结果：静态分析无问题，52 项测试全部通过，Web 构建成功（产物位于 `build/web`）。课表按可用宽度显示完整七天，连续缩放窗口时不再出现横向滚动。

为保留升级兼容性，Dart 包名、原生应用标识和持久化键延续原项目；新目录并不意味着设备上的独立应用身份。账号存储方式也保持原有 SharedPreferences 实现。

Web 通用代理、设备会话隔离、Nginx 配置及 mihomo 方案见 [WEB_PROXY_DESIGN.md](WEB_PROXY_DESIGN.md)。

额外探索测试发现：很矮窗口与 2 倍系统字号组合下，原有顶部星期标题会溢出，左侧小节和时间已能保持在各自格内。顶部标题的独立布局修复已向用户申请，尚未获批；整张课表布局回归覆盖正常与 1.5 倍字号，时间栏另行隔离验证 2 倍字号及 8–26px 的格子高度。
