#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WebVPN 通道下的「课表 / 成绩 / 考试」请求验证（纯 Windows 端）。

目的：验证校外能不能只靠 WebVPN 端点把 App 的业务请求（本科教务课表等）跑通。
不改 App 任何行为，也不依赖 Android —— 所有请求都由本脚本在 Windows 上发出。

对照实现（lib/services/njust_jwc_service.dart）：
  - login / _loginIds / _prepareIdsAuth     → 复用 tool/webvpn_login_test.py 的两段式登录
  - _undergraduateSsoUrl（indexsso.jsp）    → [3] 门户 → 教务 SSO
  - _courseUrl / _fetchSchedule             → [4] 课表（#kbtable 网格 + #dataList 列表）
  - _scoreUrl / _fetchScores                → [5] 成绩
  - _examUrl / _fetchExams                  → [6] 考试

Sangfor WebVPN 地址编码（= 网瑞达 WRD 的资源访问控制系统，参考实现 ESWZY/webvpn-dlut）：
    密文 = AES-128-CFB(key = IV = 16 字节 ASCII 口令, 明文 = 主机名)
    路径段 = hex(口令) || hex(密文)
    口令（老版）就是 "wrdvpnisthebest!" —— 也就是地址里那个 16 字节前缀；
    NJUST 目前仍在用老口令（DLUT 已换成 Wxzxvpn2023key@$）。
    注意 CFB 是链式的：第 17 字节起的密钥流依赖前一块密文，所以会出现
    「同一个位置、不同主机，密钥流不同」的现象——先前按位置固定的假设就是栽在这里。

用法（PowerShell）：
  py -3 tool/webvpn_schedule_test.py --from-emulator        # 凭据取自本机应用存储（只读 adb）
  py -3 tool/webvpn_schedule_test.py --username X --password Y
  py -3 tool/webvpn_schedule_test.py --from-emulator --dump-dir tool/_vpn_out
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from typing import Dict, List, Optional, Tuple
from urllib.parse import urlsplit

import requests
from bs4 import BeautifulSoup

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import webvpn_login_test as base  # noqa: E402

# ---------------------------------------------------------------------------
# Sangfor WebVPN 地址编码
# ---------------------------------------------------------------------------

# 16 字节 ASCII 口令，同时充当 AES-CFB 的 key 与 IV（见文件头说明）。
SANGFOR_KEY = b"wrdvpnisthebest!"
# WRD 2023 起启用的新口令；NJUST 目前仍在用老口令，留作兜底。
SANGFOR_KEY_2023 = b"Wxzxvpn2023key@$"


def sangfor_encode_host(host: str, key: bytes = SANGFOR_KEY) -> str:
    """AES-128-CFB 加密主机名，前面拼上口令本身的 hex 作为“用的哪把钥匙”的标识。"""
    from Crypto.Cipher import AES  # pycryptodome

    cipher = AES.new(key, AES.MODE_CFB, iv=key, segment_size=128)
    return (key + cipher.encrypt(host.encode("utf-8"))).hex()


def sangfor_decode_host(encoded: str, key: bytes = SANGFOR_KEY) -> str:
    """反向：hex(口令 || 密文) → 主机名（用于自检/排错）。"""
    from Crypto.Cipher import AES

    raw = bytes.fromhex(encoded)
    cipher = AES.new(key, AES.MODE_CFB, iv=key, segment_size=128)
    return cipher.decrypt(raw[len(key):]).decode("utf-8", errors="replace")


# 当前使用的口令；可用 --vpn-key 覆盖（16 字节 ASCII）。
VPN_KEY = SANGFOR_KEY


def vpn_wrap(url: str) -> str:
    """把校内直连地址改写成 WebVPN 包装地址（已经是包装地址的原样返回）。"""
    if url.startswith(base.WEBVPN_BASE):
        return url
    parts = urlsplit(url)
    encoded = sangfor_encode_host(parts.hostname or "", VPN_KEY)
    suffix = parts.path or "/"
    if parts.query:
        suffix = f"{suffix}?{parts.query}"
    return f"{base.WEBVPN_BASE}/https/{encoded}{suffix}"


# ---------------------------------------------------------------------------
# 业务地址（与 Dart 常量一一对应）
# ---------------------------------------------------------------------------

