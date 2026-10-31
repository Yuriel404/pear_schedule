# 学期报告 与 免密登录（二维码）交付说明

本文覆盖 2026-10-27 ~ 10-29 这批改动：学期报告（难度评测海报）、免密登录（CAS 二维码授权）、授权确认页、IP 归属地与 GBK 解码。目的是交接实现位置、协议依据、已知限制与验证状态。

---

## 一、交付清单

| 模块                    | 主要文件                                                                                                                           |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| 学期报告计算            | `lib/services/semester_report.dart`                                                                                                |
| 学期报告页面            | `lib/views/semester_report_page.dart`                                                                                              |
| 学期报告入口            | `lib/views/apps_page.dart`（应用页「学期报告」）                                                                                   |
| 二维码登录 service      | `lib/services/njust_jwc_service.dart`（`requestQrLoginToken` / `pollQrLoginStatus` / `completeQrLoginLogin` / `fetchCasUsername`） |
| 登录收尾                | `lib/repositories/account_repository.dart`（`completeQrLoginLogin`）、`lib/viewmodels/session_actions.dart`（`loginWithQrCode`）   |
| 免密登录界面            | `lib/views/login_page.dart`（`_QrLoginPanel`、`_ShareCard`）                                                                       |
| 授权确认页              | `web/login-auth.html`                                                                                                              |
| 设备型号 / GBK 解码通道 | `android/app/src/main/kotlin/.../MainActivity.kt`、`lib/services/device_model_service.dart`、`lib/services/gbk_codec_service.dart` |

---

## 二、免密登录（CAS 二维码授权）

### 2.1 协议依据（均为实测）

| 接口                                                 | 说明                                                                                          |
| ---------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `GET /authserver/qrCode/getToken?ts=<ms>`            | 返回 `QR-xxxxxxxx`；匿名可调                                                                  |
| `GET /authserver/qrCode/getCode?uuid=<uuid>`         | 返回二维码 PNG（本项目已改用本地生成，不再请求）                                              |
| `GET /authserver/qrCode/getStatus.htl?uuid=<uuid>`   | 纯文本：`0` 未扫 / `2` 已扫描待确认 / `1` 已确认 / `3` 已失效                                 |
| `POST /authserver/login?display=qrLogin&service=...` | 提交 `uuid / cllt=qrLogin / dllt=generalLogin / execution=e1s1 / _eventId=submit / rmShown=1` |

授权成功后 CAS 把登录态写进**发起会话**（`_qrLoginSession`）的 CookieJar，与密码登录拿到的是同一类 TGT。

实测有效期：生成后 65 秒仍为 `0`，195 秒为 `3`；App 本地超时取 **120 秒**，与文案「约 2 分钟」一致。

实测副作用：用旧 `uuid` 调 `getToken` 会让旧 `uuid` **立即失效**（`0 → 3`）并返回新 uuid。因此点「再次分享」后，之前发出去的链接立即作废。

### 2.2 会话复用与收尾

- 全程复用同一个 `NjustSession`：`requestQrLoginToken()` 新建 → `_qrLoginSession` 持有 → `completeQrLoginLogin()` 提交；
- 成功后**只松开引用，不 close**（`_detachQrLogin()`）：那个会话此时已是正式会话；
- `clearQrLogin()` 只在取消、超时、异常时调用，`clearSession()` 里也挂了一份；
- 学号在会话建立后才取：`fetchCasUsername()` → 取新 ticket → `serviceValidate` → `<cas:user>`。**登录那张 ticket 不能复用**（CAS 票据一次性，二次校验返回 `INVALID_TICKET`，已实测）；
- 拿到学号后用 `AccountType.fromStudentId()` 决定进本科 SSO 还是研究生门户——扫码本身与账号类型无关。

### 2.3 界面与文案

登录页底部「或 · 使用免密登录」进入第二屏（非弹窗），版面固定 360 高，上半区可滚动、底部按钮固定。

```text
免密登录
在手机上打开链接并点击确认，无需输入密码。

◉ 1. 点击「获取链接」并发送给「文件传输助手」
○ 2. 在微信「文件传输助手」对话框中打开链接
○ 3. 点击页面上的「确认登录」
○ 4. 返回梨课程，自动完成登录

[        获取链接        ]
已复制链接
本次授权申请自：河北省沧州市 联通（IP 101.74.211.178）
────────  或  ────────
      🔑 密码登录
```

