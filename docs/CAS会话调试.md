# CAS 会话调试：JSESSIONID 不绑定客户端

> 本文记录只读请求验证过的结论，供排查教务会话问题时参考。示例中的身份信息
> 已脱敏，不要将真实 Cookie、票据或学生信息写入仓库。

## 结论

JSESSIONID **不绑定客户端连接**。强智是标准 J2EE 会话，服务端只认 `JSESSIONID` 这个字符串的值。
浏览器 / PowerShell(Invoke-WebRequest) / 真 curl / Python 谁带着它发请求都行。

"4975B 登录页" = **没带 Cookie 的匿名请求**的结果，不是"凭证被绑定/外部注入失效"。

## 实测证据（2026-11-04 当场跑）

| 场景 | 命令要点 | 结果 |
|---|---|---|
| curl **带** Cookie（Git Bash 真 curl） | `-H "Cookie: JSESSIONID=<已脱敏>"` | `200`，响应约 33 KB，含 `Top1_divLoginName`，认证成功 |
| curl **不带** Cookie（匿名） | 省略 Cookie 头 | `200`，响应约 5 KB，`Top1_divLoginName` 出现 0 次，是登录页 |

同一会话 cookie 通过 PowerShell 与 curl 请求都得到过带数据的页面，没有出现
“只在浏览器里有效”的证据。

## 你那边 curl 拿到 4975B 的真正原因

不是凭证绑定，是 **cookie 没真正进入请求头**，最常见的两种：

1. **PowerShell 的 `curl` 是 `Invoke-WebRequest` 的别名，不是 curl.exe。**
   PowerShell 里用 `-Headers @{Cookie="JSESSIONID=…"}` 能正确带 cookie（所以你拿到 32972B）；
   但 `-H "Cookie: $c"` 这种写法里 `$c` 是 PowerShell 变量，若命令跑到 Git Bash / 另一个 shell，
   变量为空 → `-H` 收空串 → 没 cookie → 4975B。
2. 真 curl 的 `-H "Cookie: JSESSIONID=xxx"` 已验证可用（见上表 [A]）。

## 正确命令范式（PowerShell，用真 curl.exe + 同命令内展开变量）

```powershell
$cookie = "JSESSIONID=这里填值"
$out = "$env:TEMP\kb.html"
& curl.exe -s -o $out -w "%{http_code}/%{size_download}" `
  "https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL" `
  -X POST --data "cj0701id&demo&pageIndex=1&zc=&xnxq01id=2026-2027-1" `
  -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/146" `
  -H "Cookie: $cookie" `
  -H "Content-Type: application/x-www-form-urlencoded" `
  -H "Referer: https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL"
```

## 唯一判据

检查响应里有没有 `Top1_divLoginName`：
- **有** → cookie 生效，认证成功，正常解析
- **没有 + 约 4975B** → 你的 curl 又没把 cookie 传过去，回去查 `-H "Cookie: …"` 与变量作用域，**不是**凭证问题

## 另外

之前说"你给的两个 JSESSIONID 都失效，原因同"也不对：那两个当初用 curl 都成功过；若后来再用时失效，
是**会话过期**（浏览器关闭 / 超时），不是绑定客户端。过期 ≠ 绑定，差很远。
