# JSON 信封、退出码与解析

## 成功

```json
{
  "schema": "njust.cli/v1",
  "ok": true,
  "command": "njust-cli schedule",
  "data": { "...": "..." },
  "warnings": ["当前学期没有课程，可能已修完"],
  "meta": {}
}
```

- `data` 的结构由命令决定；课表相关命令通常返回 `njust.schedule/v1` 结构。
- `warnings` 必须展示给用户（例如「历史学期需 --start-date」），不要静默丢弃。
- `meta` 可能包含 `out`、`term`、`source` 等附加信息。

## 失败

```json
{
  "schema": "njust.cli/v1",
  "ok": false,
  "command": "njust-cli score",
  "error": {
    "code": "AUTH_REQUIRED",
    "message": "还没有登录",
    "hints": ["运行 njust-cli login"]
  }
}
```

失败信息在 **stderr**，退出码非 0。判断成功以 `ok` 与退出码为准，不要只看 stdout。

## 退出码（sysexits）

| 码 | 含义 | 典型场景 |
|---|---|---|
| 0 | 成功 | |
| 1 | 检查不一致 | `share snapshot` 校验失败等 |
| 64 | 用法错误 | 参数/子命令不对 |
| 65 | 数据/解析错误 | 文件无法识别、页面结构变化 |
| 66 | 缺少输入 | 需要登录/需要指定参数 |
| 69 | 上游不可用 | 教务/接口超时、HTTP 错误 |
| 70 | 内部错误 | 未预期错误 |
| 75 | 可重试 | 临时网络问题 |
| 77 | 需要登录 | 会话缺失/失效 |
| 78 | 配置错误 | 配置项不合法 |

## 解析示例

PowerShell：

```powershell
$raw = njust-cli schedule --week 8 --json | ConvertFrom-Json
if (-not $raw.ok) { throw $raw.error.message }
$raw.data.courses | Select-Object title, dayIndex, startSection, endSection, teacher, location
```

jq：

```bash
njust-cli score --json | jq -r 'if .ok then .data else .error end'
njust-cli schedule list --json | jq -r '.data.courses[] | [.title,.teacher,.location] | @tsv'
```

Python：

```python
import json, subprocess
p = subprocess.run(["njust-cli", "schedule", "--json"], capture_output=True, text=True)
payload = json.loads(p.stdout)
if not payload["ok"]:
    raise SystemExit(payload["error"]["message"])
for course in payload["data"]["courses"]:
    print(course["title"], course["teacher"])
```

## 重试规则

- 网络类失败（69/75）可以重试一次；先确认不是登录态失效（77）。
- 参数/数据错误（64/65/66/78）不要重试，先修正输入。
- 不要自动重试可能产生副作用的操作；本 CLI 目前以只读为主，`login`/`sync` 除外。
- 会话失效（77）：提示用户重新 `login`，不要尝试复用旧 Cookie 或伪造请求。

## 输出模式选择

- 给人看：默认表格 + 颜色；终端不支持颜色时加 `--no-color`。
- 给脚本/Agent：始终 `--json`，按 `ok`/`error.code` 分支。
- `--quiet` 只抑制提示，不改变 `data`；不要把 `--quiet` 当成 `--json`。