- 步骤态：未开始 `radio_button_unchecked` / 当前 `radio_button_checked`（主色加粗）/ 完成 `check_circle_rounded`；
- 第 2、3 步合并为同一阶段（粘贴与点击是连续动作，App 感知不到中间事件）；
- 分享失败（`ShareResultStatus.dismissed` 或抛异常）时才出现「分享失败？请手动粘贴到文件传输助手并点击链接」，内容此时已在剪贴板。

### 2.4 分享形态

主操作为**图片卡片**（`RepaintBoundary` 离屏渲染 → `toImage(pixelRatio: 3)` → `XFile.fromData`），卡片内含：本地生成的二维码（`qr_flutter`）、链接原文、生成时间（UTC+8，精确到秒）、有效期、来源网络、安全提醒。

微信 Android 端接收外部分享只取 `EXTRA_STREAM`、丢弃 `EXTRA_TEXT`，所以卡片必须自带全部信息；文本仍写入剪贴板作为保底。

---

## 三、授权确认页 `web/login-auth.html`

### 3.1 位置与部署

页面放在 Flutter 的 `web/` 目录，随 `flutter build web` 复制进产物；`deploy_web.dart` 是覆盖式发布，但只保留 `.git/.nojekyll/README/CNAME/.gitignore`，**放在 `web/` 里才不会被清掉**。

线上地址：`https://course.njust.store/login-auth.html`。

> **部署前不要发版**：页面未上线时分享出去的链接会 404。

### 3.2 参数与签名

```text
?p=<base64url(JSON)>&s=<base64url(HMAC-SHA256(p, key))>

JSON = { "u": "QR-…", "d": "设备名", "t": 生成毫秒, "ip": "…", "loc": "…" }
key  = njust-li-qr-2026   （App: _shareSignKey；页面: KEY）
```

- 签名对象是 `p` 的 base64url **文本本身**，两端一致；
- 页面用 `crypto.subtle.verify` 验签，失败即整页拒绝渲染（`链接无效或已被修改`）；
- 校验 `u` 满足 `^QR-[A-Za-z0-9_-]+$`；
- CAS 域名写死在页面内，**不接受任何外部跳转地址**，避免成为开放重定向；
- 所有文本用 `textContent` 写入，不做 HTML 解析。

### 3.3 安全边界（必须知道）

前端密钥可以被读出，**这不是安全边界**，只提高「随手改 URL 再转发」的门槛。真正的防护是：uuid 一次性、约 2 分钟时效、确认后仅发起方获得会话、以及页面上的设备名与来源网络提示。

### 3.4 页面内容

```text
梨课程 · 登录授权
你正在授权一台设备登录南京理工大学统一身份认证。
请先核对下面的信息。

发起设备：Google sdk_gphone64_x86_64
发起时间：2026-10-28 02:52:13（UTC+8）
剩余有效：112 秒
来源网络：日本 东京 Softbank（IP 114.51.41.1）

如果你刚才没有在梨课程里点「获取登录链接」，请直接关闭本页，不要继续。

[        继续前往统一身份认证        ]
```

倒计时归零后按钮置灰、提示失效；点击跳转用 `location.replace()`，避免回退到已作废的确认页。

---

## 四、IP 归属地与 GBK 解码

### 4.1 链路

```text
GET https://ehall2.njust.edu.cn/common/clientIp
  → {"errcode":"0","data":"114.51.41.1"}

GET https://whois.pconline.com.cn/jsFunction.jsp?callback=jsShow&ip=<ip>
  → if (window.jsShow){jsShow('日本 东京 Softbank','');}   （GBK）
```

### 4.2 为什么必须有 GBK 解码

Dart 只内置 UTF-8。pconline 的三个变体（`ipJson.jsp`、`jsFunction.jsp`）都返回 `charset=GBK`，`charset=utf8`、`encoding=utf8` 等参数全部无效，直接按 UTF-8 解码会得到 `�ӱ�ʡ`。

实现走平台原生解码，不引入码表依赖：

```dart
// lib/services/gbk_codec_service.dart
MethodChannel('njust_schedule/text_codec').invokeMethod('decodeGbk', bytes)
// Android: String(bytes, charset("GBK"))
```

