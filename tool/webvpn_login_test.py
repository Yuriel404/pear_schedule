#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WebVPN 端点登录测试（智慧理工门户 / 统一身份认证 IDS）。

对照实现：lib/services/njust_jwc_service.dart
  - _loginIds / _followIdsRedirectChain   登录提交与跳转链跟随
  - _prepareIdsAuth                       登录页解析（execution / pwdEncryptSalt）
  - _idsLoginNeedsCaptcha / _fetchIdsCaptchaImage
  - _encryptIdsPassword                   金智 IDS 的 AES-CBC 密码加密
  - _initializeGraduatePortal             serviceShow → data.grantData[0].serviceUrl

与 App 的差异：所有请求都走 WebVPN 前缀
  https://webvpn.njust.edu.cn/https/<hex>/...   （hex 段是 Sangfor 对目标主机的编码）

实测要点（2026-10-16）：访问 WebVPN 包装的任意校内地址时，WebVPN 会先把浏览器弹到
它自己的门户登录（`/login` → IDS `service=https://webvpn.njust.edu.cn/login?cas_login=true`），
登录成功后 WebVPN 才会代理原始地址。因此本脚本按「先建立 WebVPN 会话，再访问目标地址」
两阶段执行；第二阶段里若代理回来的上游 CAS 还要求登录（service=ehall2），会再登录一次。

用法（PowerShell）：
  # A. 从模拟器已安装的应用里取已保存的账号密码（不打印明文）
  py -3 tool/webvpn_login_test.py --from-emulator

  # B. 手动传入
  $env:NJUST_USERNAME='1xxxxxxxxx'; $env:NJUST_PASSWORD='***'
  py -3 tool/webvpn_login_test.py

  # 需要验证码时补 --captcha 1234（脚本会把验证码图片存到 --dump-dir）
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import random
import re
import subprocess
import sys
import time
from html.parser import HTMLParser
from typing import Dict, List, Optional, Tuple
from urllib.parse import urljoin, urlsplit, urlunsplit

import requests

# ---------------------------------------------------------------------------
# 常量（与 Dart 实现保持一致）
# ---------------------------------------------------------------------------

WEBVPN_BASE = "https://webvpn.njust.edu.cn"
WEBVPN_HOST = "webvpn.njust.edu.cn"

# Sangfor WebVPN 对目标主机的编码（URL 里 /https/ 之后的那一段）
VPN_PATH_BY_HOST = {
    "ids.njust.edu.cn": (
        "/https/77726476706e69737468656265737421f9f352d2293a7d436a468ca88d1b203b"
    ),
    "ehall2.njust.edu.cn": (
        "/https/77726476706e69737468656265737421f5ff40902b62265e741d9ab8d65027202ee328"
    ),
}

IDS_LOGIN_URL = (
    f"{WEBVPN_BASE}{VPN_PATH_BY_HOST['ids.njust.edu.cn']}/authserver/login"
    "?service=https://ehall2.njust.edu.cn/login"
)
EHALL2_INDEX_URL = f"{WEBVPN_BASE}{VPN_PATH_BY_HOST['ehall2.njust.edu.cn']}/index.html"

DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"
)

# 与 _randomIdsPadding 相同的字符表
PADDING_ALPHABET = "ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678"

# App 本地凭据混淆密钥（lib/services/credential_obfuscation.dart）
CRED_OBFUSCATION_PREFIX = "njs1."
CRED_OBFUSCATION_KEY = b"njust-schedule/local-credential-mix"

ANDROID_PACKAGE = "com.njustschedule.njust_schedule"

# Windows 控制台默认 GBK，打印箭头/中文会炸；导入时就把 stdout 切成 UTF-8。
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
except Exception:  # noqa: BLE001
    pass


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

def log(message: str = "") -> None:
    print(message, flush=True)


def mask_secret(value: Optional[str]) -> str:
    if not value:
        return "(空)"
    if len(value) <= 4:
        return "*" * len(value)
    return value[:2] + "*" * (len(value) - 4) + value[-2:]


