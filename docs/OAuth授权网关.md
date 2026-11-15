# OAuth 授权网关

服务端脚本：[`tool/baidu_netdisk_gateway.js`](../tool/baidu_netdisk_gateway.js)

该 Cloudflare Workers（或其他兼容模块语法平台）脚本同时提供：

- 百度网盘 OAuth 换票；
- GitHub App 回调授权、code 换 token 和 refresh token。

网关是无状态的，不保存用户文件、访问令牌或刷新令牌。

## GitHub App 配置

GitHub App 的 “Where can this GitHub App be installed?” 必须为
**Any account**。如果仍显示 `Only on this account`，请在 App 设置点击
`Make this GitHub App public`；否则非所有者访问授权页时 GitHub 会返回 404。

检查命令：

```powershell
dart run tool/check_github_app_visibility.dart --slug=likecheng-njust-schedule
```

GitHub App 需要：

- Repository permissions：
  - `Contents: Read and write`
  - `Repository creation: Read and write`（允许 App 显式创建私有备份仓库）
- 开启 `Expire user authorization tokens`；
- Device Flow 可以关闭，梨课程客户端不再使用；
- Callback URL：

```text
https://oauth-gateway.njust.wiki/github/callback
```

- Setup URL：

```text
https://oauth-gateway.njust.wiki/github/setup
```

建议开启 user-to-server token expiration，并在客户端请求 `offline_access`，这样
GitHub 会颁发 access token、refresh token 和有效期。

## 环境变量

| 变量 | 是否必需 | 说明 |
| --- | --- | --- |
| `GITHUB_CLIENT_ID` | 是 | GitHub App 的公开 Client ID |
| `GITHUB_CLIENT_SECRET` | 是 | 只放 Workers Secret，不能放进 App |
| `GITHUB_REDIRECT_URI` | 是 | 必须与 GitHub App 的 Callback URL 完全一致 |
| `GITHUB_APP_REDIRECT_URI` | 否 | 默认 `likecheng://oauth/github` |
| `GITHUB_APP_SLUG` | 否 | GitHub App 的 URL slug，用于生成私有仓库安装入口 |

设置 Secret：

```powershell
npx wrangler secret put GITHUB_CLIENT_SECRET
```

Client ID、回调地址和 App 深链可作为普通环境变量配置。

## 路由

### 发起授权

```text
GET /github/authorize?state=<state>&code_challenge=<S256>
```

`state` 必须是 16-256 位 URL-safe 随机字符串，`code_challenge` 必须是
`code_verifier` 的 S256 Base64URL 摘要。网关要求两项都存在，并固定使用：

```text
code_challenge_method=S256
```

### 授权回调

```text
GET /github/callback?code=<code>&state=<state>
```

网关只把 GitHub 的临时 `code` 和 `state` 转交给：

```text
likecheng://oauth/github
```

不在回调 URL 中携带 access token。自定义 scheme 即使被截获，没有 App 本机保存的
`code_verifier` 也无法换票。

### GitHub App 安装回调

```text
GET /github/setup?installation_id=<id>&setup_action=install
```

私有仓库安装完成后，网关会自动返回：

```text
likecheng://oauth/github?setup=1&installation_id=<id>&setup_action=install
```

客户端收到 `setup=1` 后刷新私有仓库列表，不执行 code 换票。

### 换取 token

```http
POST /
Content-Type: application/json
```

```json
{
  "provider": "github",
  "grant_type": "authorization_code",
  "code": "<github_code>",
  "code_verifier": "<pkce_verifier>"
}
```

### 刷新 token

```json
{
  "provider": "github",
  "grant_type": "refresh_token",
  "refresh_token": "<refresh_token>"
}
```

## 百度网盘兼容

原有请求保持不变：

- `GET ?action=config`
- `GET ?action=authorize&state=...`
- `POST` 且不带 `provider`，等价于 `provider=baidu`

## 安全边界

- `GITHUB_CLIENT_SECRET` 只存在于 serverless 环境，不进入 APK；
- `state` 由 App 生成并校验，防止 CSRF；
- PKCE 防止自定义 scheme 截获 code 后直接换票；
- 网关不持久化 code、token 或 Release 备份数据；
- 所有 token 响应均带 `Cache-Control: no-store`。
