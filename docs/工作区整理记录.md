# 工作区整理：执行记录

> 本文档最初是交给 agent 执行的可执行工单，**已于 2026-10-01 全部执行完毕**，
> 现在作为「这次整理动了什么、为什么」的记录保留。后续若再整理，从这里续写。
>
> 适用仓库：`f:/Github/schedule`（梨课程 Flutter App）

## 零、执行结果速览

| 指标 | 整理前 | 整理后 |
| --- | ---: | ---: |
| 工作区总体积（含 `.git`，不含 `.codebuddy` 的 68 MB） | **约 7.2 GB** | **约 130 MB** |
| 根目录条目 | 21 个目录 + 10 个 md | 16 个目录 + 3 个 md |
| 未跟踪/忽略的散落大文件 | 有（`build/`、`.dart_tool/`） | 已清 |

验收（全部通过）：

```text
flutter analyze --no-pub   → No issues found!
flutter test --no-pub      → All tests passed! (338 个)
dart run tool/release.dart --verify → 版本 1.1.8 / 10111 一致 ✓
```

改动分三次提交（均为本地提交，未推送）：

```text
3fe36da  chore(subprojects): 给 cf-proxy / go_proxy 补 .gitignore
1e5eac5  chore(repo): 附属项目归入 subprojects/，发布输入入库 release/
7a3cb13  docs: 任务稿归位 docs/，修正全部引用
```

> 说明：`git mv` 会**立即把改名写入暂存区**，所以「按文件分批提交」在有 `git mv` 的情况下会串味。
> 本次第一条提交就误把 P2 的改名带了进去，因为尚未推送，用 `git reset --soft HEAD~1` 软回退后
> 重新分批（软回退不动工作区，改动零丢失）。以后再有搬迁，**先把改名全部做完再按主题
> `git restore --staged` 拆分**，或干脆一次性提交。

---

## 一、各档执行记录

### P0-1｜删除可再生产物 — 已完成

```powershell
flutter clean                                   # 清掉 build/ 与 .dart_tool/
Remove-Item -Recurse -Force android/.gradle     # Gradle 缓存（47.5 MB）
flutter pub get                                 # 重建 .dart_tool 基础文件
```

回收明细：`.dart_tool` 4889 MB（其中 `flutter_build` 4814 MB 是异常大头）、`build` 2119 MB、
`android/.gradle` 47.5 MB。**注意：`build/` 与 `.dart_tool/` 会随 `flutter test` / 构建自动重建，
属正常现象，不必反复清理。**

### P0-2｜处置 `deploy/` — 已完成

删除了两个旧编号包（`+10109` 的 arm64 与 universal，共 59.9 MB），现在 `deploy/` 只剩：

```text
deploy/app-release-1.1.7+10110-universal.apk   38.8 MB
```

`deploy/` 是被忽略的本地暂存区，可随时整目录删除（APK 可用 `tool/release.dart` 重建）。

### P0-3｜发布输入入库 — 已完成

把两个**人工维护、不可再生**的文件从被忽略的 `deploy/` 迁到入库的 `release/`：

```text
release/package_info.json   2185 B   ← 上传 CDN 前改 version
release/notice.json         1658 B   ← 公告条目
```

同步改正了「它们在哪」的说明，避免文档自相矛盾：

| 位置 | 改动 |
| --- | --- |
| `README.md`「版本指针」章节 | 原文写「`package_info.json` **不在仓库里**」，现改为：App 运行时只读 CDN，仓库 `release/` 下是发布时人工维护的源副本；并补上 `notice.json` 的 CDN 地址；末尾补「`deploy/` 只用于临时存放构建出的 APK」 |
| `.github/workflows/release.yml`（Job Summary 文案） | 「把 `package_info.json` 的 `version` 改为 …」→「把 `release/package_info.json` 的 `version` 改为 … 并提交」 |

### P1｜文档归位 `docs/` — 已完成