def snippet(text: str, limit: int = 300) -> str:
    text = re.sub(r"\s+", " ", text).strip()
    return text[:limit] + ("…" if len(text) > limit else "")


def page_title(text: str) -> str:
    match = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    return re.sub(r"\s+", " ", match.group(1)).strip() if match else "(无 <title>)"


def has_login_form_markers(text: str) -> bool:
    return "pwdEncryptSalt" in text and "execution" in text


def form_error_tip(text: str) -> str:
    match = re.search(r'id="formErrorTip"[^>]*>(.*?)<', text, re.S)
    if not match:
        return ""
    return re.sub(r"\s+", " ", match.group(1)).strip()


class FormInputParser(HTMLParser):
    """收集 <input name=... value=...>，便于稳健地解析登录表单。"""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.inputs: Dict[str, str] = {}
        self.ids: Dict[str, str] = {}
        self.form_action: Optional[str] = None

    def handle_starttag(self, tag: str, attrs: List[Tuple[str, Optional[str]]]) -> None:
        values = {key.lower(): (value or "") for key, value in attrs}
        if tag.lower() == "form":
            action = values.get("action", "").strip()
            form_id = values.get("id", "").strip()
            # 账号密码表单是 #pwdFromId（新版 IDS），优先采用它。
            if action and (form_id in ("pwdFromId", "loginFromId") or self.form_action is None):
                self.form_action = action
            return
        if tag.lower() != "input":
            return
        name = values.get("name", "").strip()
        input_id = values.get("id", "").strip()
        value = values.get("value", "")
        if name:
            self.inputs[name] = value
        if input_id and value:
            self.ids[input_id] = value


def new_session() -> requests.Session:
    session = requests.Session()
    session.headers.update(
        {
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,"
            "image/webp,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9",
            "User-Agent": DESKTOP_UA,
        }
    )
    return session


def cookie_summary(session: requests.Session) -> str:
    return ", ".join(
        f"{cookie.name}@{cookie.domain}" for cookie in sorted(
            session.cookies, key=lambda item: item.name
        )
    )


def to_wrapped(url: str) -> Optional[str]:
    """把校内直连地址改写成 WebVPN 包装地址；未知主机返回 None。"""
    parts = urlsplit(url)
    path = VPN_PATH_BY_HOST.get(parts.hostname or "")
    if path is None:
        return None
    suffix = parts.path or "/"
    if parts.query:
        suffix = f"{suffix}?{parts.query}"
    return f"{WEBVPN_BASE}{path}{suffix}"


# ---------------------------------------------------------------------------
# 手动跳转跟随（对照 _followIdsRedirectChain；带 WebVPN 的 JS 跳转兜底）
# ---------------------------------------------------------------------------

JS_REDIRECT_PATTERNS = [
    r"""location\.href\s*=\s*['"]([^'"]+)['"]""",
    r"""location\.replace\(\s*['"]([^'"]+)['"]\s*\)""",
    r"""window\.location\s*=\s*['"]([^'"]+)['"]""",
]
JS_COOKIE_PATTERNS = [
    r"""document\.cookie\s*=\s*['"]([^'"]+)['"]""",
]


class HopLogger:
    def __init__(self) -> None:
        self.hops = 0

    def line(self, text: str) -> None:
        log(f"    {text}")


def is_synthetic_js_page(text: str) -> bool:
    """是否是 WebVPN 合成的「JS 跳转/设 cookie 页」。

    业务页面（如强智教务的课表页）里也会出现 `location.href='...'`（会话校验脚本），
    如果无条件跟随，就会把好页面丢掉跳去别处——所以只有「又小又不像业务页面」的
    响应才允许执行 JS 模拟。
    """
    if len(text) > 2000:
        return False
    lowered = text.lower()
    return "<table" not in lowered and "<form" not in lowered


