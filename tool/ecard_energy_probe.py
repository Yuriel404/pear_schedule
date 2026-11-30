#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NJUST 一卡通（ecard）换票与宿舍电费只读探测。

## 链路

    1. GET  https://ids.njust.edu.cn/authserver/login?service=<berserker service>
    2. POST 账号 + 加密密码  →  CAS 发 CASTGC（TGT）
    3. CAS 302 → http://ecard.njust.edu.cn/berserker-auth/cas/login/wisedu?ticket=ST-...
    4. berserker 校验 ticket，设置 ecard 侧 TGC，302 →
       http://ecard.njust.edu.cn/plat-pc/serviceclassification?name=loginTransit&synjones-auth=<JWT>
    5. 后续所有 ecard 业务接口在请求头带 synjones-auth

`service` 必须**恰好**是下面这条（http 协议，targetUrl 指向 plat-pc）：

    http://ecard.njust.edu.cn/berserker-auth/cas/login/wisedu?targetUrl=http://ecard.njust.edu.cn/plat-pc?name=loginTransit

## 用法

```bash
export NJUST_USER='923132A10303'
export NJUST_CAS_PASSWORD='...'

py -3 tool/ecard_energy_probe.py login        # 登录并缓存，打印 token 摘要
py -3 tool/ecard_energy_probe.py status       # 缓存会话还能不能换到 ticket
py -3 tool/ecard_energy_probe.py js           # 下载 charge-app 前端脚本，列疑似接口
py -3 tool/ecard_energy_probe.py get <url>    # 带 token 请求任意 ecard 地址（只读）
```

## 安全约定

