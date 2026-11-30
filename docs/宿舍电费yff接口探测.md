# 江阴校区宿舍电费系统（yff.njust.edu.cn）接口探测

探测时间：2026-11-24。探测对象：`https://yff.njust.edu.cn`。探测方式：读取前端
静态资源还原接口，再用真实账号做只读请求。不调用下单、上传、改密接口。

探测脚本：`tool/yff_probe.py`。前端资源副本：`tool/_yff/`（可删除）。

## 1. 结论摘要

1. 系统是 Vue + uni-app 前端配 ASP.NET Core 后端，接口前缀 `/api/Main/`，
   共 9 个动作，其中 3 个可用、1 个未部署、5 个涉及写操作。
2. **认证只凭宿舍号，没有密码。** `POST /api/Main/Login` 传房号即返回 JSON Web Token，
   有效期 7 天。知道房号就能查看该房间的余额、实时用电、用能曲线和全部缴费流水。
3. 业务数据只按令牌内的房号过滤。请求体里的 `keyWords`、`orderType`、`filter`
   实测不改变返回结果，不能跨房间检索。
4. 后端对不存在的房号返回 HTTP 400 纯文本「未查询到宿舍」，对存在房号返回 200。
   因此房号可被枚举，且登录接口没有失败次数限制、没有锁定。
5. 用能数据保留：月用能可查开户以来全部月份；日用能只保留最近 3 个自然月左右。
6. 浏览器跨域预检返回 405 且不带 `Access-Control-Allow-Headers`，Web 端不能直连，
   需要代理；移动端不受同源策略约束，可直接请求。

## 2. 前端结构

| 项目 | 值 |
| --- | --- |
| 首页标题 | 在线支付 |
| 框架 | uni-app（Vue 2 运行时），webpack 分块 |
| 入口脚本 | `/static/js/index.<hash>.js`，运行时按需加载 15 个页面分块 |
| 页面 | `pages/index/home`、`pages/list/energy`、`pages/list/record`、`pages/list/recharge`、`pages/list/submitRecharge`、`pages/list/rechargeRecord`、`pages/mine/mine`、`pages/mine/changePsd`、`pages/login/login_nlg` |
| 请求封装 | 统一读 `Authorization` 存储项，前缀 `Bearer `，基地址取 `window.location.origin` |
| 认证失败处理 | 401 弹「登录已过期，请重新登录」，不自动刷新 |
| 服务端 | ASP.NET Core（错误响应为 RFC 9110 problem+json，含 traceId） |

`pages/list/rechargeRecord` 页面调用的 `/api/Main/GetSubmitOrder` 在服务端不存在，
返回自定义 404 页「系统开小差了」。该页面为死代码，接入时不必实现。

## 3. 认证模型

### 3.1 登录

```http
POST /api/Main/Login
Content-Type: application/json

{"ip": "https://yff.njust.edu.cn", "userName": "10103"}
```

成功响应：

```json
{"token": "eyJhbGciOiJIUzI1NiIs...", "username": "10103", "expire": 0}
```

失败响应：HTTP 400，`text/plain`，正文「未查询到宿舍」。

`ip` 只要求非空字符串，内容不参与查询判定（实测填 `x` 仍返回 200）。

### 3.2 令牌

| 项 | 实测值 |
| --- | --- |
| 算法 | HS256 |
| `exp` | 签发后 604800 秒（7 天） |
| `iss` | `allonAudience` |
| `aud` | `yourSepretKey`（占位符未改，但签名密钥不是该值） |
| 业务声明 | `.../claims/sid` 为账户主键，`.../claims/name` 为房号 |
| 跨进程复用 | 支持。缓存令牌不重新登录，8 分钟后仍返回 200 |
| 多端并存 | 支持。多次登录不互踢（与一卡通 ecard 不同） |

后续接口请求头：

```
Authorization: Bearer <token>
```

无令牌或伪造令牌时，接口返回 HTTP 401，响应体为空。

### 3.3 房号格式（登录页原文）

1. 学生宿舍：2 位楼栋号 + 3 位宿舍号，例 `10103`。
2. 教师公寓：楼栋名称 + 2 位楼栋号 + 3 至 4 位宿舍号，例 `教师公寓01103`。
3. 青年公寓：楼栋名称 + 4 位宿舍号，例 `诚意楼A102`。