```powershell
git mv BACKUP_DESIGN_TODO.md DNS_RESILIENCE_TODO.md UPDATE_PAGE_TODO.md `
       WAKEUP_SHARE_TODO.md WIDGET_DESIGN_TODO.md `
       TEACHER_SCHEDULE_TODO.md TEACHER_SCHEDULE_HANDOFF.md docs/
# WORKSPACE_CLEANUP_TODO.md（本文件）原本未被跟踪，用 Move-Item
```

根目录只留长期文档：`README.md`、`ARCHITECTURE.md`、`RELEASE_NOTES.md`。

同步修正的 4 处引用：

| 位置 | 改动 |
| --- | --- |
| `lib/services/njust_jwc_service.dart:1205`（注释） | `TEACHER_SCHEDULE_TODO.md` → `docs/TEACHER_SCHEDULE_TODO.md` |
| `docs/TEACHER_SCHEDULE_HANDOFF.md:5` | → `../ARCHITECTURE.md`、`../README.md` |
| `docs/TEACHER_SCHEDULE_HANDOFF.md:25` | → `../ARCHITECTURE.md` |
| `docs/UPDATE_PAGE_TODO.md:99` | → `../README.md`、`../RELEASE_NOTES.md` |

### P2｜附属项目归入 `subprojects/` — 已完成

```powershell
git mv announce-platform subprojects/announce-platform
git mv cf-proxy         subprojects/cf-proxy
git mv go_proxy         subprojects/go_proxy
```

搬迁前确认过：`pubspec.yaml` 无 path 依赖；`.gitignore` 规则是相对各自文件所在目录的，`node_modules/`、`.env`、`*.log`、`.edgeone/` 搬迁后**仍被忽略**（已用 `git check-ignore -v` 逐个复核，含密钥的 `.env` 没有被误纳入版本控制）。
`announce-platform/.edgeone/project.json` 记录的是 `Name` + `ProjectId`，**与目录路径无关**，因此 EdgeOne 部署身份不受影响（README 里的 `-n announce-platform` 是项目名，不是路径）。

同步修正的 7 处引用：

| 位置 | 改动 |
| --- | --- |
| `.github/workflows/ci.yml:10,14` | `paths-ignore: 'announce-platform/**'` → `'subprojects/announce-platform/**'` |
| `README.md:265` | `go_proxy/`、`cf-proxy/` → `subprojects/go_proxy/`、`subprojects/cf-proxy/` |
| `README.md:304` | Markdown 链接同步加 `subprojects/` 前缀 |
| `subprojects/cf-proxy/README.md:3` | `go_proxy/main.go` → `subprojects/go_proxy/main.go` |
| `subprojects/cf-proxy/README.md:28` | `cd cf-proxy` → `cd subprojects/cf-proxy` |
| `subprojects/cf-proxy/src/index.ts:4` | 注释里的 `go_proxy/main.go` 同步 |
| `docs/BACKUP_DESIGN_TODO.md:76,98,107`、`docs/TEACHER_SCHEDULE_HANDOFF.md:133` | 正文提到的代理项目名同步为 `subprojects/...` |

**刻意没搬 `githooks/`**：它由每个克隆的本地配置 `git config core.hooksPath githooks` 指向
（见 `README.md:176-179`），移动它会让所有既存克隆的钩子静默失效。留在根目录。

---

## 二、整理后的结构（现状）

```text
schedule/
├── README.md  ARCHITECTURE.md  RELEASE_NOTES.md   ← 长期文档
├── pubspec.yaml / pubspec.lock / analysis_options.yaml / devtools_options.yaml
├── semester_dates.sample.json
├── docs/                       ← 7 份任务稿 + 本文件
├── release/                    ← 人工维护的发布输入（package_info.json / notice.json）
├── lib/  test/  assets/  web/                      ← 应用源码
├── android/ ios/ macos/ linux/ windows/            ← Flutter 平台壳，约定不能挪
├── tool/  githooks/  .github/                      ← 构建/发布链路
├── subprojects/                ← announce-platform / cf-proxy / go_proxy
├── deploy/                     ← 本地暂存 APK（已忽略）
├── build/  .dart_tool/         ← 随时可删，自动重建
└── .codebuddy/                 ← 工具数据，禁止删除
```