通道不可用（Web / 桌面）时退回 `utf8.decode(allowMalformed: true)`。

### 4.3 采集时机与降级

`_requestLink` 里**先取 IP 与归属地，再拼分享链接**（顺序反了参数永远是空）。任一环节失败就静默跳过，不阻塞分享，界面也不显示该行。

---

## 五、学期报告

### 5.1 数据来源

全部来自本地课表 `ScheduleViewModel.scheduleCourses`，不联网、不涉及成绩。缓存课表也能打开，不要求登录。

### 5.2 评分规则

四个维度各按 0–3 分档，合计 0–12 分：

| 维度       | 3 分  | 2 分  | 1 分  |
| ---------- | ----- | ----- | ----- |
| 早八次数   | ≥10   | ≥5    | ≥1    |
| 最长连堂   | ≥9 节 | ≥7 节 | ≥5 节 |
| 跨楼次数   | ≥15   | ≥8    | ≥3    |
| 周末课节数 | ≥4    | ≥2    | ≥1    |

- 总分 → 百分制：`round(total / 12 * 100)`；
- 等级：≥9 `S`（天谴开局）、≥6 `A`（高压模式）、≥3 `B`（正常难度）、其余 `C`（养生局）；
- 星级：`round(score / 3 * 5)`，即 1→2、2→3、3→5；
- 主评语取**得分最高的维度**决定口径，因此 256 种组合不会千篇一律，同一份课表结果稳定。

### 5.3 海报

9:18 竖版（约手机屏幕比例），导出 3 倍后约 1080×2160。内容：标题、分数、评级+别名、四维星级、最忙的一天、常驻据点、周末课明细（有才显示）、底部二维码。

底部二维码指向 `https://m.njust.store`，文案为「长按识别，测测你的这学期有多硬核」（微信内是长按识别，不是扫码）。

### 5.4 刻意不做的事

- **不做「击败全校 x%」**：没有他人数据，写死即为编造，两个用户一对比就会穿帮；
- **不碰成绩**：涉及分数排行即越界；
- **不做 LLM 生成文案**：课表属作息画像，外发有隐私风险，且同一课表每次评级不同会失去可信度。

---

## 六、已知限制与风险

1. **依赖未公开接口**：`getToken` / `getStatus.htl` / `qrLoginForm` 与 `QR_LOGIN_ENABLED` 开关，教务改版即失效；界面必须始终保留「密码登录」退路。
2. **单处登录与扫码冲突**：扫码阶段尚未拿到学号、账号类型未定，遇到单处登录提示时直接报错要求先关闭该设置，不走自动踢人。
3. **确认页为前端签名**：只能阻挡随手篡改，不能作为安全边界（见 3.3）。
4. **pconline 为第三方免费接口**：无 SLA，境外网络可能不可达，失败即静默降级。
5. **二维码登录不写凭据**：`persistCredentials: false`、密码为空串，`hasSavedCredentials` 为 false，之后自动重登仍要求密码。

---

## 七、验证状态

- `flutter analyze lib test`：无问题；
- 教室课表相关 12 项解析/时间测试：通过；
- x64 与 arm64 debug 包均构建成功；
- 模拟器 `emulator-5554` 与真机 `7491f69c` 均已安装运行；
- 实测通过：`getToken` 返回 uuid、`getStatus.htl` 状态流转、pconline 归属地（GBK 解码正确）、`serviceValidate` 读取 `cas:user`、确认页本地渲染与参数绑定。

**未验证**：真机上通过微信转发 → 点开确认 → App 自动完成登录的完整闭环（需要真实账号与另一台在线设备）。

---

## 八、待定项

| 项                                                  | 状态                                    |
| --------------------------------------------------- | --------------------------------------- |
| 学期报告四维阈值                                    | 暂定，可按学校实际调整                  |
| 评级别名（养生局 / 正常难度 / 高压模式 / 天谴开局） | 暂定，待产品确认                        |
| 海报底部引导文案                                    | 已改为「长按识别…」+ 二维码，文案可再议 |
| 新增「晚课」「空窗」维度                            | 已评估，暂未实现                        |
| `web/login-auth.html` 上线                          | 待部署，未部署前不能发版                |