def apply_js_side_effects(session: requests.Session, url: str, text: str) -> Optional[str]:
    """处理 WebVPN 常见的「JS 设 cookie / JS 跳转」响应；返回下一个 URL。"""
    if not is_synthetic_js_page(text):
        return None
    for pattern in JS_COOKIE_PATTERNS:
        for match in re.finditer(pattern, text, re.I):
            pair = match.group(1).split(";")[0].strip()
            if "=" not in pair:
                continue
            name, value = pair.split("=", 1)
            session.cookies.set(name.strip(), value.strip(), domain=WEBVPN_HOST)
            log(f"    [JS] 设置 Cookie：{name.strip()}={mask_secret(value.strip())}")
    for pattern in JS_REDIRECT_PATTERNS:
        match = re.search(pattern, text, re.I)
        if match:
            return urljoin(url, match.group(1))
    return None


def send_with_fallback(
    session: requests.Session,
    method: str,
    url: str,
    *,
    data: Optional[Dict[str, str]],
    headers: Dict[str, str],
    logger: HopLogger,
) -> requests.Response:
    """发一次请求。直连失败（DNS/连接错误）且该主机有 WebVPN 映射时，用包装地址重试。"""
    try:
        return session.request(
            method,
            url,
            data=data if method == "POST" else None,
            headers=headers,
            allow_redirects=False,
            timeout=60,
        )
    except requests.exceptions.RequestException as error:
        wrapped = to_wrapped(url)
        if wrapped is None:
            raise
        logger.line(
            f"   ⚠ 直连失败（{type(error).__name__}），回退到 WebVPN 包装地址：{wrapped}"
        )
        return session.request(
            method,
            wrapped,
            data=data if method == "POST" else None,
            headers=headers,
            allow_redirects=False,
            timeout=60,
        )


def request_follow(
    session: requests.Session,
    method: str,
    url: str,
    *,
    data: Optional[Dict[str, str]] = None,
    referer: Optional[str] = None,
    origin: Optional[str] = None,
    max_hops: int = 15,
    logger: Optional[HopLogger] = None,
) -> requests.Response:
    """逐跳跟随跳转，打印每一跳。

    原则上原样跟随 Location（WebVPN 会把浏览器直连到 ids.njust.edu.cn 去登录，
    改写反而会陷入 /login ↔ /https/… 的死循环）；只有直连真的连不上时才回退到
    WebVPN 包装地址。
    """
    logger = logger or HopLogger()
    current_method = method
    current_url = url
    current_data = data
    current_referer = referer
    current_origin = origin
    response: Optional[requests.Response] = None
    visited: List[str] = []

    for hop in range(max_hops):
        headers: Dict[str, str] = {}
        if current_referer:
            headers["Referer"] = current_referer
        if current_origin:
            headers["Origin"] = current_origin
        if current_method == "POST":
            headers["Content-Type"] = "application/x-www-form-urlencoded"

        response = send_with_fallback(
            session, current_method, current_url, data=current_data, headers=headers,
            logger=logger,
        )
        logger.line(
            f"{hop + 1}. {current_method} {current_url} -> {response.status_code} "
            f"({len(response.content)} bytes)"
        )

        location = response.headers.get("Location", "")
        if response.status_code in (301, 302, 303, 307, 308):
            if not location:
                logger.line("   ⚠ 跳转缺少 Location，停止")
                return response
            next_url = urljoin(current_url, location)
            if next_url in visited:
                logger.line(f"   ⚠ 检测到跳转回路（{next_url}），停止跟随")
                return response
            visited.append(next_url)
            logger.line(f"   ↳ Location: {next_url}")
            if current_method == "POST" and response.status_code in (301, 302, 303):
                current_method = "GET"
                current_data = None
            current_referer = current_url
            current_origin = None
            current_url = next_url
            continue

        content_type = response.headers.get("Content-Type", "")
        if (
            response.status_code == 200
            and "html" in content_type.lower()
            and current_method == "GET"
        ):
            js_next = apply_js_side_effects(session, response.url, response.text)
            if js_next and js_next != current_url:
                logger.line(f"   ↳ JS 跳转: {js_next}")
                current_referer = current_url
                current_url = js_next
                continue
        return response

    logger.line("⚠ 跳转次数过多，停止")
    assert response is not None
    return response


