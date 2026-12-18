# njust-cli

南理工学生的命令行课表工具。用 Go 重写 App 的核心功能，不依赖 Flutter/Dart，支持 Windows / macOS / Linux。

> 非官方工具，仅供个人学习与课表管理使用。请遵守学校网络与信息系统使用规定，不要高频请求或批量抓取。

## 安装

需要 Go 1.23+：

```bash
cd cli
go build -o njust-cli .
```

跨平台构建：

```bash
# Windows amd64
GOOS=windows GOARCH=amd64 go build -o njust-cli.exe .
# macOS Apple Silicon
GOOS=darwin GOARCH=arm64 go build -o njust-cli .
# Linux amd64
GOOS=linux GOARCH=amd64 go build -o njust-cli .
```

也可以直接运行：`go run . <命令>`。

## 快速开始

```bash
# 0. 打开全屏交互界面（推荐新用户）
njust-cli tui

# 1. 登录教务（密码隐藏输入，不会写进 shell 历史）
njust-cli login

# 2. 同步课表 / 考试 / 成绩
njust-cli sync

# 3. 查看本周课表
njust-cli schedule

# 4. 导出到日历
njust-cli schedule ics --out 课表.ics
```

没有登录也能用「导入」模式：从教务「课表打印导出」下载 `.xls`，然后：

```bash
njust-cli schedule import 课表.xls --start-date 2026-08-24
njust-cli schedule                    # 查看本周
njust-cli schedule --week 11          # 查看第 11 周
njust-cli schedule day                # 今天上什么
njust-cli schedule ics --out 课表.ics  # 导入时保存过开学日则无需再传 --start-date
```

## 全屏交互界面（TUI）

`njust-cli tui`（别名 `ui` / `guide`）打开全屏仪表盘。启动先显示欢迎页（含「校史上的今天」），任意键进入；`w` 随时打开欢迎页/刷新校史，`--no-welcome` 跳过：

- `tab` / `shift+tab` 或 `1`-`8`：课表 / 课程 / 成绩 / 考试 / 报告 / 查询 / 生活 / 帮助
- `j`/`k` 或 `↑`/`↓`：滚动；`PgUp`/`PgDn`：翻页
- `[` / `]`：切换周次；`t`：回到本周（课表页）；`v`：切换本地已缓存的学期
- `s`：从教务同步；`l`：登录（含验证码、单处登录确认）；`r`：重载本地缓存
- `e`：导出当前课表为 ICS；`p`：生成离线分享码（保存到数据目录 `out/`）
- 查询页：`t` 教师课表、`c` 空闲教室、`o` 课程大纲（优先官方完整版）、`b` 图书馆检索
- 生活页：`f` 失物招领、`x` 实验任务、`y` 宿舍电费（输入房号）、`c` 一卡通余额
- `q`：退出

没有 TTY 的环境（CI、脚本）可以用 `njust-cli tui --dump [--page week|scores|query|life|...]` 输出一帧纯文本界面。

## 命令一览