---

## 三、原始盘点（2026-10-01 实测，留档备查）

### 3.1 体积

| 路径 | 体积 | 文件数 | 可否再生 |
| --- | ---: | ---: | --- |
| `.dart_tool/` | 4889 MB | 1703 | 是（`flutter_build/` 占 4814 MB） |
| `build/` | 2119 MB | 9141 | 是 |
| `deploy/` | 98.7 MB | 5 | 部分（见 P0-3） |
| `.codebuddy/` | 68 MB | 189 | **否，且禁止删除** |
| `android/.gradle/` | 47 MB | 48 | 是 |
| `.git/` | 6.8 MB | 1139 | 否 |
| `announce-platform/node_modules/` | 2.3 MB | 622 | 是 |

### 3.2 忽略规则出处（逐个验证过，说明「乱在磁盘、不在仓库」）

| 路径 | ignore 出处 |
| --- | --- |
| `.dart_tool/` | `.gitignore:29` |
| `build/` | `.gitignore:33` |
| `android/.gradle/` | `android/.gitignore:2` |
| `ios/Flutter/ephemeral/` | `ios/.gitignore:22` |
| `linux/flutter/ephemeral/` | `linux/.gitignore:1` |
| `macos/Flutter/ephemeral/` | `macos/.gitignore:2` |
| `windows/flutter/ephemeral/` | `windows/.gitignore:1` |
| `deploy/` | `.gitignore:46` |
| `announce-platform/{node_modules,.env,*.log,.edgeone}` | `announce-platform/.gitignore:1,9,6,2` |
| `.codebuddy/` | `.gitignore:55` |

---

## 四、遗留事项与坑

1. **`.codebuddy/` 是工具数据，永远不要删**（68 MB，删了会丢会话/项目数据）。
2. **`subprojects/cf-proxy/` 与 `subprojects/go_proxy/` 的 `.gitignore` —— 已补（提交 `3fe36da`）**：
   整理前这两个子项目完全没有忽略规则，跑一次 `npm install` / `go build` 就会留下未跟踪文件。
   现已补上并逐条复核（`git check-ignore -v`）：
   - `cf-proxy`：`node_modules/`、`.wrangler/`、`.dev.vars`/`.env`（明文密钥）、
     `worker-configuration.d.ts`、`*.tsbuildinfo`
   - `go_proxy`：`njust_go_proxy(.exe)`、`njust_schedule_proxy(.exe)`、`*.test`
   `go.sum` 与 `main.go` 刻意不忽略（是源码）。
3. **`deploy/` 仍是本地暂存区**（被忽略）。现在真正的「发布输入源」是 `release/`，`deploy/` 只放 APK，
   可随时整目录删除。
4. **Windows 长路径**：`build/`、`.dart_tool/` 深层路径可能让 `Remove-Item` 失败，
   退回 `cmd /c rmdir /s /q <dir>`。
5. **整理后首次构建会明显变慢**（`.dart_tool` 被清空，依赖与 kernel 需要重建），属正常。
6. **网络**：本机 `git config http.proxy = http://127.0.0.1:7890`，该通路访问 GitHub 会报
   `SSL_ERROR_SYSCALL`，直连被 reset；**推拉请走 SSH 别名**
   `git@github-njust-openlib:simpleClover/pear_schedule.git`（实测可用）。
7. **同步前先看工作区**：本仓库曾出现多个会话并行改 `lib/` 的情况，执行 `git mv` / `flutter clean`
   前先确认没人正在写。
8. **本次清理删掉的调试截图**：`build/shot1..16.png`、`build/crop_*.png`、`build/ui.xml`（22 个、2.88 MB），
   是排查课表卡片显示时的临时产物，已随 `flutter clean` 一并清除。