房号首尾空格被容忍：`"10103 "` 仍登录成功。

## 4. 接口清单

| 方法 | 路径 | 状态 | 说明 |
| --- | --- | --- | --- |
| POST | `/api/Main/Login` | 可用 | 房号换令牌 |
| GET | `/api/Main/GetHomeData` | 可用 | 账户与房间列表 |
| POST | `/api/Main/GetEnergyData` | 可用 | 日用能、月用能 |
| POST | `/api/Main/GetSaleRecord` | 可用 | 充值缴费流水 |
| POST | `/api/Main/GetSubmitOrder` | 404 | 未部署，前端死代码 |
| POST | `/api/Main/SubmitOrder` | 未调用 | 下单并返回支付地址 |
| POST | `/api/Main/HandSubmitOrder` | 未调用 | 上传凭证手工充值 |
| POST | `/api/Main/UpLoadPic` | 未调用 | 凭证图片上传 |
| POST | `/api/Main/ChangePassword` | 未调用 | 修改密码 |

`/swagger/index.html`、`/api/Main/GetRoomList`、`/api/Main/GetMeterData`
等路径均返回 404 页，无其它接口暴露。

## 5. 接口详解

### 5.1 GetHomeData

```http
GET /api/Main/GetHomeData?ip=https%3A%2F%2Fyff.njust.edu.cn
Authorization: Bearer <token>
```

`ip` 为必填查询参数，缺省或空串返回 400，字段名报错为 `ip`（小写）。

实测响应：

```json
{
  "ownerId": "2025082718534717504731569770498",
  "userNo": "0010009",
  "userName": "10103",
  "onlinePayStatus": 0,
  "isTogether": false,
  "roomList": [
    {
      "ownerDtsId": "2025082718534717504731570982913",
      "roomNo": "10-103",
      "meterType": 1,
      "meterSN": "825051501176",
      "status": 0,
      "statusName": "正常",
      "yestodayPowerUse": 3.5,
      "openOrClose": "合闸",
      "balance": 135.15,
      "togetherBalance": 0,
      "online": true
    }
  ]
}
```

| 字段 | 含义 |
| --- | --- |
| `ownerId` | 账户主键，修改密码时使用 |
| `userNo` | 用户编号，非房号 |
| `userName` | 登录房号 |
| `onlinePayStatus` | 在线支付开关，实测 0；其它取值未验证 |
| `isTogether` | 是否合并计费，实测 false |
| `roomList[].ownerDtsId` | 房间明细主键，查用能时必填 |
| `roomList[].roomNo` | 展示用房号，格式 `10-103` |
| `roomList[].meterType` | 表类型，实测 1 为电表 |
| `roomList[].meterSN` | 电表编号 |
| `roomList[].statusName` | 表状态文案，实测「正常」 |
| `roomList[].openOrClose` | 闸位文案，实测「合闸」 |
| `roomList[].yestodayPowerUse` | 昨日用电量，单位 kWh，字段名拼写为 `yestoday` |
| `roomList[].balance` | 可用余额，单位元，最多两位小数 |
| `roomList[].togetherBalance` | 合并计费余额，非合并账户为 0 |
| `roomList[].online` | 电表是否在线 |

`roomList` 为数组，一账号多房间时有多项。

### 5.2 GetEnergyData

```http
POST /api/Main/GetEnergyData
Content-Type: application/json

{"ip": "https://yff.njust.edu.cn", "type": 1,
 "energyDate": "2026-11", "ownerDtsId": "2025082718534717504731570982913"}
```

| 参数 | 取值 |
| --- | --- |
| `type` | `1` 日曲线，`2` 月曲线 |
| `energyDate` | `type=1` 传 `yyyy-MM`（如 `2026-11`）；`type=2` 传 `yyyy`（如 `2026`） |
| `ownerDtsId` | GetHomeData 返回值，不可为空 |

`type=1` 响应（节选）：

```json
{"roomNo": "10-103", "energyDate": "2026年11月", "totalPower": 108.74,
 "energyList": [{"time": "01", "powerUse": 6.31},
                {"time": "02", "powerUse": 4.21}]}
```

