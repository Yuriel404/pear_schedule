#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NJUST 江阴校区宿舍电费（yff.njust.edu.cn）只读探测客户端。

## 系统性质

Vue + uni-app 单页应用，ASP.NET Core 后端。**登录只要宿舍号，没有密码**：

    POST /api/Main/Login  {"ip": "<站内绝对地址>", "userName": "10103"}
    → {"token": "<HS256 JWT>", "username": "10103", "expire": 0}

token 的 exp 是签发后 168 小时（7 天）。后续接口用 `Authorization: Bearer <token>`；
业务数据只按 token 里的 name（房号）过滤，请求体里的分页/关键字参数不影响数据归属。

房号格式（登录页原文）：
- 学生宿舍：2 位楼栋号 + 3 位宿舍号，如 10103
- 教师公寓：楼栋名称 + 2 位楼栋号 + 3-4 位宿舍号，如 教师公寓01103
- 青年公寓：楼栋名称 + 4 位宿舍号，如 诚意楼A102

不存在的房号返回 HTTP 400 纯文本「未查询到宿舍」，可据此枚举房号。

## 接口

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | /api/Main/Login | 房号换 token |
| GET  | /api/Main/GetHomeData?ip= | 账户 + 房间列表（余额、表号、昨日用电、闸位）|
| POST | /api/Main/GetEnergyData | 日用能（type=1）或月用能（type=2）|
| POST | /api/Main/GetSaleRecord | 充值/缴费流水，按 token 房号过滤 |
| POST | /api/Main/SubmitOrder | 下单支付（**本脚本不调用**）|
| POST | /api/Main/HandSubmitOrder | 上传凭证的手工充值（**未部署，404**）|
| POST | /api/Main/UpLoadPic | 凭证图片上传（**本脚本不调用**）|
| POST | /api/Main/ChangePassword | 改密码（**本脚本不调用**）|

## 用法

```bash
py -3 tool/yff_probe.py login 10103
py -3 tool/yff_probe.py home
py -3 tool/yff_probe.py energy --month 2026-11
py -3 tool/yff_probe.py energy --year 2026
py -3 tool/yff_probe.py records --start 2026-01-01 --end 2026-11-24
py -3 tool/yff_probe.py analyze            # 月用能 24 个月 + 近 3 个月日曲线
```

## 安全约定

- 只读：不调用任何下单、上传、改密接口；
- token 缓存 `tool/.yff_session.json`，等价于登录态，不进仓库。
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from typing import Dict, List, Optional

import requests

BASE = "https://yff.njust.edu.cn"
CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".yff_session.json")

UA = (
    "Mozilla/5.0 (Linux; Android 16; Pixel 10) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/158.0.0.0 Mobile Safari/537.36"
)

_JSON = False


def log(message: str = "") -> None:
    print(message, file=sys.stderr if _JSON else sys.stdout, flush=True)


# ---------------------------------------------------------------------------
# 会话
# ---------------------------------------------------------------------------

def new_session() -> requests.Session:
    session = requests.Session()
    session.trust_env = False
    session.headers.update({
        "User-Agent": UA,
        "Accept": "application/json, text/plain, */*",
        "Referer": BASE + "/",
        "Origin": BASE,
        "Content-Type": "application/json",
    })
    return session


def save(session: requests.Session, token: str, user: str) -> None:
    data = {"token": token, "userName": user, "saved_at": int(time.time())}
    with open(CACHE, "w", encoding="utf-8") as handle:
        json.dump(data, handle, ensure_ascii=False)
    try:
        os.chmod(CACHE, 0o600)
    except Exception:  # noqa: BLE001
        pass


def load() -> Optional[Dict[str, object]]:
    if not os.path.exists(CACHE):
        return None
    try:
        with open(CACHE, encoding="utf-8") as handle:
            return json.load(handle)
    except Exception:  # noqa: BLE001
        return None


def auth_headers(token: str) -> Dict[str, str]:
    return {"Authorization": "Bearer " + token, "Content-Type": "application/json"}


def is_json(response: requests.Response) -> bool:
    return "application/json" in response.headers.get("Content-Type", "")


def call(session: requests.Session, method: str, path: str, token: str = "",
         params: Optional[Dict] = None, body: Optional[Dict] = None,
         attempts: int = 3) -> Dict[str, object]:
    """统一请求，返回 {"status", "json"|"text"}；网络超时重试。"""
    url = BASE + path
    last: Dict[str, object] = {"status": 0, "text": "no attempt"}
    for index in range(attempts):
        try:
            response = session.request(
                method, url, params=params, json=body,
                headers=auth_headers(token) if token else {},
                timeout=40,
            )
        except requests.RequestException as error:
            last = {"status": 0, "text": f"{type(error).__name__}: {error}"}
            if index + 1 < attempts:
                log(f"    网络异常，第 {index + 1} 次重试：{type(error).__name__}")
                time.sleep(2)
            continue
        if is_json(response):
            try:
                return {"status": response.status_code, "json": response.json()}
            except Exception:  # noqa: BLE001
                return {"status": response.status_code, "text": response.text[:2000]}
        return {"status": response.status_code, "text": response.text[:2000]}
    return last


