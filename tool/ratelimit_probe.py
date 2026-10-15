#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""风控（IP 层限流/封禁）边界探测 —— 只发 GET、不带凭据、硬上限、命中即熔断。

刻意保守的设计原则（改代码前请先读）：
- **不登录、不带任何凭据、不发 POST**：只打公开页面，不存在账号维度的风控风险；
- **单线程顺序请求，不并发**（脚本里没有任何并发入口，也不打算加）；
- 总请求数与最小间隔都有地板值/hr 上限（见 --total / --interval 的 clamp），
  避免一个参数写错就把校园网出口打成小流量攻击；
- 用 `checkNeedCaptcha.htl` 作为「系统是否开始盯上这个出口」的指示器：默认每
  10 次探一次，且用**不存在的学号**，不触碰任何真实账号；
- **熔断信号**（命中即停）：
  1. 硬信号：响应体里出现「被拉黑」特征词（默认含「IP被冻结」「冻结」「封禁」「禁止访问」
     「请求过于频繁」等，用户实测 ids.njust.edu.cn 被拉黑时会提示「IP 被冻结」）；
  2. 软信号：403/429/503、连续网络错误、响应体长度骤变（<基线 70%）、延迟飙升（>基线 5 倍）；
  3. 指示器信号：checkNeedCaptcha 的 isNeed 翻真。2026-10 实测它比封禁更早出现
     （目标页面全是 200、长度稳定时，指示器已 {"isNeed":true}），默认按硬信号
     处理、立即熔断；只想继续观察封禁是否会来时可加 --no-abort-on-captcha。
- 结束后冷却若干秒，再做一次「是否被拉黑」的复查（同时复查指示器）；若仍被拉黑，
  脚本会提醒不要再打。

用法（PowerShell）：
  py -3 tool/ratelimit_probe.py                          # 默认：IDS 登录页，间隔 0.5s，共 40 次
  py -3 tool/ratelimit_probe.py --interval 0.2 --total 120
  py -3 tool/ratelimit_probe.py --endpoint ehall2_index --interval 1 --total 30