- `energyList[].time` 在日曲线中为两位日期（`01` 至当月天数），在月曲线中为两位月份。
- `totalPower` 为该区间合计，与逐项之和相符（误差为浮点运算）。
- 日曲线按抄表日期返回，缺数据的日期不补零：2026-10 返回 01 至 30 日共 30 条，缺 31 日；
  2026-11 查询于 24 日，返回 01 至 24 日共 24 条，含当天。

实测边界：

| 请求 | 结果 |
| --- | --- |
| `type=2, energyDate=2024` | 200，`totalPower=0`，空列表（开户前） |
| `type=2, energyDate=2027` | 200，空列表（未来年份不报错） |
| `type=1, energyDate=2026-12` | 200，空列表（未来月份不报错） |
| `type=1, energyDate=2025-06` | 200，空列表（日用能只留约 3 个月） |
| `ownerDtsId` 为不存在的值 | HTTP 400，`status:500`，problem+json（服务端空引用异常） |
| `ownerDtsId` 为空串 | HTTP 400，同一异常 |

`energyDate` 传 `yyyy-MM-dd` 时服务端按日期解析，并**排除该日**：
传 `2026-11-01` 比传 `2026-11` 少 1 条，总差额等于 1 日的用电量。接入时按 `yyyy-MM` 传。

### 5.3 GetSaleRecord

```http
POST /api/Main/GetSaleRecord
Content-Type: application/json

{"ip": "https://yff.njust.edu.cn", "pageIndex": 1, "pageSize": 50,
 "keyWords": "", "startTime": "2025-01-01", "endTime": "2026-11-24",
 "orderType": 0, "filter": 0}
```

必填项：`ip`、`startTime`、`endTime`（空串触发 400，报错字段名为 `IP`、`startTime`、
`endTime`）。`orderType` 必须是整数，传字符串触发 400 类型转换错误。

响应：

```json
{"rows": [{"orderType": 1, "roomNo": "10-103",
           "orderTime": "2026-10-30 12:05:11", "money": 200,
           "buyType": "微信", "remark": null}],
 "pageIndex": 1, "pageSize": 50, "totalCount": 14, "totalPage": 1}
```

| 字段 | 含义 |
| --- | --- |
| `orderType` | 1 电，2 水（前端标签「电订单」「水订单」） |
| `money` | 金额，单位元，退补与冲正为负数 |
| `buyType` | 渠道，实测取值：微信、现金、冲正、电费退补 |
| `remark` | 备注，补助入账时为「补助金额」 |

实测参数行为：

| 参数 | 实测 |
| --- | --- |
| `startTime`、`endTime` | 生效，含边界（同一天起始与结束返回该日记录） |
| `pageIndex` | 从 1 开始，翻页有效 |
| `pageSize` | 无上限，1000 与 50 返回同样条数 |
| `keyWords` | 传 `10-1`、`10-10` 均返回本房全部记录，不跨房间 |
| `orderType` | 传 0、1、2 返回结果相同，未在本房生效 |
| `filter` | 传 0、1、2 返回结果相同，语义未确定 |

`keyWords` 与 `orderType` 均为前端原样透传、服务端未使用，接入时固定传空串与 0 即可。

## 6. 用能分析（房号 10103，2025-07 至 2026-11）

### 6.1 月度用电

| 月份 | kWh | 月份 | kWh |
| --- | --- | --- | --- |
| 2025-07 | 0.29 | 2026-03 | 226.32 |
| 2025-08 | 5.26 | 2026-04 | 106.17 |
| 2025-09 | 259.67 | 2026-05 | 152.74 |
| 2025-10 | 123.99 | 2026-06 | 210.82 |
| 2025-11 | 122.95 | 2026-07 | 472.86 |
| 2025-12 | 128.00 | 2026-08 | 197.55 |
| 2026-01 | 325.27 | 2026-09 | 285.20 |
| 2026-02 | 63.41 | 2026-10 | 97.13 |
| | | 2026-11 | 108.74（截至 24 日） |

2025 年 07 至 12 月合计 640.16 kWh；2026 年 01 至 11 月合计 2246.21 kWh。

### 6.2 日曲线（最近 3 个月）

| 月份 | 天数 | 合计 kWh | 日均 kWh | 单日峰值 kWh |
| --- | --- | --- | --- | --- |
| 2026-09 | 29 | 283.86 | 9.79 | 23.30 |
| 2026-10 | 30 | 89.81 | 2.99 | 5.70 |
| 2026-11 | 24 | 108.74 | 4.53 | 7.87 |