SSO_URL = "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp"
COURSE_URL = "https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do?Ves632DSdyV=NEW_XSD_PYGL"
SCORE_URL = "https://bkjw.njust.edu.cn/njlgdx/kscj/cjcx_list"
CET_SCORE_URL = "https://bkjw.njust.edu.cn/njlgdx/kscj/djkscj_list"
EXAM_URL = "https://bkjw.njust.edu.cn/njlgdx/xsks/xsksap_list"

EHALL2 = "https://ehall2.njust.edu.cn"

SESSION_EXPIRED_MARKERS = ("authserver/login", "统一身份认证", "用户登录", "请先登录")


def log(message: str = "") -> None:
    print(message, flush=True)


def decode(response: requests.Response) -> str:
    """与 Dart 的 _decodeResponseBody 对齐：按 UTF-8 解、坏字节不抛异常。"""
    return response.content.decode("utf-8", errors="replace")


def norm(value: Optional[str]) -> str:
    return re.sub(r"\s+", " ", value or "").strip()


def text_of(element) -> str:
    return norm(element.get_text()) if element is not None else ""


def font_of(fragment: BeautifulSoup, title: str) -> str:
    node = fragment.select_one(f'font[title="{title}"]')
    return text_of(node)


def cell_lines(cell) -> List[str]:
    """对应 Dart 的 _extractLines：先按 <br> 断行，再取纯文本。"""
    html = re.sub(r"<br\s*/?>", "\n", str(cell), flags=re.I)
    plain = BeautifulSoup(html, "html.parser").get_text()
    return [line.strip() for line in plain.split("\n") if line.strip()]


def ensure_logged_in(body: str, label: str) -> bool:
    """对应 _ensureLoggedIn：被踢回登录页就返回 False。"""
    if any(marker in body for marker in SESSION_EXPIRED_MARKERS):
        log(f"    ✗ {label}：疑似被踢回登录页（命中会话失效特征）")
        return False
    return True


# ---------------------------------------------------------------------------
# 请求封装：一律走 WebVPN 包装地址
# ---------------------------------------------------------------------------

def vpn_request(
    session: requests.Session,
    method: str,
    url: str,
    *,
    data: Optional[Dict[str, str]] = None,
    referer: Optional[str] = None,
    label: str = "",
) -> requests.Response:
    wrapped = vpn_wrap(url)
    log(f"    {method} {wrapped}")
    return base.request_follow(
        session,
        method,
        wrapped,
        data=data,
        referer=referer,
        origin=base.WEBVPN_BASE if method == "POST" else None,
    )


def request_with_relogin(
    session: requests.Session,
    method: str,
    url: str,
    *,
    data: Optional[Dict[str, str]] = None,
    referer: Optional[str] = None,
    username: str = "",
    password: str = "",
    captcha: str = "",
    dump_dir: str = "",
    label: str = "",
) -> Tuple[requests.Response, str]:
    """发一次业务请求；若被代理回上游登录页，则补一次 IDS 登录再重放。"""
    response = vpn_request(session, method, url, data=data, referer=referer, label=label)
    body = decode(response)
    if base.has_login_form_markers(body):
        log(f"    ↻ {label}：上游 CAS 要求登录，补登一次后重放")
        _, verdict = base.login_round(
            session,
            vpn_wrap(url),
            username,
            password,
            captcha,
            dump_dir,
            label=f"relogin-{label}",
        )
        if verdict in ("error", "captcha", "no-form"):
            log(f"    ✗ 补登失败（{verdict}）")
            return response, body
        response = vpn_request(session, method, url, data=data, referer=referer, label=label)
        body = decode(response)
    return response, body


# ---------------------------------------------------------------------------
# 解析：课表
# ---------------------------------------------------------------------------

WEEKDAY_ORDER = ["星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期日"]