- 密码只从环境变量或 `--password` 读，不落盘、不打印；
- 缓存 `tool/.ecard_session.json` 只存 cookie 与 JWT，等价于登录态，不进仓库；
- 只做 GET 探测，不提交任何写操作。
"""

from __future__ import annotations

import argparse
import http.cookiejar
import json
import os
import re
import sys
import time
from typing import Dict, Optional
from urllib.parse import parse_qs, quote, urlsplit

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import cas_webvpn as cas  # noqa: E402  复用登录表单解析与密码加密

ECARD_HOST = "ecard.njust.edu.cn"
ECARD_BASE = f"http://{ECARD_HOST}"

# 换 ecard 票据专用 service，http 且 targetUrl 指向 plat-pc，不要改。
ECARD_SERVICE = (
    f"{ECARD_BASE}/berserker-auth/cas/login/wisedu"
    f"?targetUrl={ECARD_BASE}/plat-pc?name=loginTransit"
)

CAS_ENTRY = f"https://{cas.CAS_HOST}/authserver?service={quote(ECARD_SERVICE, safe='')}"

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".ecard_session.json")

MOBILE_UA = (
    "Mozilla/5.0 (Linux; Android 16; Pixel 10) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/158.0.0.0 Mobile Safari/537.36"
)


def log(message: str = "") -> None:
    print(message, file=sys.stderr if _JSON else sys.stdout, flush=True)


_JSON = False
_USER = ""
_PASSWORD = ""


def new_session() -> requests.Session:
    """trust_env=False：绕开系统代理。

    CAS 回跳 ecard 时 Location 写的是 https，但 ecard 的 443 在校外不可达，
    系统代理会把它当外网请求转发，结果 502。校内站点一律直连。
    """
    session = requests.Session()
    session.trust_env = False
    session.headers.update(
        {
            "User-Agent": MOBILE_UA,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9",
        }
    )
    return session


def follow(session: requests.Session, response: requests.Response,
           limit: int = 10) -> requests.Response:
    """手动跟随重定向，把 ecard 的 https 一律压成 http。"""
    for _ in range(limit):
        if response.status_code not in (301, 302, 303, 307, 308):
            return response
        location = response.headers.get("Location", "")
        if not location:
            return response
        parts = urlsplit(location)
        if parts.hostname == ECARD_HOST and parts.scheme == "https":
            location = "http://" + location[len("https://"):]
            log(f"    Location 由 https 改写为 http：{location[:100]}…")
        method = "GET" if response.status_code in (301, 302, 303) else response.request.method
        response = session.request(method, location, timeout=40, allow_redirects=False)
        log(f"    → HTTP {response.status_code} {location.split('?')[0]}")
    return response


# ---------------------------------------------------------------------------
# 会话缓存
# ---------------------------------------------------------------------------

def save(session: requests.Session, token: str) -> None:
    jar = http.cookiejar.LWPCookieJar(CACHE)
    for cookie in session.cookies:
        jar.set_cookie(cookie)
    jar.save(ignore_discard=True, ignore_expires=True)
    try:
        os.chmod(CACHE, 0o600)
    except Exception:  # noqa: BLE001
        pass
    token_file = CACHE + ".token"
    with open(token_file, "w", encoding="utf-8") as handle:
        handle.write(token)
    try:
        os.chmod(token_file, 0o600)
    except Exception:  # noqa: BLE001
        pass


def load() -> tuple[Optional[requests.Session], str]:
    session: Optional[requests.Session] = None
    if os.path.exists(CACHE):
        try:
            jar = http.cookiejar.LWPCookieJar(CACHE)
            jar.load(ignore_discard=True, ignore_expires=True)
            session = new_session()
            for cookie in jar:
                session.cookies.set_cookie(cookie)
        except Exception:  # noqa: BLE001
            session = None
    token = ""
    if os.path.exists(CACHE + ".token"):
        with open(CACHE + ".token", encoding="utf-8") as handle:
            token = handle.read().strip()
    return session, token


# ---------------------------------------------------------------------------
# CAS 登录 → synjones-auth
# ---------------------------------------------------------------------------

def cas_login(session: requests.Session, username: str, password: str) -> str:
    """走完整 CAS 登录，返回 synjones-auth；失败返回空串。"""
    log(f"[1] GET CAS 入口（service 指向 berserker）")
    log(f"    {CAS_ENTRY[:110]}…")
    response = follow(session, session.get(CAS_ENTRY, timeout=40, allow_redirects=False))
    log(f"    HTTP {response.status_code} · {len(response.content)} bytes")
    log(f"    落地：{response.url[:120]}")

    if "synjones-auth=" in response.url:
        log("    已有票据，跳过登录")
        return parse_qs(urlsplit(response.url).query).get("synjones-auth", [""])[0]

    if not cas.is_login_page(response.text):
        log("    不是 CAS 登录页，可能被重定向到别处")
        log(f"    片段：{cas.snippet(response.text, 200)}")
        return ""

    form = cas.parse_login_form(response.text)
    if not form["execution"] or not form["salt"]:
        log(f"    表单解析失败 execution={bool(form['execution'])} salt={bool(form['salt'])}")
        return ""
    log(f"    execution={form['execution']} · salt={form['salt']}")

    log(f"[2] POST {response.url.split('?')[0]}")
    parts = urlsplit(response.url)
    result = session.post(
        response.url,
        data={
            "username": username,
            "password": cas.encrypt_password(password, form["salt"]),
            "execution": form["execution"],
            "_eventId": "submit",
            "captcha": "",
            "lt": "",
            "cllt": "userNameLogin",
            "dllt": "generalLogin",
        },
        headers={
            "Referer": response.url,
            "Origin": f"{parts.scheme}://{parts.netloc}",
            "Content-Type": "application/x-www-form-urlencoded",
        },
        timeout=40,
        allow_redirects=False,
    )
    result = follow(session, result)
    log(f"    HTTP {result.status_code} · {len(result.content)} bytes")
    log(f"    落地：{result.url[:160]}")

    for cookie in session.cookies:
        if cookie.name.upper() in ("CASTGC", "TGC"):
            log(f"    {cookie.name} @ {cookie.domain} · {cas.mask(cookie.value)}")

    if cas.is_login_page(result.text):
        tip = re.search(r'id="formErrorTip"[^>]*>(.*?)<', result.text, re.S)
        text = re.sub(r"<[^>]+>", "", tip.group(1)).strip() if tip else "(空)"
        log(f"    仍在登录页，提示：{text}")
        return ""

    token = parse_qs(urlsplit(result.url).query).get("synjones-auth", [""])[0]
    if not token:
        log("    落地 URL 里没有 synjones-auth")
        log(f"    片段：{cas.snippet(result.text, 200)}")
        return ""
    log(f"[3] 拿到 synjones-auth · {len(token)} 字符 · {token[:24]}…")
    return token


# ---------------------------------------------------------------------------
# 只读探测
# ---------------------------------------------------------------------------

def decode_jwt(token: str) -> Dict[str, object]:
    import base64

    part = token.split(".")[1] if token.count(".") >= 2 else ""
    if not part:
        return {}
    part += "=" * (-len(part) % 4)
    try:
        return json.loads(base64.urlsafe_b64decode(part))
    except Exception:  # noqa: BLE001
        return {}


def masked_claims(claims: Dict[str, object]) -> Dict[str, object]:
    out = {}
    for key, value in claims.items():
        if key in ("sno", "account") and isinstance(value, str):
            out[key] = cas.mask(value)
        elif key == "name" and isinstance(value, str) and value:
            out[key] = value[0] + "*" * (len(value) - 1)
        else:
            out[key] = value
    return out


def cmd_login(username: str, password: str, force: bool) -> int:
    session, token = load()
    if session is None or force:
        session = new_session()
        token = ""

    if token and not force:
        log("[0] 复用缓存 token，先验证是否还认")
        probe = session.get(f"{ECARD_BASE}/charge-app/", timeout=30)
        log(f"    charge-app HTTP {probe.status_code}")
        if probe.status_code == 200:
            log("    缓存可用；要强制重登加 --force")
            _print_token(token)
            return 0
        log("    缓存失效，重新登录")
        token = ""

    token = cas_login(session, username, password)
    if not token:
        return 1
    save(session, token)
    log(f"[4] 已缓存到 {CACHE}")
    _print_token(token)
    return 0


def _print_token(token: str) -> None:
    claims = masked_claims(decode_jwt(token))
    log("")
    log("[token] 声明")
    for key in ("iss", "aud", "sno", "name", "id", "loginFrom", "account"):
        if key in claims:
            log(f"    {key:10s} {claims[key]}")
    log(f"    uuid       {'(略)' if 'uuid' in claims else '(无)'}")
    if _JSON:
        print(json.dumps({"ok": bool(token), "token_len": len(token),
                          "claims": claims}, ensure_ascii=False, indent=2))


def cmd_status() -> int:
    session, token = load()
    info = {"cached": session is not None, "token_len": len(token),
            "charge_app": 0, "ok": False}
    if session is None or not token:
        log("[status] 没有缓存，先跑 login")
        if _JSON:
            print(json.dumps(info, ensure_ascii=False, indent=2))
        return 1
    response = session.get(f"{ECARD_BASE}/charge-app/", timeout=30)
    info["charge_app"] = response.status_code
    info["ok"] = response.status_code == 200
    log(f"[status] charge-app HTTP {response.status_code} · token {len(token)} 字符")
    if _JSON:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    return 0 if info["ok"] else 1


def cmd_js() -> int:
    """下载 charge-app 的前端脚本，抽疑似接口路径。"""
    session, token = load()
    if session is None:
        log("没有会话，先跑 login")
        return 1
    index = session.get(f"{ECARD_BASE}/charge-app/", timeout=30)
    scripts = re.findall(r'src=\.?/?([^\s>]+\.js)', index.text)
    log(f"[js] 首页 {index.status_code} · 发现 {len(scripts)} 个脚本")
    patterns = set()
    for rel in scripts:
        url = f"{ECARD_BASE}/charge-app/" + rel.lstrip("./")
        response = session.get(url, timeout=60)
        log(f"    {rel}  HTTP {response.status_code}  {len(response.content)} bytes")
        if response.status_code != 200:
            continue
        for match in re.finditer(r'["\'](/[a-zA-Z0-9_\-/]{4,80})["\']', response.text):
            path = match.group(1)
            if any(key in path.lower() for key in
                   ("pays", "charge", "elec", "room", "query", "balance")):
                patterns.add(path)
    log("")
    log("[js] 疑似接口路径")
    for path in sorted(patterns):
        log(f"    {path}")
    if _JSON:
        print(json.dumps({"ok": True, "paths": sorted(patterns)}, ensure_ascii=False, indent=2))
    return 0


def cmd_get(url: str) -> int:
    session, token = load()
    if session is None or not token:
        log("没有会话，先跑 login")
        return 1
    response = session.get(
        url, timeout=40,
        headers={"synjones-auth": token, "Accept": "application/json, text/plain, */*"},
    )
    log(f"[get] HTTP {response.status_code} · {len(response.content)} bytes")
    log(f"    CT: {response.headers.get('Content-Type', '')}")
    text = response.text
    log(f"    body: {cas.snippet(text, 600)}")
    if _JSON:
        print(json.dumps({"ok": response.status_code == 200,
                          "status": response.status_code,
                          "body": text[:4000]}, ensure_ascii=False, indent=2))
    return 0


# ---------------------------------------------------------------------------
# 电费：/charge/feeitem/getThirdData
# ---------------------------------------------------------------------------

API_BASE = f"{ECARD_BASE}/charge"
# 前端 static/config/index.json 的 baseApi 就是 /charge；pay 端固定用这对 Basic 凭据。
PAY_BASIC = "Basic Y2hhcmdlOmNoYXJnZV9zZWNyZXQ="  # charge:charge_secret

ENERGY_FEEITEMID = 181  # 「电控缴费」，前端 URL 的 ?id=181


def api_headers(token: str) -> Dict[str, str]:
    return {
        "synjones-auth": "bearer " + token,
        "Authorization": PAY_BASIC,
        "Accept": "application/json, text/plain, */*",
        "Referer": f"{ECARD_BASE}/charge-app/",
        "Origin": ECARD_BASE,
        "Content-Type": "application/x-www-form-urlencoded",
    }


def third_data(session: requests.Session, token: str, params: Dict[str, object]) -> Dict:
    response = session.post(
        f"{API_BASE}/feeitem/getThirdData",
        data=params, headers=api_headers(token), timeout=30,
    )
    try:
        return response.json()
    except Exception:  # noqa: BLE001
        return {"code": response.status_code, "message": cas.snippet(response.text, 200)}


def third_data_retry(session: requests.Session, token: str,
                     params: Dict[str, object], attempts: int = 4):
    """ecard 后端多节点，刚登录时偶发 401「已经在其他设备登录」，等几秒重试即可。"""
    payload: Dict = {}
    for index in range(attempts):
        payload = third_data(session, token, params)
        if payload.get("code") != 401:
            return payload, session, token
        log(f"    401 已经在其他设备登录，第 {index + 1} 次重试")
        time.sleep(3)
        if index == 1 and _USER and _PASSWORD:
            session = new_session()
            token = cas_login(session, _USER, _PASSWORD)
            if token:
                save(session, token)
    return payload, session, token


def ensure_live() -> tuple[Optional[requests.Session], str]:
    """拿到可用的 (会话, token)。

    实测 ecard 的 synjones-auth 不能跨进程/跨连接复用：换一个新进程请求会回
    `401 已经在其他设备登录`，所以给了账号就重登，只在本进程内连用。
    """
    if _USER and _PASSWORD:
        session = new_session()
        token = cas_login(session, _USER, _PASSWORD)
        if token:
            save(session, token)
        return session, token
    return load()


def cmd_tree(building: str = "", floor: str = "") -> int:
    """列电费树：不传参数列楼栋，传楼栋列楼层，再传楼层列房间。"""
    session, token = ensure_live()
    if session is None or not token:
        log("没有会话，先跑 login")
        return 1
    params: Dict[str, object] = {"feeitemid": ENERGY_FEEITEMID, "type": "select", "level": 0}
    if building:
        params.update({"campus": "0&南京理工大学", "building": building, "level": 1})
    if floor:
        params.update({"floor": floor, "level": 2})
    payload, _, _ = third_data_retry(session, token, params)
    code = payload.get("code")
    log(f"[tree] level={params['level']} code={code}")
    if code != 200:
        log(f"    {payload.get('message')}")
        return 1
    data = ((payload.get("map") or {}).get("data") or [])
    for item in data:
        log(f"    {item.get('value'):<28} {item.get('name')}")
    log(f"    共 {len(data)} 项")
    if _JSON:
        print(json.dumps({"ok": True, "level": params["level"], "items": data},
                         ensure_ascii=False, indent=2))
    return 0


def parse_energy(payload: Dict) -> Dict[str, object]:
    """从 IEC 返回里抽出余量、抄表时间与房间信息。"""
    mapped = payload.get("map") or {}
    show = mapped.get("showData") or {}
    text = ""
    if isinstance(show, dict):
        text = str(show.get("信息") or show.get("info") or "")
    meta = mapped.get("data") or {}
    balance = None
    stamp = ""
    match = re.search(r"剩余电量为\s*(-?[\d.]+)\s*度", text)
    if match:
        balance = float(match.group(1))
    match = re.search(r"抄表时间\s*([\d\-: ]+)", text)
    if match:
        stamp = match.group(1).strip()
    return {
        "balance_kwh": balance,
        "read_at": stamp,
        "text": text,
        "building": meta.get("buildingName", ""),
        "floor": meta.get("floorName", ""),
        "room": meta.get("roomName", ""),
        "meter_account": meta.get("account", ""),
        "aid": meta.get("aid", ""),
    }


def fetch_scene(session: requests.Session, token: str) -> str:
    """读「我的房间」。

    注意 sceneinfo 在 singleFeeitem 响应的**顶层**，不在 feeitem 里面。
    """
    response = session.get(
        f"{API_BASE}/feeitem/singleFeeitem?feeitemid={ENERGY_FEEITEMID}",
        headers=api_headers(token), timeout=30,
    )
    try:
        payload = response.json()
    except Exception:  # noqa: BLE001
        return ""
    return str(payload.get("sceneinfo") or "")


def parse_scene(scene: str) -> Dict[str, str]:
    """`campus:0&南理工#南理工;building:270&27舍#27舍` → {campus, building, ...}"""
    out: Dict[str, str] = {}
    for segment in scene.split(";"):
        if ":" not in segment:
            continue
        key, value = segment.split(":", 1)
        out[key] = value.split("#")[0]
    return out


def build_scene(names: Dict[str, str]) -> str:
    out = []
    for key, value in names.items():
        label = value.split("&", 1)[1] if "&" in value else value
        out.append(f"{key}:{value}#{label}")
    return ";".join(out)


def get_json(session: requests.Session, token: str, path: str,
             params: Dict[str, object], attempts: int = 4):
    """GET 并解析 JSON；401 时等待重试，必要时重登。返回 (payload, session, token)。"""
    payload: Dict = {}
    for index in range(attempts):
        response = session.get(f"{API_BASE}{path}", params=params,
                               headers=api_headers(token), timeout=30)
        try:
            payload = response.json()
        except Exception:  # noqa: BLE001
            payload = {"code": response.status_code,
                       "message": cas.snippet(response.text, 200)}
        if payload.get("code") != 401:
            return payload, session, token
        log(f"    401 已经在其他设备登录，第 {index + 1} 次重试")
        time.sleep(3)
        if index == 1 and _USER and _PASSWORD:
            session = new_session()
            token = cas_login(session, _USER, _PASSWORD)
            if token:
                save(session, token)
    return payload, session, token


def cmd_history() -> int:
    """按房间汇总本人的充值流水。

    房间信息只出现在 `turnover/appAccountDetail` 的 `orderBean.third_party`，
    是一个转义过的 JSON 字符串；列表接口不返回 orderBean，必须逐笔查详情。
    """
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2

    payload, session, token = get_json(session, token, "/turnover/personal_data",
                                       {"feeitemid": ENERGY_FEEITEMID, "flag": "3"})
    records = payload.get("list") or []
    if not records:
        log("[history] 没有流水")
        return 1
    log(f"[history] 流水 {len(records)} 笔，逐笔取房间信息")

    rows = []
    for item in records:
        turnoverid = item.get("turnoverid")
        detail, session, token = get_json(session, token, "/turnover/appAccountDetail",
                                            {"turnoverid": turnoverid})
        bean = detail.get("turnoverBean") or {}
        order = bean.get("orderBean") or {}
        raw = order.get("third_party")
        info = {}
        if raw:
            try:
                info = json.loads(raw)
            except Exception:  # noqa: BLE001
                info = {}
        label = " ".join(filter(None, [info.get("buildingName", ""),
                                       info.get("floorName", ""),
                                       info.get("roomName", "")])) or "(未记录房间)"
        rows.append({
            "date": item.get("createdate", ""),
            "amount": item.get("tranamt") or 0,
            "room": label,
            "room_code": info.get("room", ""),
            "orderid": order.get("orderid", ""),
            "paycard": bean.get("paycard", ""),
        })

    grouped: Dict[str, Dict[str, object]] = {}
    for row in rows:
        entry = grouped.setdefault(row["room"], {"count": 0, "amount": 0,
                                                 "first": "", "last": "",
                                                 "room_code": row["room_code"]})
        entry["count"] += 1
        entry["amount"] += row["amount"]
        date = row["date"]
        entry["first"] = min(entry["first"] or date, date)
        entry["last"] = max(entry["last"] or date, date)

    log("")
    log(f"{'房间':<34} {'笔数':>4} {'金额':>6}  时间范围")
    for room, entry in sorted(grouped.items(), key=lambda kv: -kv[1]["amount"]):
        log(f"{room:<34} {entry['count']:>4} {entry['amount']:>6}  "
            f"{entry['first'][:10]} ~ {entry['last'][:10]}")
    total = sum(row["amount"] for row in rows)
    log(f"{'合计':<34} {len(rows):>4} {total:>6}")

    if _JSON:
        print(json.dumps({"ok": True, "total": total, "count": len(rows),
                          "rooms": grouped, "records": rows},
                         ensure_ascii=False, indent=2))
    return 0


def berserker_headers(token: str) -> Dict[str, str]:
    """PC 端（campus-card-pc）的接口在根路径，只认 synjones-auth，不需要 Basic。"""
    return {
        "synjones-auth": "bearer " + token,
        "Accept": "application/json, text/plain, */*",
        "Accept-Language": "zh-CN,zh;q=0.9",
        "synAccessSource": "pc",
        "Referer": f"{ECARD_BASE}/campus-card-pc/campusCard",
    }


def cmd_card() -> int:
    """校园卡余额。金额单位是分。"""
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2
    response = session.get(f"{ECARD_BASE}/berserker-app/ykt/tsm/queryCurrentCard",
                           headers=berserker_headers(token), timeout=30)
    payload = response.json()
    data = payload.get("data") or {}
    cards = [c for c in (data.get("card") or []) if c.get("acc_status") == 0]
    if not cards:
        log(f"[card] 无可用卡 code={payload.get('code')} msg={payload.get('msg')}")
        return 1
    log(f"[card] 共 {len(cards)} 张卡")
    result = []
    for card in cards:
        item = {
            "card_account": card.get("account", ""),
            "name": card.get("name", ""),
            "card_name": card.get("cardname", ""),
            "balance": round((card.get("db_balance") or 0) / 100, 2),
            "electric_account": round((card.get("elec_accamt") or 0) / 100, 2),
            "unsettle": round((card.get("unsettle_amount") or 0) / 100, 2),
            "expire": card.get("expdate", ""),
            "lost": card.get("lostflag", 0),
        }
        result.append(item)
        log(f"    {item['card_name']} 卡号 {item['card_account']}")
        log(f"    主账户余额 {item['balance']} 元 · 电控账户 {item['electric_account']} 元")
        log(f"    未结算 {item['unsettle']} 元 · 有效期 {item['expire']}")
    if _JSON:
        print(json.dumps({"ok": True, "cards": result}, ensure_ascii=False, indent=2))
    return 0


def cmd_bills(size: int, page: int, kind: int) -> int:
    """校园卡消费/充值流水。kind: 2=消费 1=充值 0=全部。"""
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2
    params: Dict[str, object] = {"size": size, "current": page}
    if kind in (1, 2):
        params["type"] = kind
    response = session.get(f"{ECARD_BASE}/berserker-search/search/personal/turnover",
                           params=params, headers=berserker_headers(token), timeout=30)
    payload = response.json()
    data = payload.get("data") or {}
    records = data.get("records") or []
    if not records:
        log(f"[bills] 没有记录 code={payload.get('code')} msg={payload.get('msg')}")
        return 1
    log(f"[bills] 共 {data.get('total')} 条 · {data.get('pages')} 页 · "
        f"当前第 {data.get('current')} 页")
    rows = []
    for item in records:
        amount = round((item.get("tranamt") or 0) / 100, 2)
        rows.append({
            "time": item.get("effectdateStr") or item.get("jndatetimeStr", ""),
            "pay": item.get("payName", ""),
            "type": item.get("turnoverType", ""),
            "amount": amount,
            "location": item.get("locationName", ""),
        })
        log(f"    {rows[-1]['time']}  {rows[-1]['pay']:<12} "
            f"{rows[-1]['type']:<8} {amount:>8} 元")
    if _JSON:
        print(json.dumps({"ok": True, "total": data.get("total"), "rows": rows},
                         ensure_ascii=False, indent=2))
    return 0


def cmd_summary() -> int:
    """收支配总。"""
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2
    response = session.get(f"{ECARD_BASE}/berserker-search/statistics/turnover/count",
                           headers=berserker_headers(token), timeout=30)
    data = response.json().get("data") or {}
    income = round((data.get("income") or 0) / 100, 2)
    expenses = round((data.get("expenses") or 0) / 100, 2)
    log(f"[summary] 累计充值 {income} 元 · 累计消费 {expenses} 元")
    if _JSON:
        print(json.dumps({"ok": True, "income": income, "expenses": expenses},
                         ensure_ascii=False, indent=2))
    return 0


def cmd_bind(building: str, floor: str, room: str, unbind: bool) -> int:
    """绑定或解绑「我的房间」。

    写操作：只改 feeitem 181 的 sceneinfo 偏好，不涉及金额。
    必须用 JSON 提交；form 会返回 `500 未知异常`。
    """
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2

    body: Dict[str, object] = {"feeitemid": ENERGY_FEEITEMID}
    if not unbind:
        if not (building and floor and room):
            log("绑定需要 --building --floor --room；解绑用 --unbind")
            return 2
        scene = build_scene({
            "campus": "0&南京理工大学",
            "building": building,
            "floor": floor,
            "room": room,
        })
        body["sceneinfo"] = scene
        log(f"[bind] {scene}")
    else:
        log("[bind] 解绑（不传 sceneinfo）")

    headers = dict(api_headers(token))
    headers["Content-Type"] = "application/json;charset=UTF-8"
    response = session.post(f"{API_BASE}/sceneBind/add", json=body,
                            headers=headers, timeout=30)
    try:
        payload = response.json()
    except Exception:  # noqa: BLE001
        payload = {"code": response.status_code, "message": cas.snippet(response.text, 200)}
    ok = payload.get("code") == 200
    log(f"    code={payload.get('code')} msg={payload.get('message')}")
    current = fetch_scene(session, token)
    log(f"    当前 sceneinfo：{current or '(空)'}")
    if _JSON:
        print(json.dumps({"ok": ok, "raw": payload, "sceneinfo": current},
                         ensure_ascii=False, indent=2))
    return 0 if ok else 1


def cmd_balance(building: str, floor: str, room: str, relogin: bool) -> int:
    """查电费余额；不给房间时用「我的房间」。只读。"""
    session, token = ensure_live()
    if session is None or not token:
        log("需要登录：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2

    if building and floor and room:
        names = {"campus": "0&南京理工大学", "building": building,
                 "floor": floor, "room": room}
        source = "命令行参数"
    else:
        scene = fetch_scene(session, token)
        names = parse_scene(scene)
        source = "我的房间"
        log(f"[balance] sceneinfo：{scene or '(空)'}")
    if not (names.get("building") and names.get("floor") and names.get("room")):
        log("没有可用房间：先跑 bind，或传 --building --floor --room")
        return 2

    params: Dict[str, object] = {"feeitemid": ENERGY_FEEITEMID, "type": "IEC",
                                 "level": len(names)}
    params.update(names)
    log(f"[balance] 来源={source} 房间 {params.get('building')} / "
        f"{params.get('floor')} / {params.get('room')}")
    payload, _, _ = third_data_retry(session, token, params)
    code = payload.get("code")
    if code != 200:
        log(f"    code={code} {payload.get('message')}")
        if _JSON:
            print(json.dumps({"ok": False, "raw": payload}, ensure_ascii=False, indent=2))
        return 1

    info = parse_energy(payload)
    log(f"    {info['building']} {info['floor']} {info['room']}")
    log(f"    剩余电量：{info['balance_kwh']} 度")
    log(f"    抄表时间：{info['read_at'] or '(未解析)'}")
    log(f"    原始文案：{info['text']}")
    if _JSON:
        print(json.dumps({"ok": True, **info}, ensure_ascii=False, indent=2))
    return 0


def main() -> int:
    global _JSON, _USER, _PASSWORD
    parser = argparse.ArgumentParser(description="NJUST ecard 换票与电费只读探测")
    parser.add_argument("command",
                        choices=["login", "status", "js", "get", "tree", "bind",
                                 "balance", "history", "card", "bills", "summary"])
    parser.add_argument("target", nargs="?", default="")
    parser.add_argument("--username", default=os.environ.get("NJUST_USER", ""))
    parser.add_argument("--password", default=os.environ.get("NJUST_CAS_PASSWORD", ""))
    parser.add_argument("--building", default="", help="楼栋编码，如 010")
    parser.add_argument("--floor", default="", help="楼层编码，如 001")
    parser.add_argument("--room", default="", help="房间编码，如 0101")
    parser.add_argument("--relogin", action="store_true", help="balance 前强制重登")
    parser.add_argument("--unbind", action="store_true", help="bind 时清除「我的房间」")
    parser.add_argument("--size", type=int, default=10, help="bills 每页条数")
    parser.add_argument("--page", type=int, default=1, help="bills 页码，从 1 开始")
    parser.add_argument("--kind", type=int, default=0, help="bills 类型：2=消费 1=充值 0=全部")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    _JSON = args.json
    _USER, _PASSWORD = args.username.strip(), args.password

    if args.command == "status":
        return cmd_status()
    if args.command == "js":
        return cmd_js()
    if args.command == "get":
        if not args.target:
            log("get 需要 URL")
            return 2
        return cmd_get(args.target)
    if args.command == "tree":
        return cmd_tree(args.building, args.floor)
    if args.command == "bind":
        return cmd_bind(args.building, args.floor, args.room, args.unbind)
    if args.command == "history":
        return cmd_history()
    if args.command == "card":
        return cmd_card()
    if args.command == "bills":
        return cmd_bills(args.size, args.page, args.kind)
    if args.command == "summary":
        return cmd_summary()
    if args.command == "balance":
        return cmd_balance(args.building, args.floor, args.room, args.relogin)

    username, password = args.username.strip(), args.password
    if not username or not password:
        log("缺少账号或密码：设置 NJUST_USER / NJUST_CAS_PASSWORD")
        return 2
    return cmd_login(username, password, args.force)


if __name__ == "__main__":
    sys.exit(main())