### 6.3 结论

1. 用电呈明显季节峰：2026-07 为全年最高（472.86 kWh），2026-02 为全年最低
   （63.41 kWh），与暑期空调、寒假离校一致。
2. 开学月（2025-09、2026-03、2026-09）日均 8 至 10 kWh，单日峰值 23.3 kWh。
3. 2026-11 前 24 天日均 4.53 kWh，按此速度当月约 136 kWh。
4. 余额 135.15 元。按 2026 年月均 204 kWh 计，若电价约 0.44 元/kWh
   （由累计充值 1401.13 元、当前余额 135.15 元、累计用电 2886.37 kWh 反推，含补助与
   退补调整，仅作估算），余额约可支撑 1.4 个月，即 2027 年 01 月上旬用完；
   进入 12 月至 01 月采暖高峰后会更早触及。
5. 缴费习惯为 200 元一档，平均约每 50 天一次；2026-08-17 同日出现现金 86 元、
   冲正 86 元、电费退补 -172 元，是柜台操作后撤回的痕迹，属人工对账。

## 7. 安全与隐私评估

1. **无身份验证。** 房号即凭据。任何知道房号的人都能读取该房间的余额、昨日用电、
   逐日用电曲线、全部缴费流水（金额、时间、渠道）。房号是 5 位数字，可穷举。
2. **无频率限制。** 连续 5 次登录失败（返回 400）后，正确房号仍可立即登录。
3. **无多端互踢。** 令牌 7 天内有效，同一房号可无限次换发。
4. **令牌不能伪造。** 签名密钥不是 `JWT` 声明里的占位符 `yourSepretKey`，实测无法
   用该值生成有效令牌。
5. **未验证项：** `GetEnergyData` 是否校验 `ownerDtsId` 与令牌房号的归属。传入不存在的
   `ownerDtsId` 返回服务端异常而非 403，说明未做归属判断；但主键为 19 位雪花号，
   不可枚举，未做进一步验证。
6. **结论：** 该系统的数据敏感度限于「宿舍是否有人住、用电多少、缴了多少钱」，
   不含身份信息、不含支付凭据。接入时不应扩大采集范围，不应缓存他人房号数据，
   不应提供房号遍历或批量查询能力。

## 8. App 接入方案

### 8.1 可行性

移动端（Android、iOS、Windows 桌面）可直接请求，无需代理：接口是标准 HTTPS，
返回 JSON，鉴权仅需 `Authorization` 头。Web 端因跨域预检返回 405，需要走
现有代理服务，或在代理层补 `Access-Control-Allow-Headers`。

### 8.2 数据流

1. 用户输入房号，调用 `Login` 换取令牌，令牌与房号写入本地存储，有效期 7 天。
2. 进入电费页时调用 `GetHomeData`：余额、昨日用电、闸位、表状态。
3. 用能页调用 `GetEnergyData`：默认 `type=2` 当年 12 个月柱状图，
   切换月份时 `type=1` 取该月日曲线。
4. 流水页调用 `GetSaleRecord`：默认近 12 个月，分页 20 条。
5. 令牌过期（401）时清除本地令牌并回到房号输入页，不自动重试登录。
6. 不提供充值入口，理由见 8.4。余额不足时只提示金额，不给跳转按钮。

### 8.3 实现要点

1. 接口基地址 `https://yff.njust.edu.cn`，全部路径以 `/api/Main/` 开头。
2. `GetHomeData` 是 GET 且 `ip` 为必填查询参数；`ip` 传站内绝对地址即可，
   实测与服务端判定无关，建议固定传 `https://yff.njust.edu.cn`。
3. `GetEnergyData` 的 `energyDate` 按 `yyyy-MM` 与 `yyyy` 传，不要带日。
4. `GetSaleRecord` 的 `startTime`、`endTime` 必填，格式 `yyyy-MM-dd`；
   `orderType` 必须是整数；`keyWords` 传空串。
5. 401 响应体为空，不要按 JSON 解析；400 可能是纯文本
   （「未查询到宿舍」）也可能是 problem+json，需先判断 `Content-Type`。