def parse_kb_grid(soup: BeautifulSoup) -> Tuple[List[str], List[Dict[str, str]]]:
    """对应 _parseKbTable：#kbtable 网格。"""
    table = soup.select_one("#kbtable")
    if table is None:
        return [], []
    rows = table.find_all("tr")
    if not rows:
        return [], []
    weekdays = [norm(th.get_text()) for th in rows[0].find_all("th")][1:]

    items: List[Dict[str, str]] = []
    for row in rows[1:]:
        header = row.find("th")
        if header is None:
            continue
        big_section = norm(header.get_text().replace("\u00a0", ""))
        cells = row.find_all("td")
        for column, cell in enumerate(cells):
            if column >= len(weekdays):
                break
            container = cell.select_one(".kbcontent")
            if container is None:
                continue
            for part in re.split(r"-{10,}", container.decode_contents()):
                fragment = BeautifulSoup(part, "html.parser")
                if not text_of(fragment):
                    continue
                name = ""
                for chunk in part.split("<br>"):
                    candidate = text_of(BeautifulSoup(chunk, "html.parser"))
                    if candidate:
                        name = candidate
                        break
                items.append(
                    {
                        "name": name,
                        "day": weekdays[column],
                        "big_section": big_section,
                        "weeks": font_of(fragment, "周次(节次)"),
                        "classroom": font_of(fragment, "教室"),
                        "teacher": font_of(fragment, "老师"),
                        "group": font_of(fragment, "分组名"),
                    }
                )
    return weekdays, items


def parse_course_list(soup: BeautifulSoup) -> List[Dict[str, str]]:
    """对应 _parseDataListCourseInfo / _parseDataListSectionMap：列表表格列序
    序号 / 课程号 / 课序号 / 课程名 / 教师 / 时间 / 学分 / 地点 / …"""
    table = soup.select_one("#dataList")
    if table is None:
        return []
    courses: List[Dict[str, str]] = []
    for row in table.find_all("tr")[1:]:
        cells = row.find_all("td")
        if len(cells) < 9:
            continue
        name = norm(cells[3].get_text())
        if not name:
            continue
        times = cell_lines(cells[5])
        slots = []
        for line in times:
            match = re.search(r"(星期[一二三四五六日])\(([^)]*)\)", line)
            if match:
                slots.append(f"{match.group(1)} {match.group(2)}")
        courses.append(
            {
                "code": norm(cells[1].get_text()),
                "name": name,
                "teacher": norm(cells[4].get_text()),
                "credit": norm(cells[6].get_text()),
                "place": norm(cells[7].get_text()) if len(cells) > 7 else "",
                "slots": " / ".join(slots) or " / ".join(times),
            }
        )
    return courses


def build_schedule_form_fields(body: str, semester: str) -> Optional[Dict[str, str]]:
    """对应 _buildUndergraduateScheduleFormFields：按浏览器方式整体提交课表页表单。

    课表页的 Form1 除 xnxq01id 外还有 zc（周次）、demo、cj0701id、pageIndex 等字段，
    只提交学期会被教务当成不完整请求。
    """
    soup = BeautifulSoup(body, "html.parser")
    form = None
    for candidate in soup.find_all("form"):
        if candidate.select_one('select[name="xnxq01id"]') is not None:
            form = candidate
            break
    if form is None:
        return None
    fields: Dict[str, str] = {}
    for node in form.find_all("input"):
        name = (node.get("name") or "").strip()
        if not name:
            continue
        input_type = (node.get("type") or "text").lower()
        if input_type in ("submit", "button", "reset", "file", "image"):
            continue
        if input_type in ("checkbox", "radio"):
            if "checked" not in node.attrs:
                continue
            fields[name] = node.get("value") or "on"
            continue
        fields[name] = node.get("value") or ""
    for node in form.find_all("select"):
        name = (node.get("name") or "").strip()
        if not name:
            continue
        options = node.find_all("option")
        selected = None
        for option in options:
            if "selected" in option.attrs:
                selected = (option.get("value") or "").strip()
                break
        fields[name] = selected or (
            ((options[0].get("value") or "").strip()) if options else ""
        )
    for node in form.find_all("textarea"):
        name = (node.get("name") or "").strip()
        if name:
            fields[name] = node.get_text()
    # 客户端自己按周次筛选，始终请求整学期课表。
    if "zc" in fields:
        fields["zc"] = ""
    fields["xnxq01id"] = semester
    return fields


