# 常见任务配方

以下命令默认在仓库根目录执行；`njust-cli` 指 `cli/njust-cli.exe` 或已加入 PATH 的可执行文件。所有命令都可加 `--json` 解析。

## 1. 首次使用 / 换设备

```bash
njust-cli status
njust-cli login
njust-cli sync
njust-cli schedule
```

- 交互登录会隐藏密码；脚本用 `--password-stdin`，密码不要写进参数。
- 登录后会话 Cookie 存本地（0600），不保存密码。
- 单处登录提示：按提示确认继续登录（会踢掉其他设备）。

## 2. 看某周 / 某天 / 导出日历

```bash
njust-cli schedule --week 8
njust-cli schedule day --date 2026-10-12
njust-cli schedule ics --out 课表.ics
njust-cli schedule ics --start-date 2026-02-23 --out 2025-2026-2.ics
```

- 当前学期为空不一定是故障：毕业生/已修完课程会返回 0 条。
- 历史学期/本地没有校历时必须给 `--start-date`（第 1 周周一）。
- 导入时带过 `--start-date` 的话，之后导出 ICS 不需要重复传。

## 3. 离线导入课表

```bash
njust-cli schedule import 课表.xls
njust-cli schedule import 课表.xls --page 课表页.html --start-date 2026-08-24
njust-cli schedule import 课表.html --type html --start-date 2026-08-24
```

`--page` 用于给打印导出的 xls 补精确节次/中午课；`--out` 可同时导出标准课表 JSON。

## 4. 成绩 / GPA / 学期报告

```bash
njust-cli score
njust-cli score --all --json
njust-cli report --json
njust-cli report --term 2025-2026-2 --json
```

报告包含六维评分、称号、徽章、事实与关怀文案；需要课表与成绩缓存，先 `sync` 或 `import`。

## 5. 教师 / 教室 / 课程大纲

```bash
njust-cli teacher 谢云云
njust-cli teacher 谢 --list
njust-cli classroom --weekday 3 --week 8
njust-cli classroom buildings
njust-cli classroom schedule Ⅳ教学楼
njust-cli outline 11123301
njust-cli outline 11123301 --source mirror
njust-cli outline 11123301 --source official
```

- 教师/教室查询需要登录；大纲默认先官方（需要登录 + WebVPN），失败回退镜像。
- `outline --source official` 失败即报错，不静默回退；`--source mirror` 只读镜像。

## 6. 研究生账号

```bash
njust-cli login --student-id 126104000000
njust-cli sync
njust-cli schedule --week 4
njust-cli score
njust-cli report
njust-cli mentor my
```

- 学号以 1 开头通常识别为研究生；`sync` 走 yjs 门户。
- 研究生暂无考试/教师/空闲教室；`outline` 只读镜像。
- `sync --term 2025-2026-2` 可切换历史学期。

## 7. 导师信息

```bash
njust-cli mentor colleges
njust-cli mentor search 马晓峰
njust-cli mentor roster 计算机
njust-cli mentor roster 106
njust-cli mentor profile 2f3a15decfcf035ebfbaf792cad4c243521c4d15
njust-cli mentor profile 马晓峰
njust-cli mentor profile 'https://njust-supervisor.njust.store/data/profile.html?key=...'
```

- 数据来自 `njust-supervisor.njust.store` 静态镜像（22 学院 / 2,636 导师）。
- 同名导师会列出候选 key；`mentor profile <姓名>` 多条时不会猜。
- 旧版 gsmis 页面有瑞数防护：`mentor roster --html 名单.html --url <原页URL>`、`mentor profile --html 档案.html`。

## 8. 校史

```bash
njust-cli history today
njust-cli history --json
```

TUI 欢迎页默认显示「校史上的今天」；`tui --no-welcome` 跳过。

## 9. 校园生活

```bash
njust-cli library search 高等数学
njust-cli library holdings <marcRecNo>
njust-cli lostfound list --search 校园卡
njust-cli lostfound show <ID>
njust-cli experiment list
njust-cli energy yff 10103 --kind month
njust-cli energy ecard
```

- 图书馆检索免登录；失物/实验/一卡通需要登录。
- 电费只读；yff 需要房号，ecard 需要账号已绑定房间。

## 10. 分享码 / 多人空闲

```bash
njust-cli share snapshot encode --owner 我
njust-cli share snapshot decode 'NJSC1:...'
njust-cli share snapshot free 'NJSC1:...' 'NJSC1:...' --week 8
```

分享码只含课程名/星期/节次/周次，不含教师、地点、学号。

## 11. TUI（人看）

```bash
njust-cli tui
njust-cli tui --no-welcome
njust-cli tui --dump --page scores --width 120 --height 30
```

Agent/CI 无 TTY：只用 `--dump`，不要启动交互界面。页面：`week/courses/scores/exams/report/query/life/help`。

## 12. 网络/WebVPN 自检

```bash
njust-cli webvpn url https://bkjw.njust.edu.cn/njlgdx/pyfa/kcdgxz
njust-cli webvpn test
```

`webvpn test` 需要本地登录态；失败时先看 `status` 与网络，再重试一次。
