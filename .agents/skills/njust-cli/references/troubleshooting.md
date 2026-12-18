# 排障

## 登录

| 现象 | 处理 |
|---|---|
| 提示需要验证码 | 交互登录按提示输入；脚本模式加 `--captcha`，或改用交互登录 |
| 「账号已在其他设备登录」 | 按提示确认继续（会踢掉其他设备），或先在别处退出 |
| 密码错误/账号锁定 | 不要反复重试；确认学号/密码，必要时走学校密码找回 |
| 会话失效（exit 77） | `njust-cli login` 重新登录；不要手改 Cookie |
| 登录成功但命令仍说未登录 | 检查 `NJUST_CLI_HOME` 是否指向不同数据目录 |

## 课表为空 / 学期不对

- 当前学期 0 条可能是正常的（毕业/已修完），先看 `status --json` 的 `term`、`semesterStart`、缓存条数。
- 历史学期：`njust-cli schedule --term 2025-2026-2 --start-date 2026-02-23`。
- 开学日未知：`njust-cli sync` 会尝试从校历解析；解析不到时用 `--start-date` 或 `config set semesterStart YYYY-MM-DD`。
- 导入的课表周次/节次不准：用 `schedule import --page 课表页.html` 补精确节次。

## 数据/解析

- 解析失败（exit 65）：先用 `--json` 看 `error` 与 `warnings`，保留原始页面/文件；不要盲目重试。
- 教务页面改版：报告具体命令与错误；镜像类功能（`outline --source mirror`、导师/校史）通常仍可用。
- 官方大纲失败：先 `webvpn test`；仍失败用 `--source mirror`。

## 网络

- 校外无法访问教务：先直连；不行再检查 WebVPN（`webvpn test`）。CLI 的 WebVPN 目前用于官方大纲和自检，不是全局代理。
- 超时/连接重置（exit 69/75）：重试一次；持续失败检查校园网/VPN。
- 导师名单/档案 412：旧版 gsmis 有瑞数动态防护，改用镜像接口（默认已是镜像），或用浏览器保存 HTML 后 `--html`。

## TUI

- 无 TTY/CI：不要运行交互式 `tui`，用 `tui --dump`。
- 中文/边框错乱：确认终端 UTF-8、宽度 ≥ 100；可用 `--width/--height` 调 dump。
- 欢迎页：默认启动显示校史，任意键进入，`w` 重新打开，`--no-welcome` 跳过；校史接口失败时显示错误并可 `r` 重试。
- 按键无反应：检查是否在输入框/登录表单中（Esc 取消）；`q` 退出。

## 研究生

- `sync` 失败：确认是研究生账号（`status --json` 的 `graduate`）；yjs 门户会话失效时重新 `login`。
- 无成绩：新入学/未出分时正常。
- 考试/教师/教室提示不支持：研究生门户没有这些入口，属预期。

## 安全与隐私

- 不要把密码写进命令参数、脚本明文或回答；用 `--password-stdin`。
- 会话 Cookie 只在本机数据目录；分享码不含个人信息。
- 调试输出默认不打印 Cookie；不要把 `--json` 的完整输出贴到公开渠道前先检查个人信息。
