---
name: njust-cli
description: Use when the user asks about 南京理工大学 (NJUST) student schedules, courses, grades/GPA, exams, semester reports, teachers, classrooms, course outlines, library, lost-and-found, experiments, dorm/card energy, graduate supervisors/师生互选, 校史, WebVPN, or asks to use/install/extend the `njust-cli` tool in this repository. Covers authentication, JSON output, offline caches, and headless-safe usage.
---

# njust-cli

`njust-cli` 是本仓库的 Go 命令行客户端（源码 `cli/`），把「梨课程」App 的核心能力搬到了终端：登录统一身份认证、同步课表/成绩/考试、导出 ICS、生成学期报告、查询教师/教室/大纲、导师信息、校史、图书馆/失物招领/实验/电费，以及 WebVPN 官方大纲链路。它默认给人看（表格 + 颜色），加 `--json` 后给脚本/Agent 用（统一信封）。

## 先做三件事

1. **定位可执行文件**：优先用 `cli/njust-cli.exe`（Windows）或 `cli/njust-cli`；没有就构建：
   ```bash
   cd cli && go build -o njust-cli.exe .
   ```
   后续命令都假设从仓库根目录执行，或已把 `cli/` 加入 PATH。
2. **发现能力**：`njust-cli capabilities --json` 返回命令清单、JSON 信封版本与状态；不要凭记忆猜命令。
3. **看状态**：`njust-cli status --json` 看登录会话、本地学期、缓存与数据目录。

## 硬性规则

- **密码绝不放在命令行参数、日志或回答里**。交互登录用 `njust-cli login`；脚本用 `njust-cli login --student-id <学号> --password-stdin`，密码从 stdin 管道传入。会话 Cookie 由 CLI 以 0600 保存，不保存密码。
- **机器可读优先 `--json`**：成功与失败都走统一信封；失败时退出码非 0、错误在 stderr。不要用 grep 猜表格列。
- **默认只读**：本 CLI 不发布内容、不预约、不写远端；`share`/`mentor`/`history` 均为只读或离线操作。
- **不实现 App 发布/服务端/通知/后台同步**：这些不在 CLI 范围；不要为它们改 CLI。
- 用户没登录时，需要登录态的命令会返回「需要登录」；先 `login` 或提示用户登录，不要尝试伪造 Cookie。
- 数据目录：Windows `%AppData%\njust-cli`，其他 `$XDG_CONFIG_HOME/njust-cli`，可用 `NJUST_CLI_HOME` 覆盖；不要手动改缓存文件，优先用命令。

## 推荐工作流

```bash
njust-cli status --json                 # 会话/学期/缓存
njust-cli login                         # 交互登录（验证码/单处登录会提示）
njust-cli sync                          # 同步课表/考试/成绩
njust-cli schedule --week 8 --json      # 第 8 周课表
njust-cli score --json                  # 成绩 + GPA
njust-cli report --json                 # 学期报告
```

- 课表为空先看 `status`：可能是当前学期确实没课（毕业生/已修完），不一定是故障。
- 历史学期或本地无校历时，`schedule` / `schedule ics` 需要 `--start-date YYYY-MM-DD`（第 1 周周一）。
- `schedule import <xls|html>` 可离线导入；带 `--start-date` 会一并保存开学日，之后 ICS 不用重复传。
- 研究生账号：`login` 自动识别；`sync` 走 yjs 门户同步课表/成绩；研究生暂无考试/教师/教室查询。
- 需要人看全屏界面时用 `njust-cli tui`；Agent/无 TTY 环境用 `njust-cli tui --dump --page week|scores|query|life|...` 输出一帧纯文本。

## 任务入口

| 任务 | 命令 | 详见 |
|---|---|---|
| 看课表/某天/某周/全部课程 | `schedule`、`schedule day`、`schedule week --week N`、`schedule list` | `references/commands.md` |
| 导出日历 | `schedule ics --out 课表.ics` | `references/recipes.md` |
| 成绩/GPA/考试 | `score`、`exam` | `references/commands.md` |
| 学期报告 | `report` | `references/recipes.md` |
| 教师/空闲教室/教室课表/课程大纲 | `teacher`、`classroom`、`outline` | `references/commands.md` |
| 导师目录/名单/档案/师生互选 | `mentor colleges/search/roster/profile/my` | `references/recipes.md` |
| 校史 | `history today` | `references/recipes.md` |
| 图书馆/失物招领/实验/电费 | `library`、`lostfound`、`experiment`、`energy` | `references/commands.md` |
| WebVPN/官方大纲 | `webvpn url/test`、`outline --source official` | `references/recipes.md` |
| 分享码 | `share snapshot encode/decode/free` | `references/commands.md` |
| 登录/同步/配置/排障 | `login`、`logout`、`sync`、`config` | `references/troubleshooting.md` |

## JSON 与错误

统一信封：

```json
{"schema":"njust.cli/v1","ok":true,"command":"njust-cli schedule","data":{...},"warnings":[],"meta":{}}
```

失败时 `ok:false`，`error` 含 `code`/`message`/`hints`，进程退出码对齐 sysexits（64 用法、65 数据、66 缺输入、69 上游不可用、70 内部、75 可重试、77 需登录、78 配置）。解析与重试规则见 `references/json-and-errors.md`。

## 何时读哪个参考

- 完整命令、参数、输出结构：`references/commands.md`
- 信封字段、退出码、PowerShell/jq/Python 解析与重试：`references/json-and-errors.md`
- 常见任务端到端命令（含研究生、导师、校史、ICS、报告、分享码）：`references/recipes.md`
- 登录失败、空课表、学期/开学日、会话失效、网络/WebVPN、TUI 无 TTY：`references/troubleshooting.md`

## 边界与已知限制

- 研究生暂无考试查询、教师课表、空闲教室；研究生 `outline` 只读镜像。
- 导师名单/档案优先读 `njust-supervisor.njust.store` 镜像；旧版 gsmis 页面有瑞数动态防护，只能 `--html` 解析浏览器保存页。
- 官方课程大纲依赖 WebVPN + 课程总库页面结构，失败时自动回退镜像；`--source mirror` 可强制镜像。
- 校史接口 `history.njust.store`；TUI 欢迎页默认显示「校史上的今天」，`--no-welcome` 跳过。
- 教务接口可能随学校改版；解析失败时用 `--json` 看原始数据并回报页面/命令，不要静默重试写操作。
