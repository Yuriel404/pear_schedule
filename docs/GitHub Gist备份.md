# GitHub Gist 备份

## 功能边界

- 用户通过梨课程自己的 GitHub App 使用 OAuth Device Flow 授权；客户端只包含公开
  的 Client ID，不包含 Client Secret，也不保存 GitHub 密码。
- 每次上传创建一个新的 secret Gist，保留多个历史版本。
- 备份仍使用本地 `LiKeCheng-*.likecheng` 加密格式；Gist 只负责存储。
- secret Gist 不是真正的私有仓库，知道链接的人仍可访问。用户不应公开转发链接。

## GitHub App 配置

1. 在 GitHub App 设置中为账号权限开启 `Gists: Read and write`。
2. 开启 Device Flow。
3. 构建时传入公开的 Client ID：

```text
--dart-define=GITHUB_APP_CLIENT_ID=<client_id>
```

App 请求 `offline_access`，因此 GitHub App 应允许可过期用户令牌。访问令牌默认
8 小时有效，刷新令牌最长 6 个月未使用；两者都使用现有本地混淆格式保存。

## 连接方式

1. App 调用 `POST https://github.com/login/device/code` 获取一次性用户代码。
2. 用户在 GitHub 输入代码并授权梨课程。
3. App 按 GitHub 返回的间隔轮询 `/login/oauth/access_token`。
4. 授权成功后读取 `GET /user`，显示头像与用户名。
5. 用户可随时在卡片菜单中断开，或在 GitHub 设置中撤销 App 授权。

## 上传

Gist REST API 对单文件内容读取有 1 MB 限制，因此备份按 Base64 文本切分：

- 单个分片最多约 700 KB 字符；
- `LiKeCheng.manifest.json` 记录原文件名、创建时间、口令状态、原始字节数、
  SHA-256 和分片数量；
- 原始备份超过 8 MB 时直接拒绝，并提示改用百度网盘或本地文件；
- Gist 设置为 `public: false`，即 secret Gist。

Gist 渠道不新增另一套加密逻辑，直接复用百度网盘渠道使用的现有 `.likecheng`
备份包和用户口令流程。

## 恢复

1. 读取当前账号最近 100 个 Gist，只识别 `LiKeCheng backup|v1|` 描述。
2. 用户选择版本和覆盖策略。
3. 下载全部分片，按清单校验长度与 SHA-256。
4. 回到现有本地备份口令和恢复流程。

Gist 文件被截断时会通过 `raw_url` 读取；校验失败、分片缺失或令牌权限不足都会
拒绝恢复，不写入部分数据。