"""

from __future__ import annotations

import argparse
import csv
import os
import re
import statistics
import sys
import time
from typing import Dict, List, Optional, Tuple

import requests

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"
)

# 只放"公开、只读、便宜"的地址；不要往这里加任何需要登录或会产生副作用的端点。
ENDPOINTS: Dict[str, str] = {
    "ids_login": "https://ids.njust.edu.cn/authserver/login",
    "ids_static_js": (
        "https://ids.njust.edu.cn/authserver/njustSubjecta/static/common/encrypt.js"
    ),
    "ehall2_index": "https://ehall2.njust.edu.cn/index.html",
    "bkjw_sso": "http://bkjw.njust.edu.cn/njlgdx/indexsso.jsp",
}
# 指示器端点：用不存在的学号，只看 isNeed（系统是否开始要求验证码 = 是否开始盯这个出口）
CAPTCHA_PROBE = (
    "https://ids.njust.edu.cn/authserver/checkNeedCaptcha.htl"
    "?username=10000000000&_={ts}"
)

# 地板值 / 天花板（刻意写死，别绕过）
MIN_INTERVAL = 0.2
MAX_TOTAL = 300
MAX_PROBE_ROUNDS = 40

# 被拉黑时的页面特征：用户实测 ids.njust.edu.cn 被拉黑会提示「IP 被冻结」之类。
# 可用 --freeze-keywords 覆盖（逗号分隔）。
FREEZE_KEYWORDS = (
    "IP被冻结",
    "IP 被冻结",
    "被冻结",
    "冻结",
    "IP被封",
    "封禁",
    "禁止访问",
    "访问受限",
    "访问被限制",
    "请求过于频繁",
    "操作过于频繁",
    "非法访问",
)


def scan_freeze(text: str, keywords: Tuple[str, ...]) -> str:
    """在响应体里找「被拉黑」的特征词，返回命中处的片段（未命中返回空串）。"""
    for keyword in keywords:
        position = text.find(keyword)
        if position >= 0:
            start = max(0, position - 40)
            return f"[{keyword}] " + re.sub(r"\s+", " ", text[start:position + 60])
    return ""


def log(message: str = "") -> None:
    print(message, flush=True)


def clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))


def median(values: List[float]) -> float:
    return statistics.median(values) if values else 0.0


def is_captcha_required(body: str) -> bool:
    """指示器正文里 isNeed 是否翻真（容忍 {"isNeed": true} 这种带空格的写法）。"""
    return re.search(r'"isNeed"\s*:\s*true', body, re.IGNORECASE) is not None


def captcha_probe(
    session: requests.Session, keywords: Tuple[str, ...] = FREEZE_KEYWORDS
) -> Tuple[Optional[int], str, float, str]:
    """指示器：checkNeedCaptcha 回什么。返回 (状态码, 正文片段, 耗时ms, 拉黑特征)。"""
    url = CAPTCHA_PROBE.format(ts=int(time.time() * 1000))
    started = time.perf_counter()
    try:
        response = session.get(url, headers={"User-Agent": UA}, timeout=15)
        body = response.content.decode("utf-8", "replace")
        return (
            response.status_code,
            body.strip()[:80],
            (time.perf_counter() - started) * 1000,
            scan_freeze(body, keywords),
        )
    except Exception as error:  # noqa: BLE001
        return None, type(error).__name__, (time.perf_counter() - started) * 1000, ""


def one_request(
    session: requests.Session,
    url: str,
    keywords: Tuple[str, ...] = FREEZE_KEYWORDS,
    timeout: float = 15.0,
) -> Tuple[Optional[int], int, float, str, str, str]:
    """返回 (状态码, 响应体长度, 耗时ms, Retry-After, 错误信息, 拉黑特征片段)。"""
    started = time.perf_counter()
    try:
        response = session.get(
            url,
            headers={
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Accept-Language": "zh-CN,zh;q=0.9",
                "User-Agent": UA,
                "Cache-Control": "no-cache",
            },
            timeout=timeout,
        )
        elapsed_ms = (time.perf_counter() - started) * 1000
        body = response.content.decode("utf-8", "replace")
        return (
            response.status_code,
            len(response.content),
            elapsed_ms,
            response.headers.get("Retry-After", ""),
            "",
            scan_freeze(body, keywords),
        )
    except Exception as error:  # noqa: BLE001
        elapsed_ms = (time.perf_counter() - started) * 1000
        return None, 0, elapsed_ms, "", type(error).__name__, ""


def main() -> int:
    parser = argparse.ArgumentParser(description="风控边界探测（只发 GET、有界、可熔断）")
    parser.add_argument("--endpoint", default="ids_login", choices=sorted(ENDPOINTS))
    parser.add_argument("--interval", type=float, default=0.5, help="每次请求间隔秒（地板 0.2）")
    parser.add_argument("--total", type=int, default=40, help="总请求数上限（天花板 300）")
    parser.add_argument(
        "--captcha-every",
        type=int,
        default=10,
        help="每 N 次插一次 checkNeedCaptcha 指示器；0 = 关闭指示器",
    )
    parser.add_argument(
        "--abort-on-captcha",
        action="store_true",
        default=True,
        help="指示器 isNeed 翻真时立即熔断（默认开；它是比封禁更早的信号）",
    )
    parser.add_argument(
        "--no-abort-on-captcha", dest="abort_on_captcha", action="store_false",
        help="isNeed 翻真也继续跑（只想看封禁会不会来的时候用）",
    )
    parser.add_argument("--cooldown", type=float, default=30.0, help="结束后的冷却秒数")
    parser.add_argument("--out-dir", default="tool/_probe_out")
    parser.add_argument(
        "--freeze-keywords",
        default=",".join(FREEZE_KEYWORDS),
        help="判定「被拉黑」的响应体特征词（逗号分隔）",
    )
    args = parser.parse_args()

    interval = clamp(args.interval, MIN_INTERVAL, 60.0)
    total = int(clamp(args.total, 5, MAX_TOTAL))
    captcha_enabled = args.captcha_every > 0
    captcha_every = (
        10**9 if not captcha_enabled
        else int(clamp(args.captcha_every, 2, MAX_PROBE_ROUNDS))
    )
    url = ENDPOINTS[args.endpoint]
    keywords = tuple(
        word.strip() for word in args.freeze_keywords.split(",") if word.strip()
    )

    session = requests.Session()
    session.trust_env = False  # 忽略系统代理，避免测到别的东西

    log("=" * 72)
    log("风控边界探测（只发 GET、无凭据、无并发、有硬上限）")
    log(f"  目标端点：{url}")
    log(f"  节奏：每 {interval}s 一次，共 {total} 次（约 {total * interval:.0f}s）")
    if captcha_every > MAX_PROBE_ROUNDS:
        log("  指示器：已关闭（--captcha-every 0）")
    else:
        log(f"  指示器：每 {captcha_every} 次探一次 checkNeedCaptcha（不存在的学号）")
    log("=" * 72)

    try:
        public_ip = session.get(
            "https://api.ipify.org", timeout=10, headers={"User-Agent": UA}
        ).text.strip()
        log(f"  当前出口 IP：{public_ip}")
        if public_ip.startswith("202.119."):
            log("  ⚠ 出口看起来是南理工/教育网地址段：若这是校园网 NAT 出口，")
            log("    被限流会影响到同一出口的其他人，请自己判断是否继续。")
    except Exception as error:  # noqa: BLE001
        log(f"  出口 IP 查询失败（不影响探测）：{type(error).__name__}")

    rows: List[Dict[str, object]] = []
    captcha_rounds: List[Tuple[int, str]] = []

    # ---- 基线：3 次、间隔 2s ----
    log("")
    log("[基线] 3 次、间隔 2s，用于判断后面是否「变慢 / 变小 / 变错」")
    baseline_latency: List[float] = []
    baseline_size: List[float] = []
    for index in range(3):
        status, size, elapsed, retry_after, error, freeze = one_request(
            session, url, keywords
        )
        log(
            f"  #{index + 1} 状态={status} 长度={size} 耗时={elapsed:.0f}ms {error} {freeze}"
        )
        if status:
            baseline_latency.append(elapsed)
            baseline_size.append(float(size))
        if freeze:
            log("")
            log("✗ 基线就命中「被拉黑」特征词——这个出口当前已被封，先别做探测。")
            return 3
        if index < 2:
            time.sleep(2)

    base_ms = median(baseline_latency)
    base_size = median(baseline_size)
    log(f"  基线：中位耗时 {base_ms:.0f}ms · 中位长度 {base_size:.0f}")

    abort_reason = ""
    consecutive_errors = 0
    consecutive_latency = 0
    consecutive_size = 0

    log("")
    log(f"[主测] 每 {interval}s 一次，共 {total} 次")
    for index in range(1, total + 1):
        status, size, elapsed, retry_after, error, freeze = one_request(
            session, url, keywords
        )
        flag = ""
        if freeze:
            flag = "★★命中「被拉黑」特征词：" + freeze
        if status is None:
            consecutive_errors += 1
            flag = flag or f"网络错误 {error}"
        else:
            consecutive_errors = 0
            if status in (403, 429, 503):
                flag = flag or "★命中限流/封禁状态码"
            if base_size and size < base_size * 0.7:
                consecutive_size += 1
                flag = flag or "响应体变小"
            else:
                consecutive_size = 0
            if base_ms and elapsed > base_ms * 5:
                consecutive_latency += 1
                flag = flag or "延迟飙升"
            else:
                consecutive_latency = 0
        if retry_after:
            flag += f" Retry-After={retry_after}"

        rows.append(
            {
                "seq": index,
                "endpoint": args.endpoint,
                "status": status if status is not None else "",
                "bytes": size,
                "ms": round(elapsed),
                "retry_after": retry_after,
                "error": error,
                "freeze": freeze,
                "flag": flag,
            }
        )
        log(f"  #{index:<3} 状态={status} 长度={size:<7} 耗时={elapsed:6.0f}ms {flag}")

        if freeze:
            abort_reason = f"第 {index} 次起响应里出现「被拉黑」特征：{freeze}"
            break
        if status in (403, 429, 503):
            abort_reason = f"第 {index} 次返回 {status}"
            break
        if consecutive_errors >= 3:
            abort_reason = f"连续 {consecutive_errors} 次网络错误"
            break
        if consecutive_size >= 3:
            abort_reason = f"连续 {consecutive_size} 次响应体比基线小 30% 以上"
            break
        if consecutive_latency >= 3:
            abort_reason = f"连续 {consecutive_latency} 次延迟超过基线 5 倍"
            break

        if index % captcha_every == 0:
            check_status, check_body, check_ms, check_freeze = captcha_probe(
                session, keywords
            )
            log(
                f"      [指示器] checkNeedCaptcha 状态={check_status} "
                f"耗时={check_ms:.0f}ms 正文={check_body} {check_freeze}"
            )
            captcha_rounds.append((index, f"{check_status} {check_body} {check_freeze}"))
            if check_freeze:
                abort_reason = f"第 {index} 次后指示器命中「被拉黑」特征：{check_freeze}"
                break
            if is_captcha_required(check_body) and args.abort_on_captcha:
                abort_reason = (
                    f"第 {index} 次后指示器 isNeed 翻真（系统已开始要求验证码，"
                    "它比封禁更早出现）；继续观察可加 --no-abort-on-captcha"
                )
                break

        time.sleep(interval)

    # ---- 冷却后复查 ----
    log("")
    log(f"[复查] 冷却 {args.cooldown:.0f}s 后再打一次，看是否被拉黑")
    time.sleep(args.cooldown)
    status, size, elapsed, retry_after, error, freeze = one_request(session, url, keywords)
    log(f"  状态={status} 长度={size} 耗时={elapsed:.0f}ms {error} {retry_after} {freeze}")
    if freeze:
        log("  ✗ 复查仍被拉黑——这个出口现在处于封禁状态，别再打，等它自己解封。")
    if captcha_enabled:
        check_status, check_body, check_ms, check_freeze = captcha_probe(
            session, keywords
        )
        log(
            f"  [复查·指示器] checkNeedCaptcha 状态={check_status} "
            f"耗时={check_ms:.0f}ms 正文={check_body} {check_freeze}"
        )

    # ---- 汇总 ----
    ok_status = [r for r in rows if r["status"] != ""]
    statuses = sorted({int(r["status"]) for r in ok_status})
    latencies = [float(r["ms"]) for r in rows]
    sizes = [float(r["bytes"]) for r in rows]
    log("")
    log("=" * 72)
    log("汇总")
    log(f"  发出请求：{len(rows)} 次（基线 3 次未计入）")
    log(f"  状态码分布：{ {s: sum(1 for r in rows if r['status'] == s) for s in statuses} }")
    log(
        f"  长度：min {min(sizes):.0f} / 中位 {median(sizes):.0f} / max {max(sizes):.0f}"
        f"（基线 {base_size:.0f}）"
    )
    log(
        f"  耗时：min {min(latencies):.0f}ms / 中位 {median(latencies):.0f}ms / "
        f"max {max(latencies):.0f}ms（基线 {base_ms:.0f}ms）"
    )
    log(f"  熔断：{abort_reason or '未触发'}")
    if captcha_rounds:
        log(f"  checkNeedCaptcha 指示器（{len(captcha_rounds)} 次）：")
        for seq, value in captcha_rounds:
            log(f"    第 {seq} 次之后 -> {value}")
    log(f"  复查（冷却后）：状态={status} 长度={size} 耗时={elapsed:.0f}ms")
    log(
        "  结论提示：若状态码全是 200、长度与延迟都稳定、复查正常，说明该出口在该节奏下"
    )
    log("  没有被 IP 层限流/封禁——风控只能靠账号维度或指纹维度，而不是请求量。")
    log("=" * 72)

    if args.out_dir:
        os.makedirs(args.out_dir, exist_ok=True)
        path = os.path.join(args.out_dir, f"ratelimit_{args.endpoint}_{int(time.time())}.csv")
        with open(path, "w", encoding="utf-8-sig", newline="") as handle:
            writer = csv.DictWriter(
                handle, fieldnames=["seq", "endpoint", "status", "bytes", "ms",
                                    "retry_after", "error", "freeze", "flag"]
            )
            writer.writeheader()
            writer.writerows(rows)
        log(f"逐次记录已写入：{path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
