#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NJUST CAS → WebVPN 换票工具（固化版）。

把「学号密码登录 CAS → 拿 TGT → 换 service 票 → 建立 WebVPN 会话 → 抓校内页面」
整条链路做成 CLI，后续抓任何校内地址（图书馆研讨室、教务、ehall…）直接调，
不用再在浏览器里手工点。

## 为什么需要

校外访问 `https://webvpn.njust.edu.cn/<scheme>/<hex>/...` 时，WebVPN 会先把请求
弹到 IDS（CAS）登录页：

    http://ids.njust.edu.cn/authserver/login?service=https%3A%2F%2Fwebvpn.njust.edu.cn%2Flogin%3Fcas_login%3Dtrue

登录成功后 CAS 带着 `ticket=ST-...` 回跳 `https://webvpn.njust.edu.cn/login?cas_login=true`，
WebVPN 才建立代理会话（cookie `wengine_vpn_ticketwebvpn_njust_edu_cn`）。之后所有
校内地址都要走 WebVPN 包装前缀。

## Sangfor / 网瑞达地址编码

    密文 = AES-128-CFB(key = IV = 16 字节 ASCII 口令, 明文 = 主机名)
    路径段 = hex(口令) || hex(密文)

老口令 `wrdvpnisthebest!`（南京理工仍在用）；`/http/` 与 `/https/` 对应目标协议。
本工具会自动把任意 URL 转成包装地址，不用手抄 hex。

## 用法

```bash
export NJUST_USER='922110800724'
export NJUST_CAS_PASSWORD='…'

py -3 tool/cas_webvpn.py selftest                    # 离线自检，不需要账号
py -3 tool/cas_webvpn.py login                       # 登录并缓存会话
py -3 tool/cas_webvpn.py status                      # 缓存会话还有效吗
py -3 tool/cas_webvpn.py get  http://202.119.83.29/xabseat/Main.aspx?re=1 --out page.html
py -3 tool/cas_webvpn.py ticket https://webvpn.njust.edu.cn/login?cas_login=true
py -3 tool/cas_webvpn.py probe http://202.119.83.29/xabseat/Main.aspx?re=1
py -3 tool/cas_webvpn.py get '<url>' --json          # stdout 只出 JSON，日志走 stderr
```

`get` 会把响应体写进 `--out`（默认打印前 400 字符）；遇到会话过期会自动重登一次。
脚本路径无关：从任意工作目录调用都能找到缓存与依赖（`tool/xabseat.py` 通过
`import cas_webvpn` 复用它）。

## 安全约定

- 密码只从环境变量或 `--password` 读，**不落盘、不打印明文**；
- 缓存文件 `tool/.cas_session.json` 只存 cookie（等价于登录态，别提交进仓库）；
- 本工具只用测试账号跑只读页面，不做任何写操作。

