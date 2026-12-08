# -*- coding: utf-8 -*-
"""按 Dart 端通道逻辑，实测各业务系统在 WebVPN 包装下能否访问。

复现的东西与 `NjustSession._sendBytesSerial` 一致：
  1. 请求包装地址，不跟随跳转；
  2. 302 到包装的 ids 地址 -> 解包、直连请求、取 Location 里的 ticket、包装回去；
  3. 302 到网关自己的 /login -> 门票失效，重换一次后重放；
  4. 其余 302 按普通跳转继续。

只读：不发业务写请求，不重复登录（复用 tool/.cas_session.json 里的 CASTGC）。
用法：py -3 tool/_probe_channel_sites.py
"""
import os
import re
import sys
from urllib.parse import urljoin, urlsplit

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cas_webvpn as vpn

MAX_HOPS = 15
TICKET_URL = f"{vpn.WEBVPN_BASE}/login?cas_login=true"

# 待测站点：名称、入口地址、成功判据（正文里必须出现的标记）
SITES = [
    (
        "ehall 旧门户（失物招领）",
        "https://ehall.njust.edu.cn/publicappnew/sys/swzlxt/mobile/lostFound/index.html",
        ("lostFound", "app"),
    ),
    (
        "ehall2 新门户",
        "https://ehall2.njust.edu.cn/index.html",
        # SPA 壳页，标题是空的（网关注入时插入了空 <title></title>），
        # 只能用 noscript 里的应用名判定。
        ("网上办事服务大厅",),
    ),
    (
        "教务（单点登录入口，已通过的对照）",
        "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp",
        ("Top1_divLoginName",),
    ),
]


def title(text):
    m = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    return re.sub(r"\s+", " ", m.group(1)).strip()[:50] if m else "(无)"


def is_login_page(text):
    return "pwdEncryptSalt" in text or "loginForm" in text and "authserver" in text


def is_gateway_portal(text):
    """网关自己的门户页（标题「资源访问控制系统 - 资源站点」，5067 字节）。

    它只在一种情况下成为响应正文：门票缺失时网关回
    `302 Location: https://webvpn.njust.edu.cn/login`，如果跟随了这个跳转，
    看到的就是一张 200 的门户页。本脚本一律不跟随跳转，正常走不到这条分支；
    保留判定是为了在有人改动跟随策略后能看出误判来源。

    注意：正常转发的业务页面也会带网关注入的 `__vpn_*` 脚本与 `#html-content`，
    不能据此判断成门户页。实测 ehall2 的真实壳页正文里没有本函数的关键字。
    """
    return "资源访问控制系统" in text


def unwrap(url):
    """包装地址 -> (目标地址, 是否网关地址)。只处理 /http(s)[-port]/<hex><path>。"""
    parts = urlsplit(url)
    if parts.hostname != "webvpn.njust.edu.cn":
        return url, False
    m = re.match(r"^/(https?)(?:-(\d+))?/([0-9a-fA-F]+)(/.*)?$", parts.path)
    if not m:
        return url, True
    scheme, port, hexpart, path = m.groups()
    try:
        host = vpn.sangfor_decode_host(hexpart)
    except Exception:  # noqa: BLE001
        return url, True
    if port and port not in ("80", "443"):
        host = f"{host}:{port}"
    target = f"{scheme}://{host}{path or '/'}"
    if parts.query:
        target = f"{target}?{parts.query}"
    return target, True


def ensure_ticket(session):
    """换票：四跳内停在网关域即成功。"""
    url = TICKET_URL
    for hop in range(8):
        response = session.get(url, allow_redirects=False, timeout=30)
        location = response.headers.get("Location") or ""
        if response.status_code in (301, 302, 303, 307, 308) and location:
            nxt = urljoin(url, location)
            if urlsplit(nxt).hostname == "ids.njust.edu.cn" and nxt.startswith("http://"):
                nxt = "https://" + nxt[len("http://"):]
            url = nxt
            continue
        ok = response.status_code == 200 and urlsplit(url).hostname == "webvpn.njust.edu.cn"
        return ok, hop, response.status_code, title(response.text)
    return False, -1, -1, ""


