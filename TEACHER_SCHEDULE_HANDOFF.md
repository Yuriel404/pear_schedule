# AI 交接文档：实现「教师课表查询（蹭课查询）」功能

> 本文档自包含，供 AI 助手在不了解项目背景的情况下完成实现。
> 配套阅读（同仓库）：`TEACHER_SCHEDULE_TODO.md`（接口分析原始记录）、
> `ARCHITECTURE.md`（架构手册）、`README.md`（运行/构建/发布）。

## 0. 任务一句话

在现有 Flutter App（南京理工大学课程表应用「梨课程」）中新增「查找教师课表」功能：
用户在本地搜索教师 → 一次请求拉取该教师本学期全部课程 → 以课表格子展示，
并与学生本人课表比对标出可蹭课程。

## 1. 项目背景与环境

- Flutter 3.47.4 / Dart SDK `^3.11.4`，包名 `njust_schedule`；
- 架构：[Flutter 官方分层指南](https://docs.flutter.dev/app-architecture/guide)
  四层单向依赖 `View → ViewModel → Repository → Services`，
  `models`/`data` 跨层共享。**必须沿用现有分层**，详见 `ARCHITECTURE.md`；
- 平台差异用 `_io` / `_web` / `_stub` 后缀条件导入（本功能不需要平台拆分，
  纯 HTTP + HTML 解析，Web 端也能跑）；
- 注释与 UI 文案一律**简体中文**，注释写「为什么」而不是「做了什么」；
- 教务相关 HTML 解析已有先例（如 `njust_jwc_service.dart` 中的校历解析、
  `test/services/jxzl_parse_test.dart` 的离线样本测试），照此风格实现；
- 当前分支 `feat/teacher-schedule`（已完成接口实测与设计文档，见下文）。

## 2. 接口规格（2026-09-30 浏览器实测结论）

本科教务系统（强智科技），域名 `https://bkjw.njust.edu.cn`，需**已登录的
教务会话 Cookie**（App 已有统一 IDS 登录 + 会话基建，直接复用；
所有请求须带与现有代码一致的统一 UA）。

### 2.1 查询某教师的课表

```text
GET https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher_ifr
    ?xnxqh=<学期号>&jg0101id=<教师ID>&pageIndex=<页码，从1起>
```

- 实测 GET 直接可用，无需 JS/POST；
- 返回 HTML，核心为 `#dataList` 表格，**12 列**：
  序号 | 上课班级 | 排课人数 | 开课编号 | 开课课程 | 授课教师 |
  教师所在院系 | 开课时间 | 上课地点 | 上课周次 | 单双周 | 分组名；
- 每页 50 条；页面文本含「共N页 M条」，据此判断是否翻页；
- 按教师查询通常 1 页；不带过滤参数时返回全校 7851 条/158 页（不要这样做）；
- 实测样本（教师 `30047` 宗士增，学期 `2026-2027-1`）：

```text
1 | 临班1 | 30 | YT000105-0 | 装备防护技术 | 宗士增 | 000 | 5080910 | 江阴致源B107 | 7-11 | 全周 | (空)
```

- **「开课时间」列是编码**，推测格式 = 星期(1 位) + 起始节(2 位) + 结束节(2 位)：
  `5080910` → 周五 8–10 节（周次 7-11，吻合）；`2111213` → 周二 11–13 节
  （周次 4-6,8-15，吻合）。实现前必须用多样本验证（跨日、跨周、合班），
  验证方法：选多门课的教师对比页面渲染与编码。

### 2.2 教师全量名单（一次抓取，本地缓存）

```text
GET https://bkjw.njust.edu.cn/njlgdx/kbcx/kbxx_teacher
```

页面 `<select name="jg0101id">` 含**全部约 4190 名教师**：
`option value` = 教师 ID（数字 `30047` / GUID / `wjXXX` 等），`text` = 姓名。
系统**没有**服务端关键词搜索——App 本地搜索替代。

### 2.3 参数说明

| 参数 | 含义 | 备注 |
| --- | --- | --- |
| `xnxqh` | 学期号 | 格式与 App 现有 `xnxq01id` **完全一致**（`2026-2027-1`），直接复用现有学期逻辑；主页面下拉框含 29 个学期 |
| `jg0101id` | 教师 ID | 来自教师列表 |
| `pageIndex` | 页码 | 从 1 开始 |
| `skyx` / `jszc` / `zc1` / `zc2` / `jc1` / `jc2` | 院系/职称/周次/节次筛选 | **首版不用**，周次节次筛选在 App 本地做 |

### 2.4 约束

- 仅同域同路径前缀 `/njlgdx/`，现有 Web 代理（`cf-proxy` / `go_proxy`）
  覆盖 bkjw 域名，**无需改代理**；
- 未登录/会话失效时该接口返回登录页 HTML——解析前必须探测（如检查
  `#dataList` 是否存在），失败时按「需要登录」处理，**不得**触发静默重登。

## 3. 功能设计（已与用户确认，不要更改方向）

### 3.1 教师列表缓存与同步

- 存储：`{syncedAt, teachers: [{id, name}]}` JSON 文件（~170KB），全局一份，
  **与学期无关**；放 App 本地文件目录（不塞 SharedPreferences）；
- 自动同步：仅当本地无缓存时进行一次；失败静默（与公告/校历的远程内容
  契约一致），搜索框显示「教师列表未同步，点此重试」；
- 手动同步按钮：搜索页常驻；用户主动发起 → **必须回显结果**（成功提示
  条数 / 失败原因，含「请先登录」）；点击后 loading 态防止重复提交；
  **不做强制冷却**，频率由用户掌握；
- 启动时异步解析 JSON 一次进内存（约 1MB），搜索 = 内存线性 `contains`
  匹配姓名/工号（4190 条 < 1ms/次）。**禁止**引入 sqlite/索引/全文检索。

### 3.2 课表展示

- 复用现有课表格子渲染组件，把教师课程映射到「周次 × 节次」网格；
  开课时间编码解析成格子位置；同一教师多门课/多地点并列展示；
- 周次/节次筛选在本地做（读取当前周默认定位）。

### 3.3 蹭课比对（增值，本地计算零请求）

与学生本人当前课表做时间冲突比对：教师课程中与学生空闲时段不重叠的，
标注「可蹭」；冲突的标注冲突详情。仅展示，不做选课操作。

## 4. 实现拆分（按分层惯例，路径必须一致）

```text
lib/models/teacher_course_entry.dart             表格行模型（12 列 → 结构化字段）
lib/services/njust_jwc_service.dart              在此扩展：抓教师列表、查教师课表（HTML 解析）
lib/repositories/teacher_schedule_repository.dart 教师列表缓存(文件 IO)、同步状态、按教师查询
lib/viewmodels/teacher_schedule_view_model.dart  搜索过滤、同步状态、结果状态
lib/views/teacher_schedule_page.dart             教师搜索页 + 课表结果（可拆两个页面）
test/services/teacher_schedule_parse_test.dart   离线 HTML 样本解析测试
test/repositories/teacher_schedule_repository_test.dart  缓存/同步状态测试
```

- 先在 `test/fixtures/`（或仓库现有样本存放惯例处）保存 1–2 份真实 HTML
  样本（教师列表页、教师课表 ifr 页），解析测试离线跑；
- 解析必须容错：列缺失/为空/教师名含「课程中心」等占位值（实测存在，
  该类课程通常无意义，可保留展示但地点为空）。

## 5. 工程纪律（硬性要求）

1. `flutter analyze --no-pub` **必须零问题**（CI 对 info 级也会失败）；
2. `flutter test --no-pub` 全量通过（现有 291 项不得破坏）；
3. 新增解析逻辑必须有离线 HTML 样本单测（对照 `jxzl_parse_test.dart` 风格）；
4. 不新增任何第三方依赖（现有 `http` 足够）；
5. 遵守 `analysis_options.yaml`；长函数拆小，命名与现有风格一致；
6. commit message：中文、详实——标题 `type(范围): 摘要`，正文写背景动机、
   逐项改动、影响范围、验证方式（参考 `git log` 近期提交风格）；
7. 分支：在 `feat/teacher-schedule` 上开发，push 该分支会触发 CI（只做
   analyze/test，约 2 分钟）；**合并 main 会触发 dev 测试包构建**（那是一次
   「出货」，请在功能完成后合并）；
8. 完成后验收标准见 `TEACHER_SCHEDULE_TODO.md` 末节；未登录不崩溃不发
   无谓请求、教师搜索本地即时、一次 GET 展示完整课表、同步回显正确。

## 6. 明确不做（防走偏）

- 服务端关键词搜索（系统不支持）；
- 教师课表离线缓存/全量拉取（按需单教师查询）；
- 自动周期同步、强制冷却（缓存策略见 3.1）；
- 拼音首字母搜索（首版不做）、选课操作（仅查看）；
- 新增第三方依赖。
