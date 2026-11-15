# GitHub Releases 备份

## 功能边界

- 用户通过梨课程自己的 GitHub App 在浏览器完成 OAuth 授权。
- GitHub App 安装到用户选择的私有仓库，Repository permission 使用
  `Contents: Read and write`。
- 每次上传创建一个新的 Release，并保存一个完整的加密 `.likecheng` 二进制资产。
- 多个 Release 保留多个恢复版本；恢复时读取最近 100 个 Release。
- GitHub 只负责存储，备份继续使用梨课程原有 AES-GCM 加密与口令流程。

## GitHub App 配置

> **必须允许安装到其他账号。** 如果 App 仍是 `Only on this account`，普通用户的
> OAuth 授权页会直接返回 GitHub 404。请到 GitHub App 设置点击
> `Make this GitHub App public`。
> 可运行 `dart run tool/check_github_app_visibility.dart` 检查当前 App：
>
> ```powershell
> dart run tool/check_github_app_visibility.dart --slug=likecheng-njust-schedule
> ```

1. Repository permissions 开启：
   - `Contents: Read and write`
   - `Repository creation: Read and write`
2. 开启 `Expire user authorization tokens`。
3. Callback URL：

```text
https://oauth-gateway.njust.wiki/github/callback
```

4. Setup URL：

```text
https://oauth-gateway.njust.wiki/github/setup
```

5. 开启 `Redirect on update`，安装或修改仓库授权后自动返回梨课程。
6. 不需要 Gists 权限，也不需要 Device Flow。
7. 把 App 安装到目标私有仓库。安装时只选择用于备份的仓库。
8. “Where can this GitHub App be installed?” 必须为 **Any account**。
   如果当前是 `Only on this account`，在 App 设置中点击
   `Make this GitHub App public`。

修改 App 权限后，已有安装不会自动获得新权限。需要在 GitHub 的 App 安装设置
中批准权限更新，然后回到梨课程重新连接 GitHub。应用内 GitHub 备份菜单提供
「检查 GitHub App 权限」入口；创建仓库返回 403 时会保留 GitHub 原始错误，
不再反复清除本地授权。

客户端构建参数：

```text
--dart-define=GITHUB_OAUTH_GATEWAY_URL=https://oauth-gateway.njust.wiki/
```

## 授权

1. App 生成一次性 `state`、`code_verifier` 和 S256 `code_challenge`。
2. App 打开网关 `/github/authorize`，由网关跳转 GitHub。
3. GitHub 授权完成后回调网关。
4. 网关通过 `likecheng://oauth/github?code=...&state=...` 自动返回梨课程。
5. App 校验 state，并把 code 与 verifier 发给网关换取访问令牌。
6. App 使用用户访问令牌列出安装实例和 App 可访问的私有仓库。

## 仓库选择

- 只显示同时满足“私有仓库”和 App 安装可访问的仓库。
- 用户可显式创建新的私人仓库，默认名称为 `likecheng-backup`。
- 创建请求使用 `private=true` 和 `auto_init=true`，确保存在默认分支。
- 遇到同名仓库 422 时，回查 App 已授权的同名私有仓库；无法访问时提示先安装 App。
- 用户选择的仓库保存在本机。
- 没有可用仓库时，App 提供 GitHub App 安装入口。
- 更换仓库不会删除旧仓库中的 Release。

## 上传

1. 生成唯一 tag：`likecheng-backup-YYYYMMDD-HHmmss-随机后缀`。
2. 创建 draft Release，正文只记录格式版本、创建时间和口令状态。
3. 通过 Release `upload_url` 上传原始 `.likecheng` 二进制资产。
4. 资产上传成功后把 Release 发布，避免恢复列表出现没有资产的半成品。
5. 单个备份上限 100 MB。

## 恢复

1. 请求一次最近 30 个 Release 的列表元数据。GitHub 会在每个 Release 的
   assets 中返回资产 ID、文件名、大小和 digest，不会下载资产内容。
2. 只识别带梨课程 Release 正文标记和 `.likecheng` 资产的版本。
3. 用户选中版本后，才使用 GitHub Release Asset API 下载这一份二进制内容。
4. 使用 API 返回的资产大小和 `digest` 校验下载结果。
5. 回到现有本地备份口令与恢复策略流程。

## 安全

- Client Secret 只存在于梨课程 OAuth 网关。
- App 不把 GitHub 密码、Client Secret 或仓库令牌写入日志。
- 访问令牌和刷新令牌继续使用本地混淆格式保存。
- Release 位于用户选择的私有仓库；仓库权限决定谁能读取备份。
- 备份仍是加密文件，建议用户设置备份口令。