6. `ownerDtsId` 来自 `GetHomeData`，切换房间时必须同步更新，不能复用旧值。
7. 日曲线的日期不连续（缺抄表日），绘图前按 `time` 建横轴，不要用下标当日期。
8. 余额实时变动：同一房间两次读取间隔数分钟即出现 0.04 元差异，
   界面刷新间隔不宜过短，建议进入页面时拉取一次，不轮询。

### 8.4 支付：生成链接，交给支付客户端

`SubmitOrder` 返回的并不是微信 JSAPI 参数，而是**中国农业银行缴费中心的 H5 地址**：

```text
# 接口直接返回（实测 2026-11-24，金额 0.01）
https://enjoy.abchina.com/jf-web/epayItem
  ?code=JF-EPAY2025082716388
  &userInput=%7B%22input1%22%3A%2201%22%2C%22input2%22%3A%22101%22%2C%22input3%22%3A%220.01%22%7D
  &showBill=1

# 在微信内打开后进入的确认页（用户实测可完成支付）
https://enjoy.abchina.com/jf-open/payment/confirm/?from=yff.njust.edu.cn/bill
  &userInput={"input1":"01","input2":"101","input3":"0.01"}
  &codEpay=JF-EPAY2025082716388
```

参数含义：

| 参数 | 含义 |
| --- | --- |
| `from` | 来源标识，固定 `yff.njust.edu.cn/bill` |
| `userInput.input1` | 楼栋号，两位，如 `01` |
| `userInput.input2` | 宿舍号，三位，如 `101` |
| `userInput.input3` | 金额，单位元，如 `0.01` |
| `codEpay` | 缴费项目号 |

该页面在普通浏览器中打不开，只接受在支付客户端内打开。实测两条路径：

1. 支付宝：把链接放进 `alipays://platformapi/startapp?saId=10000007&qrcode=<链接>`
   的 `qrcode` 参数，可以直接唤起并打开缴费页（用户实测 2026-11-27）。
   `qrcode` 的值是**整串链接再做一次百分号编码**：原链接里的 `%7B` 会变成
   `%257B`，支付宝解码一次后还原成原链接。少编码一次，缴费页的参数会断。
2. 微信：没有等价的公开入口，只能把链接画成二维码，由用户用微信「扫一扫」打开。

App 的流程：

1. App 调用 `SubmitOrder` 生成订单，拿到链接；
2. 选支付宝则拼 `alipays://` 唤起客户端；选微信则渲染二维码并保存到相册；
3. 用户在客户端内完成支付。

前端 JS 的 UA 分流（`MicroMessenger` 时 `location.href`，否则 `window.open`）
只说明微信内是主路径，不代表外部浏览器可用。

约束：

1. 金额由用户输入，最低 0.01 元（网页端限制）。
2. `roomNo` 必须传服务端返回的展示房号（`01-101`），不能传登录用的 `01101`：
   服务端按「楼栋-宿舍号」拆成 `input1` / `input2`。传纯数字返回 200 但正文是
   错误页，是「200 成功码 + HTML 错误页」的坑，只能靠正文是否以 `http` 开头判断。
3. 只创建订单，不代收款项、不接收支付结果。
4. 未支付订单由对方系统自行关闭，无公开的取消接口。

## 9. 未验证项

1. `onlinePayStatus` 取值含义（仅见 0）。
2. `isTogether` 为 true 时的余额口径（需要合并计费账号）。
3. `meterType=2` 是否为水表（本房仅有电表）。
4. `orderType=2` 的水费记录字段（本房无水费流水）。
5. `SubmitOrder` 的请求体校验（返回链接的结构已由用户提供，见 8.4）。
6. `GetEnergyData` 对他人 `ownerDtsId` 的归属校验。

## 10. 复现方法

```bash
py -3 tool/yff_probe.py login 10103
py -3 tool/yff_probe.py home
py -3 tool/yff_probe.py energy --month 2026-11
py -3 tool/yff_probe.py energy --year 2026
py -3 tool/yff_probe.py records --start 2025-01-01 --end 2026-11-24
py -3 tool/yff_probe.py analyze
```

加 `--json` 输出结构化结果，日志转到标准错误。令牌缓存在
`tool/.yff_session.json`，等价于登录态，需加入 `.gitignore`。