# ---------------------------------------------------------------------------
# 密码加密（对应 _encryptIdsPassword）
# ---------------------------------------------------------------------------

def random_padding(length: int) -> str:
    return "".join(random.choice(PADDING_ALPHABET) for _ in range(length))


def encrypt_ids_password(password: str, salt: str) -> str:
    """AES-CBC/PKCS7，key = pwdEncryptSalt(16B)，IV = 随机 16 字符，明文 = 随机 64 字符 + 密码。"""
    key = salt.encode("utf-8")
    if len(key) != 16:
        raise ValueError(f"pwdEncryptSalt 长度不是 16 字节：{len(key)}")
    iv = random_padding(16).encode("utf-8")
    plaintext = (random_padding(64) + password).encode("utf-8")

    try:
        from Crypto.Cipher import AES  # pycryptodome
        from Crypto.Util.Padding import pad

        cipher = AES.new(key, AES.MODE_CBC, iv)
        return base64.b64encode(cipher.encrypt(pad(plaintext, 16))).decode("ascii")
    except ImportError:
        from cryptography.hazmat.primitives import padding as sym_padding
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

        padder = sym_padding.PKCS7(128).padder()
        padded = padder.update(plaintext) + padder.finalize()
        encryptor = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
        return base64.b64encode(
            encryptor.update(padded) + encryptor.finalize()
        ).decode("ascii")


# ---------------------------------------------------------------------------
# 模拟器凭据读取（复用 App 的本地混淆算法）
# ---------------------------------------------------------------------------

def deobfuscate_credential(stored: Optional[str]) -> Optional[str]:
    if stored is None:
        return None
    if not stored.startswith(CRED_OBFUSCATION_PREFIX):
        return stored
    try:
        mixed = base64.b64decode(stored[len(CRED_OBFUSCATION_PREFIX) :])
        plain = bytes(
            mixed[i] ^ CRED_OBFUSCATION_KEY[i % len(CRED_OBFUSCATION_KEY)]
            for i in range(len(mixed))
        )
        return plain.decode("utf-8")
    except Exception:
        return None