| 命令 | 说明 |
| --- | --- |
| `njust-cli tui` | 全屏交互界面（别名 `ui`/`guide`） |
| `njust-cli login` | 统一身份认证登录（支持验证码、单处登录确认） |
| `njust-cli logout` | 退出登录（保留本地课表） |
| `njust-cli status` | 查看登录与本地数据状态 |
| `njust-cli sync` | 同步课表 / 考试 / 成绩 |
| `njust-cli schedule` | 本周课表；`--week N` 指定周，`--date` 指定日期 |
| `njust-cli schedule day` | 某天课程 |
| `njust-cli schedule list` | 列出全部课程 |
| `njust-cli schedule import <文件>` | 导入 `.xls` 或课表页 HTML；`--page` 补精确节次，`--start-date` 保存开学日 |
| `njust-cli schedule ics` | 导出 `.ics`；`--start-date` / `--out` / `--no-remind` |
| `njust-cli schedule inspect-xls <文件>` | 调试：逐格打印 xls |
| `njust-cli exam` | 考试安排；`--refresh` 先刷新 |
| `njust-cli score` | 成绩与 GPA；`--all` 显示每次考试记录 |
| `njust-cli teacher <姓名>` | 教师课表查询 |
| `njust-cli classroom` | 空闲教室查询 |
| `njust-cli classroom schedule <楼栋>` | 整栋楼教室课表；`classroom buildings` 列出楼栋 |
| `njust-cli outline <课程号>` | 课程大纲；默认先读官方完整版（WebVPN），失败回退镜像 |
| `njust-cli webvpn url <地址>` | 把校内地址转成 WebVPN 包装地址（离线） |
| `njust-cli webvpn test` | 用本地登录态自检 WebVPN 门票与教务连通性 |
| `njust-cli mentor colleges` | 研究生导师学院目录（njust-supervisor.njust.store） |
| `njust-cli mentor search <姓名>` | 按姓名搜索导师 |
| `njust-cli mentor my` | 我的师生互选信息（研究生账号） |
| `njust-cli mentor roster [学院]` | 学院导师名单；`--html` 解析旧版页面 |
| `njust-cli mentor profile <key/姓名/URL>` | 导师档案；`--html` 解析本地页面 |
| `njust-cli history today` | 校史上的今天（history.njust.store） |
| `njust-cli report` | 学期报告（六维评分/称号/徽章） |
| `njust-cli share snapshot encode` | 生成离线课表分享码（`NJSC1:...`） |
| `njust-cli share snapshot decode <码>` | 解析分享码 |
| `njust-cli share snapshot free <码1> <码2>` | 计算共同空闲 |
| `njust-cli library search <关键词>` | 图书馆检索 |
| `njust-cli library holdings <marcNo>` | 图书馆馆藏 |
| `njust-cli energy yff <房号>` | 江阴宿舍电费 |
| `njust-cli energy ecard` | 南京校区一卡通电费 |
| `njust-cli lostfound list` | 失物招领（只读） |
| `njust-cli lostfound show <ID>` | 失物招领详情 |
| `njust-cli experiment list` | 实验教学任务 |
| `njust-cli config` | 查看/修改配置 |
| `njust-cli capabilities --json` | 列出命令与稳定性（供脚本/AI 发现） |

所有命令都支持 `--json`，输出统一信封：

```json
{"schema":"njust.cli/v1","ok":true,"command":"schedule.parse","data":{...},"warnings":[],"meta":{...}}
```

错误输出到 stderr，退出码对齐 sysexits：`0` 成功、`1` 检查不一致、`64` 用法、`65` 数据/解析、`66` 输入缺失、`69` 上游不可用、`70` 内部、`75` 可重试、`77` 需要登录、`78` 配置。

## WebVPN 与官方课程大纲

校内系统在外网可能不可达。CLI 内置 WebVPN 地址包装与门票换取：

```bash
njust-cli webvpn url https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz   # 离线查看包装地址
njust-cli webvpn test                                                # 用本地登录态换票并访问教务
njust-cli outline 11123301                                           # 默认先官方完整版，失败回退镜像
njust-cli outline 11123301 --source official                         # 只读官方，失败即报错
njust-cli outline 11123301 --source mirror                           # 只读镜像
```

官方链路：直连 CAS 取本科教务 ticket → WebVPN 消费票据 → 课程总库 `kcdgxz` → `Logon.do` 入口 → 课程总库 `kcxxAction.do` 正文。官方版含章节学时、教材 ISBN、实验、成绩占比等字段；失败时自动回退镜像并给出原因。课程总库偶发「登录后过长时间没有操作」时会自动重走一次。研究生账号的 `outline` 只读镜像。
## 导师信息

导师数据来自 App 同款镜像接口 `njust-supervisor.njust.store`（静态 JSON，无鉴权）：

```bash
njust-cli mentor colleges                  # 22 个学院 / 2,636 位导师
njust-cli mentor search 马晓峰             # 按姓名搜索
njust-cli mentor roster 计算机             # 学院名单（学科方向 + 导师）
njust-cli mentor profile 2f3a15de...       # 按档案 key 看完整档案
njust-cli mentor profile 马晓峰            # 同名时列出候选 key
njust-cli mentor my                        # 我的师生互选（研究生账号）
```

- 索引：`data/index.json`；学院名单：`data/roster/{yxsh}.json`；档案：`data/profile/{key}.json`；照片：`data/photo/{key}.webp`。
- 旧版 gsmis 名单/档案页有瑞数动态防护，CLI 保留 `--html` 解析浏览器保存页的能力。
- `mentor my` 读取研究生门户「师生互选信息管理」，显示互选时间、志愿、导师接受/终选状态。

## 校史

```bash
njust-cli history today
```

TUI 启动时默认显示欢迎页，内含「校史上的今天」（来自 `history.njust.store`）：任意键进入主界面，`w` 随时重新打开欢迎页/刷新校史，`--no-welcome` 可跳过。
## 数据与隐私