def require_token() -> tuple[requests.Session, str, str]:
    cached = load()
    if not cached:
        log("没有缓存 token，先跑：login <房号>")
        raise SystemExit(2)
    return new_session(), str(cached["token"]), str(cached["userName"])


# ---------------------------------------------------------------------------
# 接口
# ---------------------------------------------------------------------------

def cmd_login(user: str) -> int:
    session = new_session()
    log(f"[login] 房号 {user}")
    result = call(session, "POST", "/api/Main/Login", body={"ip": BASE, "userName": user})
    status = result["status"]
    if status == 200 and "json" in result:
        payload = result["json"]
        token = str(payload.get("token", ""))
        save(session, token, str(payload.get("username", user)))
        log(f"    HTTP 200 · token {len(token)} 字符 · username={payload.get('username')}")
        log(f"    expire 字段={payload.get('expire')}（实际有效期看 JWT exp，7 天）")
        if _JSON:
            print(json.dumps({"ok": True, "username": payload.get("username"),
                              "token_len": len(token)}, ensure_ascii=False, indent=2))
        return 0
    log(f"    HTTP {status} · {str(result.get('text', ''))[:120]}")
    if _JSON:
        print(json.dumps({"ok": False, **result}, ensure_ascii=False, indent=2))
    return 1


def cmd_home() -> int:
    session, token, user = require_token()
    result = call(session, "GET", "/api/Main/GetHomeData", token,
                  params={"ip": BASE})
    log(f"[home] 房号 {user} · HTTP {result['status']}")
    if "json" not in result:
        log(f"    {str(result.get('text'))[:200]}")
        if _JSON:
            print(json.dumps({"ok": False, **result}, ensure_ascii=False, indent=2))
        return 1
    data: Dict = result["json"]  # type: ignore[assignment]
    log(f"    ownerId={data.get('ownerId')} userNo={data.get('userNo')} "
        f"onlinePayStatus={data.get('onlinePayStatus')} isTogether={data.get('isTogether')}")
    for room in data.get("roomList") or []:
        log(f"    {room.get('roomNo')} · 表号 {room.get('meterSN')} · "
            f"{room.get('statusName')} · {room.get('openOrClose')} · "
            f"余额 {room.get('balance')} · 昨日 {room.get('yestodayPowerUse')} 度 · "
            f"联网 {room.get('online')}")
        log(f"      ownerDtsId={room.get('ownerDtsId')} meterType={room.get('meterType')} "
            f"togetherBalance={room.get('togetherBalance')}")
    if _JSON:
        print(json.dumps({"ok": True, **data}, ensure_ascii=False, indent=2))
    return 0


def pick_owner_dts_id(session: requests.Session, token: str) -> str:
    result = call(session, "GET", "/api/Main/GetHomeData", token, params={"ip": BASE})
    rooms = ((result.get("json") or {}).get("roomList") or []) if "json" in result else []
    if not rooms:
        return ""
    return str(rooms[0].get("ownerDtsId", ""))


def energy(session: requests.Session, token: str, owner_dts_id: str,
           kind: int, date: str) -> Dict[str, object]:
    result = call(session, "POST", "/api/Main/GetEnergyData", token, body={
        "ip": BASE, "type": kind, "energyDate": date, "ownerDtsId": owner_dts_id,
    })
    return result


def cmd_energy(month: str, year: str) -> int:
    session, token, _ = require_token()
    owner = pick_owner_dts_id(session, token)
    if not owner:
        log("拿不到 ownerDtsId，先跑 home")
        return 1
    if month:
        kind, date = 1, month
    elif year:
        kind, date = 2, year
    else:
        kind = 1
        date = time.strftime("%Y-%m")

    result = energy(session, token, owner, kind, date)
    log(f"[energy] type={kind} date={date} · HTTP {result['status']}")
    if "json" not in result:
        log(f"    {str(result.get('text'))[:200]}")
        if _JSON:
            print(json.dumps({"ok": False, **result}, ensure_ascii=False, indent=2))
        return 1
    data: Dict = result["json"]  # type: ignore[assignment]
    total = data.get("totalPower")
    items: List[Dict] = data.get("energyList") or []
    log(f"    {data.get('roomNo')} · {data.get('energyDate')} · 合计 {total} kWh · {len(items)} 点")
    for item in items:
        log(f"      {item.get('time'):<4} {item.get('powerUse')}")
    if _JSON:
        print(json.dumps({"ok": True, **data}, ensure_ascii=False, indent=2))
    return 0