def read_credentials_from_emulator(serial: str) -> Tuple[Optional[str], Optional[str]]:
    adb = os.path.join(
        os.environ.get("LOCALAPPDATA", ""), "Android", "Sdk", "platform-tools", "adb.exe"
    )
    if not os.path.exists(adb):
        adb = "adb"
    prefs_path = f"/data/data/{ANDROID_PACKAGE}/shared_prefs/FlutterSharedPreferences.xml"
    result = subprocess.run(
        [adb, "-s", serial, "shell", f"run-as {ANDROID_PACKAGE} cat {prefs_path}"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode != 0 or "saved_username" not in (result.stdout or ""):
        log(f"    adb 读取失败：{result.stderr.strip() or result.stdout[:200]}")
        return None, None

    import html as html_module

    def read_key(key: str) -> Optional[str]:
        match = re.search(
            rf'<string name="flutter\.{key}">(.*?)</string>', result.stdout, re.S
        )
        return html_module.unescape(match.group(1)) if match else None

    username = deobfuscate_credential(read_key("saved_username"))
    password = deobfuscate_credential(read_key("saved_password"))
    return username, password


# ---------------------------------------------------------------------------
# IDS 登录（一次「登录页 → 提交」）
# ---------------------------------------------------------------------------

class LoginForm:
    def __init__(self, page_url: str, html: str) -> None:
        parser = FormInputParser()
        parser.feed(html)
        self.page_url = page_url
        self.html = html
        self.execution = (parser.inputs.get("execution") or "").strip()
        self.salt = (parser.ids.get("pwdEncryptSalt") or "").strip()
        action = parser.form_action or "/authserver/login"
        self.action_url = urljoin(page_url, action)
        page_query = urlsplit(page_url).query
        action_parts = urlsplit(self.action_url)
        # WebVPN 包装页里的 action 是站内相对路径（丢掉 /https/<hex> 前缀），
        # 这种情况直接回 POST 到页面自身 URL（它的 query 里带着 service）。
        if "/https/" in urlsplit(page_url).path and "/https/" not in action_parts.path:
            self.action_url = page_url
        # 直连页面的表单 action 是 `/authserver/login`（不带查询串），urljoin 会把
        # 页面上的 `?service=...` 丢掉；CAS 必须拿到 service 才能签发票据，否则 500。
        elif (
            page_query
            and not action_parts.query
            and action_parts.path.rstrip("/").endswith("/authserver/login")
        ):
            self.action_url = f"{self.action_url}?{page_query}"
        self.ok = bool(self.execution and self.salt)

    def captcha_check_url(self, username: str) -> str:
        """按登录页所在域拼 checkNeedCaptcha.htl 地址（包装/直连两种情况）。"""
        parts = urlsplit(self.action_url)
        if parts.hostname == WEBVPN_HOST:
            prefix = VPN_PATH_BY_HOST.get("ids.njust.edu.cn", "")
        else:
            prefix = ""
        return (
            f"{parts.scheme}://{parts.netloc}{prefix}/authserver/checkNeedCaptcha.htl"
            f"?username={requests.utils.quote(username)}&_={int(time.time() * 1000)}"
        )

    def captcha_image_url(self) -> str:
        parts = urlsplit(self.action_url)
        if parts.hostname == WEBVPN_HOST:
            prefix = VPN_PATH_BY_HOST.get("ids.njust.edu.cn", "")
        else:
            prefix = ""
        return f"{parts.scheme}://{parts.netloc}{prefix}/authserver/getCaptcha.htl?{int(time.time()*1000)}"


def submit_login(
    session: requests.Session,
    form: LoginForm,
    username: str,
    password: str,
    captcha: str,
    dump_dir: str = "",
) -> requests.Response:
    encrypted = encrypt_ids_password(password, form.salt)
    fields = {
        "username": username,
        "password": encrypted,
        "execution": form.execution,
        "_eventId": "submit",
        "captcha": captcha,
        "lt": "",
        "cllt": "userNameLogin",
        "dllt": "generalLogin",
    }
    parts = urlsplit(form.page_url)
    origin = f"{parts.scheme}://{parts.netloc}"
    log(f"    POST {form.action_url}")
    log(f"    Origin={origin} / cllt=userNameLogin / captcha={'有' if captcha else '无'}")
    return request_follow(
        session,
        "POST",
        form.action_url,
        data=fields,
        referer=form.page_url,
        origin=origin,
    )


def login_round(
    session: requests.Session,
    page_url: str,
    username: str,
    password: str,
    captcha_arg: str,
    dump_dir: str,
    label: str,
) -> Tuple[requests.Response, str]:
    """GET 登录页 → POST 登录 → 返回落地响应与结论（ok / captcha / error / unknown）。"""
    log("")
    log(f"[登录] {label}")
    log(f"    GET {page_url}")
    response = request_follow(session, "GET", page_url, referer=f"{WEBVPN_BASE}/")
    log(f"    落地：HTTP {response.status_code} · {len(response.content)} bytes · "
        f"<title>：{page_title(response.text)}")
    if dump_dir:
        os.makedirs(dump_dir, exist_ok=True)
        path = os.path.join(dump_dir, f"{label}_login_page.html")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(response.text)
        log(f"    已保存：{path}")

    if not has_login_form_markers(response.text):
        return response, "no-form"

    form = LoginForm(response.url, response.text)
    if not form.ok:
        log(f"    ✗ 表单解析失败：execution={bool(form.execution)} salt={bool(form.salt)}")
        return response, "no-form"
    log(f"    execution={form.execution} · pwdEncryptSalt={form.salt} · "
        f"action={form.action_url}")

    captcha = captcha_arg
    try:
        check_url = form.captcha_check_url(username)
        check_response = session.get(
            check_url,
            headers={"Referer": response.url},
            allow_redirects=True,
            timeout=30,
        )
        check_text = check_response.text.replace(" ", "")
        needs = '"isNeed":true' in check_text
        log(f"    checkNeedCaptcha：HTTP {check_response.status_code} · "
            f"isNeed={needs} · {snippet(check_response.text, 120)}")
        if needs and not captcha:
            image_response = session.get(
                form.captcha_image_url(),
                headers={"Referer": response.url},
                timeout=30,
            )
            if dump_dir:
                image_path = os.path.join(dump_dir, "captcha.jpg")
                with open(image_path, "wb") as handle:
                    handle.write(image_response.content)
                log(f"    ⚠ 需要验证码，图片已保存：{image_path}")
            return response, "captcha"
    except Exception as error:  # noqa: BLE001
        log(f"    ⚠ checkNeedCaptcha 异常：{error!r}（继续尝试登录）")

    login_response = submit_login(session, form, username, password, captcha, dump_dir)
    log(f"    落地：HTTP {login_response.status_code} · {login_response.url}")
    log(f"    <title>：{page_title(login_response.text)}")
    if dump_dir:
        path = os.path.join(dump_dir, f"{label}_login_result.html")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(login_response.text)

    if has_login_form_markers(login_response.text):
        tip = form_error_tip(login_response.text)
        log(f"    ✗ 仍是登录页，提示：「{tip or '(空)'}」")
        return login_response, "error"
    if "网上办事服务大厅" in login_response.text:
        return login_response, "ehall2"
    if "wrdvpnisthebest" in login_response.text or WEBVPN_HOST in login_response.url:
        return login_response, "webvpn"
    return login_response, "unknown"


# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="WebVPN 端点登录测试")
    parser.add_argument("--username", default=os.environ.get("NJUST_USERNAME", ""))
    parser.add_argument("--password", default=os.environ.get("NJUST_PASSWORD", ""))
    parser.add_argument(
        "--from-emulator",
        nargs="?",
        const="emulator-5554",
        default=None,
        help="从 Android 模拟器已安装应用的 shared_prefs 里读取账号密码",
    )
    parser.add_argument("--captcha", default="", help="验证码（checkNeedCaptcha 要求时）")
    parser.add_argument(
        "--wid", default="854314618565443662", help="ehall2 ServiceShow 的 wid"
    )
    parser.add_argument(
        "--control-service-id",
        default="854314156332171264",
        help="App 里已知可用的研究生服务 serviceId（对照组）",
    )
    parser.add_argument("--dump-dir", default="", help="把响应体落盘便于复查")
    args = parser.parse_args()

    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    except Exception:
        pass

    username, password = args.username, args.password
    if args.from_emulator is not None:
        log(f"[0] 从模拟器读取已保存凭据（{args.from_emulator}）")
        emu_user, emu_pass = read_credentials_from_emulator(args.from_emulator)
        username = username or emu_user or ""
        password = password or emu_pass or ""
    if not username or not password:
        log("缺少账号或密码：请用 --username/--password、环境变量或 --from-emulator")
        return 2

    log(f"    账号：{mask_secret(username)}（长度 {len(username)}）")
    log(f"    密码：{mask_secret(password)}（长度 {len(password)}，不回显明文）")

    session = new_session()

    # ------------------------------------------------------------------
    # 1. 建立 WebVPN 会话：GET 目标地址 → 被弹到自己门户 → 登录
    # ------------------------------------------------------------------
    log("")
    log("[1] 建立 WebVPN 会话：访问包装的目标地址 → 被门户拦截 → 登录自己门户")
    response, verdict = login_round(
        session,
        IDS_LOGIN_URL,
        username,
        password,
        args.captcha,
        args.dump_dir,
        label="01-webvpn",
    )
    log(f"    结果：{verdict}")
    if verdict in ("captcha", "error", "no-form"):
        log("    ✗ WebVPN 会话建立失败，终止测试")
        return 1

    log("")
    log("[2] 建立 WebVPN 会话后的 Cookie")
    log(f"    {cookie_summary(session)}")

    # ------------------------------------------------------------------
    # 2. 重新访问用户给的目标地址（此时应被代理到真正的 IDS 上游）
    # ------------------------------------------------------------------
    rounds = 0
    while rounds < 3:
        rounds += 1
        if rounds > 1:
            log("")
            log(f"[2.{rounds}] 上游 CAS 仍要求登录（service=ehall2），再登录一轮")
        response = request_follow(
            session, "GET", IDS_LOGIN_URL, referer=f"{WEBVPN_BASE}/"
        )
        log("")
        log(f"[2.{rounds}] GET 目标地址：HTTP {response.status_code} · "
            f"{len(response.content)} bytes · <title>：{page_title(response.text)}")
        log(f"    落地 URL：{response.url}")
        if args.dump_dir:
            path = os.path.join(args.dump_dir, f"02_target_round{rounds}.html")
            os.makedirs(args.dump_dir, exist_ok=True)
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(response.text)
            log(f"    已保存：{path}")
        if not has_login_form_markers(response.text):
            break
        log("    上游仍是登录页 → 提交账号密码")
        response, verdict = login_round(
            session,
            IDS_LOGIN_URL,
            username,
            password,
            args.captcha,
            args.dump_dir,
            label=f"02-round{rounds}",
        )
        log(f"    结果：{verdict}")
        if verdict in ("error", "captcha", "no-form"):
            break

    log("")
    log("[3] 登录后的最终页面")
    log(f"    URL：{response.url}")
    log(f"    <title>：{page_title(response.text)}")
    log(f"    命中「网上办事服务大厅」：{'网上办事服务大厅' in response.text}")
    log(f"    Cookie：{cookie_summary(session)}")

    # ------------------------------------------------------------------
    # 3. ehall2 首页
    # ------------------------------------------------------------------
    log("")
    log("[4] GET ehall2 首页（WebVPN 包装）")
    log(f"    {EHALL2_INDEX_URL}")
    try:
        index_response = request_follow(
            session, "GET", EHALL2_INDEX_URL, referer=response.url
        )
        log(f"    HTTP {index_response.status_code} · {len(index_response.content)} bytes · "
            f"<title>：{page_title(index_response.text)}")
        if args.dump_dir:
            with open(
                os.path.join(args.dump_dir, "04_ehall2_index.html"), "w", encoding="utf-8"
            ) as handle:
                handle.write(index_response.text)
    except Exception as error:  # noqa: BLE001
        log(f"    ✗ 请求失败：{error!r}")

    # ------------------------------------------------------------------
    # 4. ServiceShow（用户给的 wid）
    # ------------------------------------------------------------------
    log("")
    log("[5] GET ServiceShow（WebVPN 包装）")
    ehall2_prefix = f"{WEBVPN_BASE}{VPN_PATH_BY_HOST['ehall2.njust.edu.cn']}"
    candidates = [
        f"{ehall2_prefix}/serviceShow?isMobile=0&serviceId={args.wid}",
        f"{ehall2_prefix}/serviceShow?isMobile=0&wid={args.wid}",
    ]
    if args.control_service_id:
        candidates.append(
            f"{ehall2_prefix}/serviceShow?isMobile=0&serviceId={args.control_service_id}"
        )
    for candidate in candidates:
        log(f"    -> {candidate}")
        try:
            candidate_response = request_follow(
                session, "GET", candidate, referer=EHALL2_INDEX_URL
            )
        except Exception as error:  # noqa: BLE001
            log(f"       ✗ 请求失败：{error!r}")
            continue
        content_type = candidate_response.headers.get("Content-Type", "")
        log(f"       HTTP {candidate_response.status_code} · "
            f"{len(candidate_response.content)} bytes · {content_type}")
        text = candidate_response.text
        if "json" in content_type.lower():
            try:
                log("       JSON：" + json.dumps(
                    json.loads(text), ensure_ascii=False
                )[:1000])
            except Exception:  # noqa: BLE001
                log(f"       原始片段：{snippet(text, 400)}")
        else:
            log(f"       <title>：{page_title(text)}")
            log(f"       片段：{snippet(text)}")
        if args.dump_dir:
            name = f"05_serviceShow_{candidate.rsplit('=', 1)[-1]}.txt"
            with open(os.path.join(args.dump_dir, name), "w", encoding="utf-8") as handle:
                handle.write(text)

    log("")
    log("[6] 完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
