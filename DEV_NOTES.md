# 开发说明（DEV NOTES）

> **面向开发 / 维护的记录，不面向用户。**
>
> App 内「软件日志」与 GitHub Release 页展示的都是 [`RELEASE_NOTES.md`](RELEASE_NOTES.md)
> ——那里**只写用户可见的已发布特性**（新增 / 优化 / 修复 + 安装说明）。凡是"用户看不
> 见、只与工程实现有关"的内容（方案取舍与回退、目录与脚本调整、CI、构建细节等）一律
> 记到本文件，不要混进 RELEASE_NOTES。
>
> 对应关系：
>
> | 文件 | 受众 | 去向 |
> | --- | --- | --- |
> | `RELEASE_NOTES.md` | 用户 | App 内「软件日志」全文、GitHub Release 说明 |
> | `DEV_NOTES.md`（本文件） | 开发者 / 维护者 | 仅仓库内，不出现在 App 与发布页 |

---

# v1.1.8

## 工程与目录

- **DNS 韧性改造整体放弃并回退（非用户可见变化）**：本版开发期间曾尝试多 IP 竞速 /
  熔断 / DoH 可选优先 / IPv6 开关（含设置页「网络」分组），实测暴露 Dart 平台硬限制
  ——一旦设置 `HttpClient.connectionFactory`，`HttpClient` 便不再做 TLS 升级（曾导致
  登录报「400 plain HTTP sent to HTTPS port」），且 `ConnectionTask` 为 final class，
  https 永远无法自选 IP。评估自建 HTTP 层与 CONNECT 隧道代理两条替代路后决定**整体
  移除、回退原生 `HttpClient`**：`network_dns*.dart` / `network_socket_factory_io.dart`
  / 设置项与「网络」分组均已删除，结论记录在 `docs/DNS_RESILIENCE_TODO.md`。**最终网络
  层与 v1.1.7 一致**，对用户没有网络行为变化，因此不写进 RELEASE_NOTES。
- 附属项目归入 `subprojects/`，发布输入入库 `release/`；任务稿归位 `docs/`。

## 发布 / 构建

- **`release/package_info.json` 的 sha256 由工具自动写入**：`tool/release.dart` 构建出
  APK 后计算 SHA-256，写进版本指针源副本（`version` / `versionCode` / `sha256`，保留
  `notes`）并回读校验；本地与 CI 同一套逻辑，不再手写、也不在 CI 里另写脚本（CI 只做
  独立对账）。`--no-package-info` 可关闭。指针**不写 `downloadUrl`**：地址由 App 内置
  模板按版本名拼接，确有特例时再手工加。
- **versionCode 规则**：**同一个 versionCode 不得分配给两个不同版本**（脚本分配前查
  历史，撞号直接失败）；编号本身**允许跳号**。此前文档里"必须逐次递增 / 不跳号"的表述
  已改。
- **App 内发布说明的生成**：`tool/gen_release_notes.dart` 把 `RELEASE_NOTES.md` 内联
  成 `lib/data/release_notes.dart`（已入库）；`tool/release.dart` 构建前自动调用。
  改了 RELEASE_NOTES 后本地也可单独 `dart run tool/gen_release_notes.dart` 刷新。
- **`release.yml`**：打 `v*` 标签即自动构建（arm64-only）并创建 GitHub Release，Release
  说明取 `RELEASE_NOTES.md`；新增"核对 package_info.json 的 SHA-256 与产物一致"这一步。

## 发布说明文件的维护

- v1.1.4 及更早版本的发布说明原先只在 App 内维护，现已补录进 `RELEASE_NOTES.md`
  （旧条目保持原样，未改写），使其成为**用户可见内容的唯一来源**。
