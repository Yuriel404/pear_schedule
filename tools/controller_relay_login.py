#!/usr/bin/env python3
"""Run the NJUST login flow through a Controller relay session."""

import base64
import json
import os
import random
import re
import sys
import time
import urllib.parse
from html.parser import HTMLParser

import requests
from Crypto.Cipher import AES


IDS = "https://ids.njust.edu.cn/authserver"
PORTAL = "https://ehall2.njust.edu.cn"
SERVICE = PORTAL + "/login"
JW_SERVICE_ID = "854314618565443662"
JW_SSO = "https://bkjw.njust.edu.cn/njlgdx/indexsso.jsp"
JW_SCHEDULE = (
    "https://bkjw.njust.edu.cn/njlgdx/xskb/xskb_list.do"
    "?Ves632DSdyV=NEW_XSD_PYGL"
)
AES_CHARS = "ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678"
USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/131.0.0.0 Safari/537.36"
)


def random_string(length):
    return "".join(random.choice(AES_CHARS) for _ in range(length))


def encrypt_password(password, salt):
    if not salt:
        return password
    if len(salt.encode("utf-8")) != 16:
        raise RelayError("login page returned an invalid password salt")
    padded = random_string(64) + password
    pad_length = 16 - (len(padded.encode("utf-8")) % 16)
    data = padded.encode("utf-8") + bytes([pad_length]) * pad_length
    encrypted = AES.new(
        salt.encode("utf-8"),
        AES.MODE_CBC,
        random_string(16).encode("utf-8"),
    ).encrypt(data)
    return base64.b64encode(encrypted).decode("ascii")


class RelayError(RuntimeError):
    pass


class HiddenInputParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.values = {}

    def handle_starttag(self, tag, attrs):
        if tag.lower() != "input":
            return
        attributes = dict(attrs)
        element_id = attributes.get("id")
        if element_id:
            self.values[element_id] = attributes.get("value", "")


class ControllerRelay:
    def __init__(self, base_url):
        self.base_url = base_url.rstrip("/")
        self.http = requests.Session()
        self.http.trust_env = False
        self._session_data = self._post_session()

    def request(
        self,
        method,
        url,
        headers=None,
        body=None,
        follow_redirects=True,
    ):
        payload = {
            "method": method,
            "url": url,
            "headers": headers or {},
            "followRedirects": follow_redirects,
        }
        if body is not None:
            payload["bodyBase64"] = base64.b64encode(body).decode("ascii")
        response = self.http.post(
            self.base_url + "/__proxy__/request",
            json=payload,
            timeout=120,
        )
        data = self._require_controller_response(response, "relay request")
        try:
            response_body = base64.b64decode(data.get("bodyBase64") or "")
        except ValueError as error:
            raise RelayError("Controller returned invalid response base64") from error
        return {
            "status": data.get("statusCode", 0),
            "headers": data.get("headers") or {},
            "text": response_body.decode("utf-8", errors="replace"),
            "hasActiveLogin": bool(data.get("hasActiveLogin")),
        }

    def session_status(self):
        self._session_data = self._post_session()
        return self._session_data

    def _post_session(self):
        response = self.http.post(
            self.base_url + "/__proxy__/session",
            json={},
            timeout=15,
        )
        return self._require_controller_response(response, "relay session")

    @staticmethod
    def _require_controller_response(response, action):
        try:
            data = response.json()
        except ValueError as error:
            raise RelayError(
                "{} returned HTTP {} without JSON".format(action, response.status_code)
            ) from error
        if response.status_code != 200 or data.get("error"):
            error = data.get("error") or {}
            raise RelayError(
                "{} failed: HTTP {} {}: {}".format(
                    action,
                    response.status_code,
                    error.get("code", "controller_error"),
                    error.get("message", "unknown error"),
                )
            )
        return data


def common_headers():
    return {
        "accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "accept-language": "zh-CN,zh;q=0.9",
        "user-agent": USER_AGENT,
    }


def parse_login_page(html):
    parser = HiddenInputParser()
    parser.feed(html)
    return {
        "execution": parser.values.get("execution", ""),
        "salt": parser.values.get("pwdEncryptSalt", ""),
        "lt": parser.values.get("lt", ""),
    }


def form_body(values):
    return urllib.parse.urlencode(values).encode("utf-8")


def has_login_failure(text):
    return any(
        marker in text
        for marker in (
            "用户名或密码错误",
            "passwordError",
            "authfailure",
            "captchaError",
            "身份验证尝试不受信任",
        )
    )