- 数据目录：`%AppData%\njust-cli`（Windows）或 `$XDG_CONFIG_HOME/njust-cli`；可用 `NJUST_CLI_HOME` 覆盖。
- 只保存登录 Cookie（0600）与课表/考试/成绩缓存；**不保存密码**。
- `share snapshot` 只包含课程名、星期、节次、周次，不含教师、地点、学号与个人信息。
- 诊断/调试输出默认不打印 Cookie。

## 实测状态（2026-12-13）

已用真实本科账号在校园网外环境完成一次联调：

- `login`（无验证码）、`sync`、`score`：通过；成绩 89 条 / 87 门课，均分与 GPA 正常。
- `schedule`：当前学期教务原文「共 1 页 0 条」（账号已修完课程，属正常空课表）；历史学期 `2025-2026-2` 解析出 14 门课。
- 教学周历：解析出当前学期开学日 `2026-08-24`；历史学期不在周历下拉框中，按周查看/ICS 时需 `--start-date`。
- `teacher`（谢云云）、`classroom`（325 间空闲教室）、`classroom schedule`（Ⅳ教学楼 1281 条）、`outline`、`library search/holdings`、`lostfound list/show`、`experiment list`（0 条）均可返回真实数据。
- `energy ecard`：该账号未绑定宿舍房间，返回明确提示（符合预期）。
- `tui`：用真实缓存验证了课表/成绩/报告页渲染；欢迎页/校史通过单元测试与真实 API 验证；交互按键建议在真实终端里再手动过一遍。
- WebVPN / 官方大纲：`webvpn test` 换票成功；`outline 11123301 --source official` 读到官方完整版（5 学分 / 80 学时 / 章节 / 教材 / 成绩占比）。
- 导师信息：`mentor colleges` 返回 22 个学院 / 2,636 位导师；`mentor search 马晓峰`、`mentor roster 计算机`、`mentor profile <key>` 均返回真实档案。
- 校史：`history today` 与 TUI 欢迎页均能读到 `history.njust.store` 的当日条目。
- 研究生账号：`login`、`sync`、`schedule`、`score`、`report` 通过；解析出 7 门课与开学日 `2026-08-24`，该账号暂无成绩记录。

遇到解析失败时，请优先用 `--json` 查看原始数据，并把对应页面/命令反馈出来。

## 已知限制

- 研究生账号已支持 `login` / `sync` / `schedule` / `score` / `report`（通过 yjs.njust.edu.cn 门户）；研究生暂无考试查询、教师课表、空闲教室。
- 教务接口可能随学校改版；解析失败时会给出明确错误与回退提示。
- `library` / `energy` / `lostfound` / `experiment` 为实验性功能，网络路径在校园网外联调覆盖有限。
- 官方大纲依赖 WebVPN 与课程总库页面结构；学校改版时 `--source mirror` 仍可用。
- 研究生成绩解析按门户表格列序实现，当前测试账号无成绩记录，未能用真实成绩数据验证。
- 导师名单/档案优先读 njust-supervisor.njust.store；旧版 gsmis 页面受瑞数防护，可用 --html 解析保存页。
- 失物招领/实验只做只读查询，不发布、不预约、不写远端。
- 本工具不实现 App 的界面渲染、通知、后台同步、发布构建与服务端能力。

## Agent Skill

仓库内置项目级 Skill：`.agents/skills/njust-cli/`（`SKILL.md` + `references/`）。

- 面向 Agent：先读 `SKILL.md`，按需读 `references/commands.md`（完整命令）、`references/json-and-errors.md`（信封/退出码/解析）、`references/recipes.md`（端到端任务）、`references/troubleshooting.md`（排障）。
- 核心约定：机器可读一律 `--json`；密码只用 `--password-stdin`；无 TTY 用 `tui --dump`；默认只读，不实现发布/服务端能力。
- 如果 Skill 未出现在当前会话目录，重启会话或把该目录复制到使用方的 `.agents/skills/`。
## 开发

```bash
cd cli
go build ./...
go test ./...
go vet ./...
```

目录结构：

```text
cli/
  main.go                入口
  internal/auth          IDS/CAS 登录与会话
  internal/jwc           教务客户端（课表/考试/成绩/查询）
  internal/parse         xls / HTML 解析
  internal/schedule      多源课表融合
  internal/week          周次/节次/日期
  internal/ics           iCalendar 导出
  internal/snapshot      离线分享快照
  internal/stats         GPA/成绩统计
  internal/report        学期报告
  internal/tui           全屏交互界面（bubbletea）
  internal/campus        图书馆 / 电费
  internal/store         配置与缓存
  internal/session       Cookie 持久化
  internal/out           JSON/表格/退出码
  internal/ui            终端渲染
  internal/cli           cobra 命令
  testdata/              真实 xls 课表样本
```