def cmd_records(start: str, end: str, page_size: int) -> int:
    session, token, _ = require_token()
    rows: List[Dict] = []
    page = 1
    total = 0
    while True:
        result = call(session, "POST", "/api/Main/GetSaleRecord", token, body={
            "ip": BASE, "pageIndex": page, "pageSize": page_size, "keyWords": "",
            "startTime": start, "endTime": end, "orderType": 0, "filter": 0,
        })
        if "json" not in result:
            log(f"[records] HTTP {result['status']} {str(result.get('text'))[:120]}")
            return 1
        data: Dict = result["json"]  # type: ignore[assignment]
        total = int(data.get("totalCount") or 0)
        batch = data.get("rows") or []
        rows.extend(batch)
        if len(rows) >= total or not batch:
            break
        page += 1
    log(f"[records] {start} ~ {end} · {total} 条")
    for row in rows:
        log(f"    {row.get('orderTime')} · {row.get('roomNo')} · "
            f"{row.get('money')} 元 · {row.get('buyType')} · orderType={row.get('orderType')}"
            f" · {row.get('remark') or ''}")
    if _JSON:
        print(json.dumps({"ok": True, "total": total, "rows": rows},
                         ensure_ascii=False, indent=2))
    return 0


def cmd_analyze() -> int:
    session, token, user = require_token()
    owner = pick_owner_dts_id(session, token)
    if not owner:
        log("拿不到 ownerDtsId")
        return 1
    this_year = int(time.strftime("%Y"))
    years = [this_year - 1, this_year]
    monthly: List[Dict[str, object]] = []
    for year in years:
        result = energy(session, token, owner, 2, str(year))
        data = result.get("json") or {}
        for item in data.get("energyList") or []:
            monthly.append({"year": year, "month": int(item["time"]),
                            "kwh": float(item["powerUse"])})
    daily: List[Dict[str, object]] = []
    cursor = time.localtime()
    months: List[str] = []
    year, month = cursor.tm_year, cursor.tm_mon
    for _ in range(3):
        months.append(f"{year:04d}-{month:02d}")
        month -= 1
        if month == 0:
            month = 12
            year -= 1
    for label in months:
        result = energy(session, token, owner, 1, label)
        data = result.get("json") or {}
        for item in data.get("energyList") or []:
            daily.append({"month": label, "day": int(item["time"]),
                          "kwh": float(item["powerUse"])})

    values = [float(m["kwh"]) for m in monthly]
    summary = {
        "user": user,
        "ownerDtsId": owner,
        "monthly": monthly,
        "monthly_count": len(values),
        "monthly_sum": round(sum(values), 2),
        "monthly_avg_of_nonzero": round(
            sum(v for v in values if v > 0) / max(1, sum(1 for v in values if v > 0)), 2),
        "monthly_max": max(values) if values else 0,
        "monthly_min_nonzero": min([v for v in values if v > 0], default=0),
        "daily": daily,
        "daily_count": len(daily),
        "daily_sum": round(sum(float(d["kwh"]) for d in daily), 2),
        "daily_max": max([float(d["kwh"]) for d in daily], default=0),
    }
    log(f"[analyze] {user} · 月用能 {len(monthly)} 点 · 日曲线 {len(daily)} 点")
    log("    月度（kWh）")
    for row in monthly:
        log(f"      {row['year']}-{int(row['month']):02d}  {row['kwh']}")
    log(f"    近 3 个月日曲线：合计 {summary['daily_sum']} kWh，单日峰值 {summary['daily_max']}")
    for label in months:
        part = [float(d["kwh"]) for d in daily if d["month"] == label]
        if part:
            log(f"      {label}  {len(part)} 天  合计 {round(sum(part), 2)}  日均 "
                f"{round(sum(part) / len(part), 2)}  峰值 {max(part)}")
    if _JSON:
        print(json.dumps({"ok": True, **summary}, ensure_ascii=False, indent=2))
    return 0


def main() -> int:
    global _JSON
    parser = argparse.ArgumentParser(description="NJUST 江阴校区宿舍电费只读探测")
    parser.add_argument("command",
                        choices=["login", "home", "energy", "records", "analyze"])
    parser.add_argument("target", nargs="?", default="", help="login 时传房号")
    parser.add_argument("--month", default="", help="日曲线月份，如 2026-11")
    parser.add_argument("--year", default="", help="月用能年份，如 2026")
    parser.add_argument("--start", default="", help="流水开始日期")
    parser.add_argument("--end", default="", help="流水结束日期")
    parser.add_argument("--page-size", type=int, default=50)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    _JSON = args.json

    if args.command == "login":
        if not args.target:
            log("login 需要房号，例如：login 10103")
            return 2
        return cmd_login(args.target.strip())
    if args.command == "home":
        return cmd_home()
    if args.command == "energy":
        return cmd_energy(args.month, args.year)
    if args.command == "records":
        start = args.start or f"{time.strftime('%Y')}-01-01"
        end = args.end or time.strftime("%Y-%m-%d")
        return cmd_records(start, end, args.page_size)
    return cmd_analyze()


if __name__ == "__main__":
    sys.exit(main())