def main():
    username = os.environ.get("NJUST_USERNAME", "").strip()
    password = os.environ.get("NJUST_PASSWORD", "")
    controller_url = os.environ.get(
        "PROXY_CONTROLLER_URL", "http://127.0.0.1:18080"
    )
    if not username or not password:
        print("NJUST_USERNAME and NJUST_PASSWORD are required", file=sys.stderr)
        return 2

    relay = ControllerRelay(controller_url)
    login_url = IDS + "/login?service=" + urllib.parse.quote(SERVICE, safe="")

    page = relay.request(
        "GET",
        login_url,
        headers=common_headers(),
        follow_redirects=True,
    )
    if page["status"] != 200:
        print("login_page_status={}".format(page["status"]))
        return 1
    context = parse_login_page(page["text"])
    if not context["execution"] or not context["salt"]:
        print("login_page_fields_found=false")
        return 1

    captcha_url = (
        IDS
        + "/checkNeedCaptcha.htl?username="
        + urllib.parse.quote(username, safe="")
        + "&_="
        + str(int(time.time() * 1000))
    )
    captcha_response = relay.request(
        "GET",
        captcha_url,
        headers={
            **common_headers(),
            "accept": "application/json, text/javascript, */*; q=0.01",
            "x-requested-with": "XMLHttpRequest",
            "referer": login_url,
        },
        follow_redirects=True,
    )
    try:
        need_captcha = bool(
            json.loads(captcha_response["text"]).get("isNeed", False)
        )
    except (ValueError, AttributeError) as error:
        raise RelayError("captcha check returned invalid JSON") from error
    print("captcha_required={}".format(str(need_captcha).lower()))
    if need_captcha:
        print("login_status=challenge_required")
        return 3

    encrypted_password = encrypt_password(password, context["salt"])
    login_body = form_body(
        {
            "username": username,
            "password": encrypted_password,
            "passwordText": "",
            "captcha": "",
            "_eventId": "submit",
            "cllt": "userNameLogin",
            "dllt": "generalLogin",
            "lt": context["lt"],
            "execution": context["execution"],
            "rememberMe": "false",
        }
    )
    login_response = relay.request(
        "POST",
        login_url,
        headers={
            **common_headers(),
            "content-type": "application/x-www-form-urlencoded",
            "origin": "https://ids.njust.edu.cn",
            "referer": login_url,
        },
        body=login_body,
        follow_redirects=True,
    )
    if has_login_failure(login_response["text"]):
        print("login_status=rejected")
        return 1
    if 'id="continue"' in login_response["text"]:
        print("login_status=single_session_confirmation_required")
        return 3

    service_response = relay.request(
        "GET",
        PORTAL + "/serviceShow?serviceId=" + JW_SERVICE_ID + "&isMobile=0",
        headers={
            **common_headers(),
            "accept": "application/json, text/javascript, */*; q=0.01",
            "x-requested-with": "XMLHttpRequest",
            "referer": PORTAL + "/default/index.html",
        },
        follow_redirects=True,
    )
    try:
        service_data = json.loads(service_response["text"]).get("data") or {}
    except (ValueError, AttributeError) as error:
        raise RelayError("portal service response returned invalid JSON") from error

    jw_response = relay.request(
        "GET",
        JW_SSO,
        headers={**common_headers(), "referer": PORTAL + "/default/index.html"},
        follow_redirects=True,
    )
    protected = relay.request(
        "GET",
        JW_SCHEDULE,
        headers={**common_headers(), "referer": JW_SSO},
        follow_redirects=True,
    )
    protected_ok = (
        protected["status"] == 200
        and (
            "#kbtable" in protected["text"]
            or "#dataList" in protected["text"]
        )
        and "authserver/login" not in protected["text"]
        and "pwdEncryptSalt" not in protected["text"]
    )
    status = relay.session_status()

    print("login_post_status={}".format(login_response["status"]))
    print("portal_service_status={}".format(service_response["status"]))
    print("jw_sso_status={}".format(jw_response["status"]))
    print("protected_status={}".format(protected["status"]))
    print("protected_login_verified={}".format(str(protected_ok).lower()))
    print(
        "has_active_login={}".format(
            str(bool(status.get("hasActiveLogin"))).lower()
        )
    )
    if not protected_ok:
        print("login_status=not_verified")
        return 1
    print("login_status=active")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except RelayError as error:
        print("relay_error={}".format(error), file=sys.stderr)
        raise SystemExit(1)
