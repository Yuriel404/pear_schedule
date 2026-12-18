# njust-cli 命令参考

所有命令支持全局参数：`--json`（机器可读信封）、`--no-color`、`--quiet`。
`--json` 可放在命令任意位置（cobra 全局 flag）。

## 登录与状态

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `status` | 登录会话、学期、本地缓存、数据目录 | `--json` |
| `login` | 统一身份认证登录；交互隐藏输入 | `--student-id`、`--password-stdin`、`--captcha`、`--force` |
| `logout` | 清除本地会话（保留课表缓存） | |
| `sync` | 同步课表/考试/成绩（研究生为课表/成绩） | `--term` |
| `config list/get/set/path` | 查看/修改配置 | `set` 支持 `term`、`semesterStart`、`shareBaseUrl`、`networkChannel` |

脚本登录（密码不要出现在参数/历史里）：

```bash
printf '%s' "$NJUST_PASSWORD" | njust-cli login --student-id 92310xxxx --password-stdin
```

## 课表

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `schedule` | 本周课表 | `--week`、`--date`、`--term`、`--start-date`、`--refresh` |
| `schedule week` | 指定周课表 | `--week`、`--date`、`--term`、`--start-date` |
| `schedule day` | 某天课程 | `--date`、`--week`、`--term`、`--start-date` |
| `schedule list` | 全部课程 | `--term`、`--week` |
| `schedule ics` | 导出 `.ics` | `--out`、`--start-date`、`--remind`、`--no-remind`、`--style newline\|inline`、`--max-week`、`--input` |
| `schedule import <文件>` | 导入 `.xls` 或课表页 `.html` | `--type auto\|xls\|html`、`--page`、`--term`、`--start-date`、`--out` |
| `schedule inspect-xls <文件>` | 调试：逐格打印 xls | |

## 成绩 / 考试 / 报告

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `score` | 成绩与 GPA（默认每门课最高分） | `--all` 显示每次考试记录；`--refresh` |
| `exam` | 考试安排 | `--term`、`--refresh`（研究生不支持） |
| `report` | 学期报告：六维评分/称号/徽章 | `--term`、`--input <课表 JSON/xls/html>` |

## 教师 / 教室 / 大纲

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `teacher <姓名>` | 教师本学期课表；姓名支持部分匹配 | `--list` 只列教师；`--term` |
| `classroom` | 空闲教室 | `--campus 01\|4y`、`--week`、`--weekday 1-7`、`--term`、`--start-date` |
| `classroom buildings` | 可查询楼栋 | `--campus` |
| `classroom schedule <楼栋>` | 整栋楼教室课表 | `--campus`、`--week`、`--term` |
| `outline <课程号>` | 课程大纲；默认先官方后镜像 | `--source auto\|mirror\|official` |

## 导师 / 校史

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `mentor colleges` | 22 个学院 / 2,636 位导师的镜像索引 | |
| `mentor search <姓名>` | 按姓名搜索导师，输出档案 key | |
| `mentor roster <学院名或编号>` | 学院名单（学科方向 + 导师） | `--html`、`--url` 解析旧版页面 |
| `mentor profile <key/姓名/URL>` | 导师档案 | `--html` 解析旧版页面 |
| `mentor my` | 研究生「师生互选」信息 | 仅研究生账号 |
| `history today` | 校史上的今天 | |

## 校园生活

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `library search <关键词>` | 图书馆检索（免登录） | `--field any\|title\|author\|keyword\|isbn\|callno\|publisher`、`--page` |
| `library holdings <marcRecNo>` | 馆藏 | |
| `lostfound list` | 失物招领/寻物列表（只读） | `--kind zl\|xw`、`--category`、`--search`、`--page`、`--page-size` |
| `lostfound show <ID>` | 失物详情 | `--kind` |
| `experiment list` | 实验教学任务（只读） | |
| `energy yff <房号>` | 江阴宿舍电费/用能 | `--kind day\|month`、`--month YYYY-MM` |
| `energy ecard` | 南京校区一卡通宿舍电费 | `--feeitem`（默认 181） |

## 分享码

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `share snapshot encode` | 课表编码成 `NJSC1:...` | `--input`、`--owner`、`--term` |
| `share snapshot decode <码>` | 解析分享码 | `--save` 保存为本地缓存 |
| `share snapshot free <码...>` | 多人共同空闲 | `--week`、`--start-date`、`--sections` |

## WebVPN / TUI / 发现

| 命令 | 说明 | 关键参数 |
|---|---|---|
| `webvpn url <校内地址>` | 离线生成 WebVPN 包装地址 | |
| `webvpn test` | 用本地登录态换票并访问教务 | |
| `tui` | 全屏界面 | `--week`、`--term`、`--start-date`、`--no-welcome`、`--dump`、`--page`、`--width`、`--height` |
| `capabilities --json` | 命令清单（给 Agent/脚本发现用） | |

`tui --dump` 页面：`week/courses/scores/exams/report/query/life/help`；无 TTY 时不要启动交互式 TUI。
