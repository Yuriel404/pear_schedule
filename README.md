# 梨课程 · Flutter MVVM 重构版

本项目由 `D:\wkspace\njust_schedule` 的当前代码迁移而来，包含原项目尚未提交的登录页面和依赖配置修改。原项目文件保持不变。

按照 [Flutter 官方架构指南](https://docs.flutter.dev/app-architecture/guide) 将应用分为 View、ViewModel、Repository、Services 四层。保留原有业务功能；按用户要求统一 IDS 登录，并修复课表卡片文字溢出及横向滚动。左侧小节与时间始终一起布局，高度不足时整体缩放。

## 启动与本地缓存

已同意使用协议时，应用先恢复本地课表、自定义课程、成绩、考试和设置；有课表缓存便立即展示课表。保存了账号时继续后台登录与同步，成功后更新数据，失败时仍保留缓存，后台认证状态变化不会打断用户正在查看的页面。没有缓存时先展示个人页面，首次同步取得课表后进入课表；如果用户已经主动切换页面，则保留其选择。

Web 代理配置及会话在首次网络请求时按需初始化，不再阻塞应用首屏。上述行为以应用已加载且本地存储可用为前提；首次访问网页仍需要加载应用资源。

## Web 代理与直连测试结论

用户在 `https://course.simpleclover.top` 实测直连 IDS 登录页，浏览器报告学校响应缺少 `Access-Control-Allow-Origin`，请求被 CORS 策略拦截。因此已恢复默认 Web 代理，`assets/runtime_config.json` 中的代理配置重新生效。

正常运行或构建默认使用代理。诊断时仍可通过 `--dart-define=WEB_USE_PROXY=false` 临时启用直连；开关位于 `lib/services/web_network_options.dart`。当前自定义代理地址为 `https://proxy-nbtest.njust.store/`，尚未验证它是否允许当前网页来源及能否完成新的本科 IDS 登录流程。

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