def parse_schedule_page(body: str) -> Dict[str, object]:
    soup = BeautifulSoup(body, "html.parser")
    student = text_of(soup.select_one(".Nsb_top_menu_nc")) or "未知"
    semesters: List[str] = []
    selected = None
    for option in soup.select('select[name="xnxq01id"] option'):
        value = (option.get("value") or "").strip()
        if not value:
            continue
        semesters.append(value)
        if option.has_attr("selected") and (option["selected"] or "").lower() != "false":
            selected = selected or value
    weekdays, grid = parse_kb_grid(soup)
    courses = parse_course_list(soup)
    return {
        "student": student,
        "semester": selected or "未知",
        "semesters": semesters,
        "weekdays": weekdays,
        "grid": grid,
        "courses": courses,
    }


# ---------------------------------------------------------------------------
# 解析：成绩 / 考试
# ---------------------------------------------------------------------------

def parse_scores(body: str) -> List[Dict[str, str]]:
    """对应 _fetchScores：学期 / 课程号 / 课程名 / 成绩 / 成绩标志 / 学分 …"""
    soup = BeautifulSoup(body, "html.parser")
    table = soup.select_one("#dataList")
    if table is None:
        return []
    entries: List[Dict[str, str]] = []
    seen_codes = set()
    for row in table.find_all("tr")[1:]:
        cells = row.find_all("td")
        if len(cells) < 11:
            continue
        own_text = "".join(
            child for child in cells[2].find_all(string=True, recursive=False)
        ).strip()
        code = norm(own_text) or norm(cells[2].get_text())
        if code and code in seen_codes:
            continue
        seen_codes.add(code)
        entries.append(
            {
                "semester": norm(cells[1].get_text()),
                "code": code,
                "name": norm(cells[3].get_text()),
                "score": norm(cells[4].get_text()),
                "flag": norm(cells[5].get_text()),
                "credit": norm(cells[6].get_text()),
            }
        )
    return entries


def parse_table_overview(body: str, table_selector: str = "#dataList") -> List[List[str]]:
    soup = BeautifulSoup(body, "html.parser")
    table = soup.select_one(table_selector)
    if table is None:
        return []
    rows = []
    for row in table.find_all("tr"):
        cells = [norm(cell.get_text()) for cell in row.find_all(["th", "td"])]
        if cells:
            rows.append(cells)
    return rows


# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="WebVPN 通道下的课表等业务请求验证")
    parser.add_argument("--username", default=os.environ.get("NJUST_USERNAME", ""))
    parser.add_argument("--password", default=os.environ.get("NJUST_PASSWORD", ""))
    parser.add_argument(
        "--from-emulator", nargs="?", const="emulator-5554", default=None,
        help="从已安装应用的 shared_prefs 只读读取账号密码（不安装、不修改应用）",
    )
    parser.add_argument("--captcha", default="")
    parser.add_argument("--wid", default="854314618565443662", help="ehall2 服务的 wid")
    parser.add_argument("--service-id", default="", help="直接指定 serviceId（默认同 wid）")
    parser.add_argument("--semester", default="", help="切到指定学期后拉课表，如 2023-2024-1")
    parser.add_argument("--dump-dir", default="")
    parser.add_argument("--vpn-key", default="", help="覆盖 Sangfor 口令（16 字节 ASCII）")
    parser.add_argument("--skip-scores", action="store_true")
    parser.add_argument("--skip-exams", action="store_true")
    args = parser.parse_args()

    global VPN_KEY
    if args.vpn_key:
        VPN_KEY = args.vpn_key.encode("utf-8")
        if len(VPN_KEY) != 16:
            log("--vpn-key 必须是 16 字节（AES-128 的 key 与 IV 都是它）")
            return 2

    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    except Exception:
        pass

    username, password = args.username, args.password
    if args.from_emulator is not None:
        log(f"[0] 只读读取本机已安装应用里保存的凭据（{args.from_emulator}）")
        emu_user, emu_pass = base.read_credentials_from_emulator(args.from_emulator)
        username = username or emu_user or ""
        password = password or emu_pass or ""
    if not username or not password:
        log("缺少账号或密码：--username/--password、环境变量或 --from-emulator")
        return 2
    log(f"    账号：{base.mask_secret(username)} · 密码：{base.mask_secret(password)}（不回显明文）")

    dump_dir = args.dump_dir
    if dump_dir:
        os.makedirs(dump_dir, exist_ok=True)

    def dump(name: str, text: str) -> None:
        if not dump_dir:
            return
        path = os.path.join(dump_dir, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        log(f"    已保存：{path}")

    # 编码自检：用两个已知样例核对算法（含解回来）
    log("")
    log(f"[0.1] Sangfor 编码自检（AES-128-CFB，口令 {VPN_KEY.decode()}）")
    checks = {
        "ids.njust.edu.cn": "77726476706e69737468656265737421"
        "f9f352d2293a7d436a468ca88d1b203b",
        "ehall2.njust.edu.cn": "77726476706e69737468656265737421"
        "f5ff40902b62265e741d9ab8d65027202ee328",
    }
    for host, expected in checks.items():
        actual = sangfor_encode_host(host, VPN_KEY)
        back = sangfor_decode_host(actual, VPN_KEY)
        log(f"    {host:22} 编码{'一致' if actual == expected else '不一致！'}"
            f" · 解码{'往返正确' if back == host else f'往返错误({back})'}")
        if actual != expected:
            log(f"      期望 {expected}")
            log(f"      实际 {actual}")
    for host in ("bkjw.njust.edu.cn", "yjs.njust.edu.cn"):
        log(f"    {host:22} -> {vpn_wrap(f'https://{host}/')}")

    session = base.new_session()

    # 1. WebVPN 会话 + 上游 CAS（与登录脚本一致的两段式）
    log("")
    log("[1] 建立 WebVPN 会话（门户自身登录）")
    _, verdict = base.login_round(
        session, base.IDS_LOGIN_URL, username, password, args.captcha, dump_dir,
        label="s01-webvpn",
    )
    log(f"    结果：{verdict}")
    if verdict in ("error", "captcha", "no-form"):
        return 1

    log("")
    log("[2] 经代理完成 ehall2 的 CAS 登录")
    for round_index in range(1, 4):
        response = base.request_follow(
            session, "GET", base.IDS_LOGIN_URL, referer=f"{base.WEBVPN_BASE}/"
        )
        body = decode(response)
        log(f"    [2.{round_index}] HTTP {response.status_code} · "
            f"<title>：{base.page_title(body)}")
        if not base.has_login_form_markers(body):
            break
        _, verdict = base.login_round(
            session, base.IDS_LOGIN_URL, username, password, args.captcha, dump_dir,
            label=f"s02-round{round_index}",
        )
        log(f"    结果：{verdict}")
        if verdict in ("error", "captcha", "no-form"):
            return 1
    dump("s02_portal.html", body)

    # 3. 从 ehall2 取目标服务的 serviceUrl（用户给的 wid）
    service_id = args.service_id or args.wid
    log("")
    log(f"[3] ehall2 门户取服务地址（serviceId={service_id}）")
    response, body = request_with_relogin(
        session, "GET", f"{EHALL2}/serviceShow?isMobile=0&serviceId={service_id}",
        username=username, password=password, captcha=args.captcha,
        dump_dir=dump_dir, label="serviceShow",
    )
    service_url = ""
    try:
        payload = json.loads(body)
        data = payload.get("data") or {}
        service_url = (data.get("serviceUrl") or "").strip()
        log(f"    serviceName：{data.get('serviceName')}")
        log(f"    serviceUrl ：{service_url}")
    except Exception:  # noqa: BLE001
        log(f"    ⚠ 不是 JSON：{base.snippet(body, 200)}")

    # 4. 教务 SSO（indexsso.jsp）→ 学生个人中心
    log("")
    log("[4] 经 WebVPN 打开教务 SSO（indexsso.jsp）")
    sso_target = service_url or SSO_URL
    response, body = request_with_relogin(
        session, "GET", sso_target, referer=f"{base.WEBVPN_BASE}/",
        username=username, password=password, captcha=args.captcha,
        dump_dir=dump_dir, label="indexsso",
    )
    log(f"    HTTP {response.status_code} · <title>：{base.page_title(body)} · "
        f"{len(response.content)} bytes")
    log(f"    落地 URL：{response.url}")
    log(f"    命中 Top1_divLoginName：{'Top1_divLoginName' in body} · "
        f"命中 学生个人中心：{'学生个人中心' in body}")
    dump("s04_indexsso.html", body)
    if not ensure_logged_in(body, "教务 SSO"):
        return 1

    # 5. 课表
    log("")
    log("[5] 请求课表页（xskb_list.do）")
    response, body = request_with_relogin(
        session, "GET", COURSE_URL, referer=SSO_URL,
        username=username, password=password, captcha=args.captcha,
        dump_dir=dump_dir, label="课表",
    )
    log(f"    HTTP {response.status_code} · <title>：{base.page_title(body)} · "
        f"{len(response.content)} bytes")
    dump("s05_schedule_default.html", body)
    if not ensure_logged_in(body, "课表"):
        return 1

    if args.semester:
        fields = build_schedule_form_fields(body, args.semester)
        if fields is None:
            log("    ⚠ 页面里没找到带 xnxq01id 的表单，跳过学期切换")
        else:
            log(f"    切换学期 → {args.semester}（整体提交 {len(fields)} 个表单字段，zc 置空）")
            switch_url = (
                f"{COURSE_URL}&xnxq01id={requests.utils.quote(args.semester)}"
            )
            response, body = request_with_relogin(
                session, "POST", switch_url, data=fields, referer=COURSE_URL,
                username=username, password=password, captcha=args.captcha,
                dump_dir=dump_dir, label="切学期",
            )
            log(f"    HTTP {response.status_code} · {len(response.content)} bytes")
            dump("s05_schedule_switched.html", body)

    schedule = parse_schedule_page(body)
    grid = schedule["grid"]  # type: ignore[assignment]
    courses = schedule["courses"]  # type: ignore[assignment]
    log(f"    学生：{schedule['student']} · 当前学期：{schedule['semester']} · "
        f"可选学期 {len(schedule['semesters'])} 个")
    log(f"    表头星期：{schedule['weekdays']}")
    log(f"    网格课块：{len(grid)} 个（#kbtable）")
    for item in grid[:6]:  # type: ignore[index]
        log(f"      - {item['day']} {item['big_section']} {item['name']} / "
            f"{item['teacher']} / {item['classroom']} / {item['weeks']}"
            f"{(' / ' + item['group']) if item['group'] else ''}")
    log(f"    课程清单：{len(courses)} 行（#dataList）")
    for course in courses[:6]:  # type: ignore[index]
        log(f"      - {course['code']} {course['name']} / {course['teacher']} / "
            f"{course['credit']} 学分 / {course['slots']} / {course['place']}")
    unique_titles = []
    for course in courses:  # type: ignore[union-attr]
        if course["name"] not in unique_titles:
            unique_titles.append(course["name"])
    log(f"    去重课程：{len(unique_titles)} 门")

    # 6. 成绩
    if not args.skip_scores:
        log("")
        log("[6] 请求成绩页（kscj/cjcx_list, xsfs=max）")
        response, body = request_with_relogin(
            session, "POST", SCORE_URL, data={"xsfs": "max"}, referer=SCORE_URL,
            username=username, password=password, captcha=args.captcha,
            dump_dir=dump_dir, label="成绩",
        )
        log(f"    HTTP {response.status_code} · <title>：{base.page_title(body)} · "
            f"{len(response.content)} bytes")
        dump("s06_scores.html", body)
        if ensure_logged_in(body, "成绩"):
            scores = parse_scores(body)
            log(f"    成绩条目：{len(scores)} 条")
            for entry in scores[:6]:
                log(f"      - {entry['semester']} {entry['code']} {entry['name']} "
                    f"{entry['score']}{entry['flag']} / {entry['credit']} 学分")

    # 7. 考试
    if not args.skip_exams:
        log("")
        log("[7] 请求考试页（xsks/xsksap_list）")
        response, body = request_with_relogin(
            session, "GET", EXAM_URL, referer=COURSE_URL,
            username=username, password=password, captcha=args.captcha,
            dump_dir=dump_dir, label="考试",
        )
        log(f"    HTTP {response.status_code} · <title>：{base.page_title(body)} · "
            f"{len(response.content)} bytes")
        dump("s07_exams.html", body)
        if ensure_logged_in(body, "考试"):
            rows = parse_table_overview(body)
            log(f"    表格行数（含表头）：{len(rows)}")
            for row in rows[:3]:
                log(f"      - {' | '.join(row[:8])}")

    log("")
    log("[8] 完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