def walk(session, logical_url, retried=False):
    """按通道逻辑走到终点，返回 (最终响应, 最终地址, 是否走通 CAS 中转, 日志)。"""
    log = []
    url = logical_url
    tickets_relayed = 0
    for hop in range(MAX_HOPS):
        wire = vpn.wrap_url(url)
        response = session.get(wire, allow_redirects=False, timeout=40)
        text = response.text
        log.append(
            f"hop{hop} {response.status_code} len={len(response.content)} "
            f"title={title(text)[:30]}"
        )
        if response.status_code not in (301, 302, 303, 307, 308):
            return response, url, tickets_relayed, log
        location = response.headers.get("Location") or ""
        if not location:
            return response, url, tickets_relayed, log

        nxt_wire = urljoin(wire, location)
        # 网关偶尔原样透传相对路径，没有 /https/<hex> 前缀：以逻辑地址为基准重新解析。
        if urlsplit(nxt_wire).hostname == "webvpn.njust.edu.cn" and not re.match(
            r"^/https?(?:-\d+)?/[0-9a-fA-F]+", urlsplit(nxt_wire).path
        ):
            if not is_ticket_gate(nxt_wire):
                nxt_wire = vpn.wrap_url(urljoin(url, location))
        parts = urlsplit(nxt_wire)
        if parts.hostname == "webvpn.njust.edu.cn" and is_ticket_gate(nxt_wire):
            if retried:
                return response, url, tickets_relayed, log
            log.append("门票失效，重换一次")
            ensure_ticket(session)
            return walk(session, logical_url, retried=True)
        target, _ = unwrap(nxt_wire)
        if urlsplit(target).hostname == "ids.njust.edu.cn" and tickets_relayed < 1:
            # CAS 中转：直连取 ticket，再包装回去。
            cas = session.get(target, allow_redirects=False, timeout=30)
            cas_location = cas.headers.get("Location") or ""
            log.append(f"CAS 直连 {cas.status_code} ticket={'ticket=' in cas_location}")
            if not cas_location:
                return cas, target, tickets_relayed, log
            tickets_relayed += 1
            url, _ = unwrap(urljoin(target, cas_location))
            continue
        url, _ = unwrap(nxt_wire)
    return response, url, tickets_relayed, log


def is_ticket_gate(url):
    parts = urlsplit(url)
    if parts.hostname != "webvpn.njust.edu.cn":
        return False
    path = parts.path
    return not (
        path == "/http"
        or path.startswith("/http/")
        or path.startswith("/https/")
        or path.startswith("/http-")
        or path.startswith("/https-")
    )


def main():
    session = vpn.load_session()
    if session is None:
        print("没有缓存的会话，且本脚本不重新登录（避免触发登录频率限制）。")
        return 1
    has_castgc = any(c.name == "CASTGC" for c in session.cookies)
    print(f"缓存会话已载入，CASTGC={'有' if has_castgc else '无'}")
    if not has_castgc:
        print("缺少 CASTGC，需要先跑 tool/cas_webvpn.py login。")
        return 1

    ok, hop, status, page_title = ensure_ticket(session)
    print(f"WebVPN 门票：{'已建立' if ok else '失败'}（{hop} 跳，最终 {status} {page_title}）")
    if not ok:
        return 1

    failed = 0
    for name, url, markers in SITES:
        print(f"\n=== {name}")
        print(f"    目标 {url}")
        response, final_url, relayed, log = walk(session, url)
        for line in log:
            print(f"    {line}")
        text = response.text
        login_page = is_login_page(text)
        portal = is_gateway_portal(text)
        hit = [m for m in markers if m in text]
        success = response.status_code == 200 and not login_page and not portal and bool(hit)
        print(
            f"    结论 {'成功' if success else '失败'}：HTTP {response.status_code}，"
            f"{len(response.content)} 字节，最终地址 {final_url[:80]}，"
            f"CAS 中转 {relayed} 次，命中标记 {hit or '无'}，"
            f"登录页={login_page}，网关门户页={portal}"
        )
        if not success:
            failed += 1
            print("    片段：", re.sub(r"\s+", " ", text)[:260])
    print(f"\n汇总：{len(SITES) - failed} 成功，{failed} 失败")
    return 0 if failed == 0 else 2


if __name__ == "__main__":
    sys.exit(main())