参考实现：`tool/webvpn_login_test.py`（IDS 登录细节）、
`tool/webvpn_schedule_test.py`（Sangfor 编码）、`lib/services/webvpn_service.dart`。
"""

from __future__ import annotations

import argparse
import base64
import http.cookiejar
import json
import os
import random
import re
import sys
import time
from typing import Dict, Optional
from urllib.parse import quote, urlsplit

import requests

if hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    except Exception:  # noqa: BLE001
        pass

WEBVPN_BASE = "https://webvpn.njust.edu.cn"
WEBVPN_HOST = "webvpn.njust.edu.cn"
CAS_HOST = "ids.njust.edu.cn"

# WebVPN 建立会话用的 CAS service：实测就是这个地址，别改。
CAS_SERVICE = f"{WEBVPN_BASE}/login?cas_login=true"
CAS_LOGIN_URL = f"https://{CAS_HOST}/authserver/login?service={quote(CAS_SERVICE, safe='')}"

# Sangfor 老口令：AES-128-CFB 的 key 与 IV 都是它。
SANGFOR_KEY = b"wrdvpnisthebest!"
PADDING_ALPHABET = "ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678"

SESSION_CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".cas_session.json")

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"
)


def log(message: str = "") -> None:
    """--json 模式下日志走 stderr，保证 stdout 只有机器可读的结果。"""
    print(message, file=sys.stderr if _JSON_MODE else sys.stdout, flush=True)


_JSON_MODE = False


def mask(value: str) -> str:
    if not value:
        return "(空)"
    if len(value) <= 4:
        return "*" * len(value)
    return value[:2] + "*" * (len(value) - 4) + value[-2:]


def page_title(text: str) -> str:
    match = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    return re.sub(r"\s+", " ", match.group(1)).strip() if match else "(无 title)"


def is_login_page(text: str) -> bool:
    """IDS 登录页的稳定特征：密码加密盐 + CAS execution。"""
    return "pwdEncryptSalt" in text and "execution" in text


def snippet(text: str, limit: int = 400) -> str:
    return re.sub(r"\s+", " ", text).strip()[:limit]


# ---------------------------------------------------------------------------
# Sangfor 地址编码
# ---------------------------------------------------------------------------

def sangfor_encode_host(host: str) -> str:
    """AES-128-CFB 加密主机名，前缀拼上口令 hex（告诉服务端用的哪把钥匙）。"""
    from Crypto.Cipher import AES

    cipher = AES.new(SANGFOR_KEY, AES.MODE_CFB, iv=SANGFOR_KEY, segment_size=128)
    return (SANGFOR_KEY + cipher.encrypt(host.encode("utf-8"))).hex()


def sangfor_decode_host(encoded: str) -> str:
    """反向解码，只用于自检：hex(口令 || 密文) → 主机名。"""
    from Crypto.Cipher import AES

    raw = bytes.fromhex(encoded)
    cipher = AES.new(SANGFOR_KEY, AES.MODE_CFB, iv=SANGFOR_KEY, segment_size=128)
    return cipher.decrypt(raw[len(SANGFOR_KEY):]).decode("utf-8", errors="replace")


def wrap_url(url: str) -> str:
    """把任意校内 URL 转成 WebVPN 包装地址；已经是包装地址则原样返回。"""
    if url.startswith(WEBVPN_BASE):
        return url
    parts = urlsplit(url)
    if not parts.hostname:
        raise ValueError(f"无法解析主机：{url}")
    segment = "/https/" if parts.scheme == "https" else "/http/"
    suffix = parts.path or "/"
    if parts.query:
        suffix = f"{suffix}?{parts.query}"
    return f"{WEBVPN_BASE}{segment}{sangfor_encode_host(parts.hostname)}{suffix}"


# ---------------------------------------------------------------------------
# CAS 登录
# ---------------------------------------------------------------------------

def random_padding(length: int) -> str:
    return "".join(random.choice(PADDING_ALPHABET) for _ in range(length))


def encrypt_password(password: str, salt: str) -> str:
    """对应 App 的 _encryptIdsPassword：AES-CBC，key=salt，IV=随机 16 串，明文=64 随机串+密码。"""
    key = salt.encode("utf-8")
    if len(key) != 16:
        raise ValueError(f"pwdEncryptSalt 不是 16 字节：{len(key)}")
    iv = random_padding(16).encode("utf-8")
    plaintext = (random_padding(64) + password).encode("utf-8")

    from Crypto.Cipher import AES
    from Crypto.Util.Padding import pad

    return base64.b64encode(
        AES.new(key, AES.MODE_CBC, iv).encrypt(pad(plaintext, 16))
    ).decode("ascii")


def parse_login_form(html: str) -> Dict[str, str]:
    execution = re.search(r'name="execution"\s+value="([^"]*)"', html)
    if execution is None:
        execution = re.search(r'value="([^"]*)"\s+name="execution"', html)
    salt = re.search(r'id="pwdEncryptSalt"[^>]*value="([^"]*)"', html)
    if salt is None:
        salt = re.search(r'value="([^"]*)"[^>]*id="pwdEncryptSalt"', html)
    return {
        "execution": (execution.group(1) if execution else "").strip(),
        "salt": (salt.group(1) if salt else "").strip(),
    }


def new_session() -> requests.Session:
    session = requests.Session()
    session.headers.update(
        {
            "User-Agent": UA,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9",
        }
    )
    return session


def save_session(session: requests.Session) -> None:
    """用 LWPCookieJar 存 cookie，而不是 JSON 字典。

    JSON 字典是 name→value，**丢掉 domain 与 path**：同一个 cookie 名在
    `.webvpn.njust.edu.cn` 与 `webvpn.njust.edu.cn` 各有一份时会被合并成一条，
    重建会话后 cookie 被发到错误的域，WebVPN 认不出登录态，表现为门户 30 次重定向循环。
    """
    try:
        jar = http.cookiejar.LWPCookieJar(SESSION_CACHE)
        for cookie in session.cookies:
            jar.set_cookie(cookie)
        jar.save(ignore_discard=True, ignore_expires=True)
        try:
            os.chmod(SESSION_CACHE, 0o600)
        except Exception:  # noqa: BLE001
            pass
    except Exception as error:  # noqa: BLE001
        log(f"    ⚠ 会话缓存写入失败：{error!r}")


def load_session() -> Optional[requests.Session]:
    if not os.path.exists(SESSION_CACHE):
        return None
    try:
        jar = http.cookiejar.LWPCookieJar(SESSION_CACHE)
        jar.load(ignore_discard=True, ignore_expires=True)
        session = new_session()
        for cookie in jar:
            session.cookies.set_cookie(cookie)
        return session
    except Exception:
        # 旧版 JSON 缓存无法保留 domain，直接丢掉落盘文件，让下次 login 重建。
        try:
            os.remove(SESSION_CACHE)
        except Exception:  # noqa: BLE001
            pass
        return None


def cas_login(session: requests.Session, username: str, password: str) -> bool:
    """走一遍 CAS 登录：GET 登录页 → POST 账号密码 → 回跳 WebVPN。

    成功时 session 里会留下 `CASTGC`（TGT）与 WebVPN 的 wengine 票据。
    """
    log(f"[CAS] GET 登录页 {CAS_LOGIN_URL}")
    response = session.get(CAS_LOGIN_URL, timeout=40, allow_redirects=True)
    log(f"    HTTP {response.status_code} · {len(response.content)} bytes · "
        f"<title>：{page_title(response.text)}")
    log(f"    落地 URL：{response.url}")

    if not is_login_page(response.text):
        already = WEBVPN_HOST in response.url or "wengine" in ",".join(
            cookie.name for cookie in session.cookies
        )
        log(f"    不是登录页（已有会话？{already}）")
        return already

    form = parse_login_form(response.text)
    if not form["execution"] or not form["salt"]:
        log(f"    ✗ 表单解析失败：execution={bool(form['execution'])} "
            f"salt={bool(form['salt'])}")
        return False
    log(f"    execution={form['execution']} · salt={form['salt']}")

    fields = {
        "username": username,
        "password": encrypt_password(password, form["salt"]),
        "execution": form["execution"],
        "_eventId": "submit",
        "captcha": "",
        "lt": "",
        "cllt": "userNameLogin",
        "dllt": "generalLogin",
    }
    parts = urlsplit(response.url)
    log(f"[CAS] POST {response.url.split('?')[0]}")
    result = session.post(
        response.url,
        data=fields,
        headers={
            "Referer": response.url,
            "Origin": f"{parts.scheme}://{parts.netloc}",
            "Content-Type": "application/x-www-form-urlencoded",
        },
        timeout=40,
        allow_redirects=True,
    )
    log(f"    HTTP {result.status_code} · {len(result.content)} bytes · "
        f"<title>：{page_title(result.text)}")
    log(f"    落地 URL：{result.url}")

    castgc = [cookie for cookie in session.cookies if cookie.name.upper() == "CASTGC"]
    if castgc:
        log(f"    ✓ 拿到 TGT(CASTGC)：{mask(castgc[0].value)}")
    if is_login_page(result.text):
        tip = re.search(r'id="formErrorTip"[^>]*>(.*?)<', result.text, re.S)
        log(f"    ✗ 仍是登录页，提示：「{re.sub(r'<[^>]+>', '', tip.group(1)).strip() if tip else '(空)'}」")
        return False
    ok = WEBVPN_HOST in result.url or bool(castgc)
    log(f"    {'✓ 登录成功' if ok else '✗ 登录结果未知'}")
    return ok


def service_ticket(session: requests.Session, service: str) -> Optional[str]:
    """带 TGT 访问 CAS 入口，不跟随跳转，从 Location 里取一次性 ticket。"""
    url = f"https://{CAS_HOST}/authserver/login?service={quote(service, safe='')}"
    response = session.get(url, timeout=40, allow_redirects=False)
    location = response.headers.get("Location", "")
    match = re.search(r"[?&]ticket=([^&]+)", location)
    log(f"[TICKET] {response.status_code} → {location.split('?')[0] or '(无 Location)'}")
    if match:
        log(f"    ✓ ticket={mask(match.group(1))}")
        return match.group(1)
    log("    ✗ 没拿到 ticket（TGT 可能失效，先跑 login）")
    return None


def ensure_session(username: str, password: str, force: bool = False) -> requests.Session:
    session = None if force else load_session()
    if session is not None:
        log("[SESSION] 复用缓存会话")
        if not force:
            probe = session.get(
                wrap_url(CAS_SERVICE), timeout=40, allow_redirects=True
            )
            if not is_login_page(probe.text):
                log("    缓存仍有效")
                return session
            log("    缓存已过期，重新登录")
    session = session or new_session()
    if not cas_login(session, username, password):
        raise SystemExit("CAS 登录失败")
    save_session(session)
    return session


def fetch(session: requests.Session, url: str, retry: bool = True) -> requests.Response:
    target = wrap_url(url)
    response = session.get(target, timeout=60, allow_redirects=True)
    if retry and is_login_page(response.text):
        log("    ⚠ 命中登录页，会话过期 → 重新登录后重试一次")
        raise SessionExpired(target)
    return response


class SessionExpired(Exception):
    """抓页面时撞到登录页，调用方负责重登后重试。"""


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def _selftest() -> int:
    """离线自检：不需要账号，验证 Sangfor 编解码与包装地址是否正确。"""
    samples = ["202.119.83.29", "webvpn.njust.edu.cn", "bkjw.njust.edu.cn"]
    results = []
    ok = True
    for host in samples:
        encoded = sangfor_encode_host(host)
        decoded = sangfor_decode_host(encoded)
        wrapped = wrap_url(f"http://{host}/path?a=1")
        passed = decoded == host
        ok = ok and passed
        results.append(
            {
                "host": host,
                "encoded": encoded,
                "decoded": decoded,
                "roundtrip": passed,
                "wrapped": wrapped,
            }
        )
        if not _JSON_MODE:
            log(f"    {host:<22} → {encoded}")
            log(f"    {'✓' if passed else '✗'} 往返 {decoded} · {wrapped}")
    if _JSON_MODE:
        print(json.dumps({"ok": ok, "samples": results}, ensure_ascii=False, indent=2))
    log(f"\n[自检] {'通过' if ok else '失败'}（{len(samples)} 个样本）")
    return 0 if ok else 1


def _status(username: str, password: str) -> int:
    """检查缓存会话是否还能用；不能用时提示重新 login。"""
    session = load_session()
    cached = session is not None
    info = {
        "ok": False,
        "session_cached": cached,
        "webvpn_reachable": False,
        "signed_in": False,
        "cookies": [],
        "title": "",
        "advice": "",
    }
    if session is None:
        info["advice"] = "没有缓存会话，先跑 login"
        if _JSON_MODE:
            print(json.dumps(info, ensure_ascii=False, indent=2))
        else:
            log(f"    ✗ {info['advice']}")
        return 1

    try:
        response = session.get(f"{WEBVPN_BASE}/", timeout=40, allow_redirects=True)
    except requests.exceptions.TooManyRedirects:
        # 票据失效时门户会在 /login 与 /https/… 之间来回跳，requests 到 30 次就抛。
        info["advice"] = "会话已失效（门户重定向循环），跑 login 重登"
        if _JSON_MODE:
            print(json.dumps(info, ensure_ascii=False, indent=2))
        else:
            log(f"    ✗ {info['advice']}")
        return 1
    except Exception as error:  # noqa: BLE001
        info["advice"] = f"WebVPN 不可达：{error!r}"
        if _JSON_MODE:
            print(json.dumps(info, ensure_ascii=False, indent=2))
        else:
            log(f"    ✗ {info['advice']}")
        return 1

    info["webvpn_reachable"] = response.status_code == 200
    info["title"] = page_title(response.text)
    info["cookies"] = sorted(cookie.name for cookie in session.cookies)
    signed_in = any(
        cookie.name.startswith("wengine_vpn_ticket") for cookie in session.cookies
    )
    info["signed_in"] = signed_in
    info["ok"] = info["webvpn_reachable"] and signed_in
    if not signed_in:
        info["advice"] = "WebVPN 票据缺失或已过期，跑 login 重登"
    elif not info["webvpn_reachable"]:
        info["advice"] = "票据在但门户打不开，检查网络"
    else:
        info["advice"] = "会话可用"

    if _JSON_MODE:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    else:
        log(f"    缓存会话：{'有' if cached else '无'}")
        log(f"    WebVPN 门户：{info['title']}（HTTP {response.status_code}）")
        log(f"    已登录：{'是' if signed_in else '否'}")
        log(f"    cookie：{', '.join(info['cookies']) or '(空)'}")
        log(f"    结论：{info['advice']}")
    return 0 if info["ok"] else 1


def main() -> int:
    global _JSON_MODE
    parser = argparse.ArgumentParser(description="NJUST CAS → WebVPN 换票工具")
    parser.add_argument(
        "command",
        choices=["login", "status", "ticket", "get", "probe", "selftest"],
        help="login=登录并缓存；status=查会话是否有效；ticket=换 service 票；"
        "get=抓页面；probe=打印跳转链；selftest=离线自检（不需要账号）",
    )
    parser.add_argument("target", nargs="?", default="", help="service 或 URL")
    parser.add_argument("--username", default=os.environ.get("NJUST_USER", ""))
    parser.add_argument(
        "--password",
        default=os.environ.get("NJUST_CAS_PASSWORD", ""),
        help="CAS 密码；建议用环境变量 NJUST_CAS_PASSWORD",
    )
    parser.add_argument("--out", default="", help="get 时把响应体写到这个文件")
    parser.add_argument("--force", action="store_true", help="忽略缓存会话，强制重新登录")
    parser.add_argument(
        "--json", action="store_true", help="只往 stdout 输出 JSON，过程日志走 stderr"
    )
    args = parser.parse_args()
    _JSON_MODE = args.json

    if args.command == "selftest":
        return _selftest()

    username, password = args.username.strip(), args.password
    if not username or not password:
        log("缺少账号或密码：设置 NJUST_USER / NJUST_CAS_PASSWORD，或用 --username/--password")
        return 2

    if args.command == "status":
        return _status(username, password)

    log(f"[0] 账号 {mask(username)} · 密码 {mask(password)}（不回显明文）")

    if args.command == "login":
        session = ensure_session(username, password, force=args.force)
        log("")
        log("[1] 会话 cookie")
        for cookie in sorted(session.cookies, key=lambda item: item.name):
            log(f"    {cookie.name} @ {cookie.domain}  len={len(cookie.value or '')}")
        log("")
        log("[2] 自检：访问 WebVPN 门户")
        probe = session.get(f"{WEBVPN_BASE}/", timeout=40, allow_redirects=True)
        log(f"    HTTP {probe.status_code} · <title>：{page_title(probe.text)}")
        return 0

    session = ensure_session(username, password, force=args.force)

    if args.command == "ticket":
        if not args.target:
            log("ticket 需要传 service 地址")
            return 2
        return 0 if service_ticket(session, args.target) else 1

    if args.command == "probe":
        if not args.target:
            log("probe 需要传目标 URL")
            return 2
        target = wrap_url(args.target)
        log(f"[1] 包装地址：{target}")
        response = session.get(target, timeout=60, allow_redirects=False)
        hops = 1
        while response.status_code in (301, 302, 303, 307, 308) and hops < 10:
            location = response.headers.get("Location", "")
            log(f"    {hops}. {response.status_code} → {location}")
            if not location:
                break
            response = session.get(location, timeout=60, allow_redirects=False)
            hops += 1
        log(f"    最终 HTTP {response.status_code} · {len(response.content)} bytes · "
            f"<title>：{page_title(response.text)}")
        return 0

    # get
    if not args.target:
        log("get 需要传目标 URL")
        return 2
    try:
        response = fetch(session, args.target)
    except SessionExpired:
        session = ensure_session(username, password, force=True)
        response = fetch(session, args.target, retry=False)
    log(f"[GET] {response.url}")
    log(f"    HTTP {response.status_code} · {len(response.content)} bytes · "
        f"<title>：{page_title(response.text)}")
    log(f"    仍是登录页：{is_login_page(response.text)}")
    out_path = ""
    if args.out:
        out_dir = os.path.dirname(os.path.abspath(args.out))
        os.makedirs(out_dir, exist_ok=True)
        mode = "wb" if isinstance(response.content, bytes) else "w"
        with open(args.out, mode) as handle:
            handle.write(response.content if mode == "wb" else response.text)
        out_path = os.path.abspath(args.out)
        log(f"    已写入：{out_path}")
    else:
        log(f"    片段：{snippet(response.text)}")

    if _JSON_MODE:
        print(
            json.dumps(
                {
                    "ok": response.status_code == 200 and not is_login_page(response.text),
                    "url": response.url,
                    "status": response.status_code,
                    "bytes": len(response.content),
                    "title": page_title(response.text),
                    "login_page": is_login_page(response.text),
                    "out": out_path,
                },
                ensure_ascii=False,
                indent=2,
            )
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
