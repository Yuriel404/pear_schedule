#!/usr/bin/env python3
"""客户端探测：截取 CAS 票据并转发给本地 auth 服务，验证整条链路。

跑之前先启动 tool/cas_auth_server.py，并保证两边的 CAS_SERVICE 完全一致。

环境变量：
  CASTGC      必填，CAS 的 TGT 会话 Cookie 值
  CAS_SERVICE 必填，换票用的 service（与 auth 服务配置一致）
  AUTH_URL    可选，默认 http://127.0.0.1:8099/api/cas
  AUTH_TOKEN  可选，与 auth 服务一致

流程：
  1. 带 CASTGC 请求 CAS 登录入口，不跟随重定向，从 Location 取 ticket
  2. 把 ticket 交给本地 auth 服务，看它能否校验出学号
  3. 同一张票再交一次，确认一次性
  4. 另取一张票，用错误的 service 直接向 CAS 校验，确认服务不匹配会失败
"""

import http.client
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8')

CAS_HOST = 'ids.njust.edu.cn'
CAS_LOGIN_PATH = '/authserver/login'
CAS_VALIDATE = 'https://ids.njust.edu.cn/authserver/serviceValidate'
UA = (
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36'
)

SERVICE = os.environ.get('CAS_SERVICE', '')
CASTGC = os.environ.get('CASTGC', '')
AUTH_URL = os.environ.get('AUTH_URL', 'http://127.0.0.1:8099/api/cas')
AUTH_TOKEN = os.environ.get('AUTH_TOKEN', '')


def fetch_ticket():
    """向 CAS 换票，只读 302 的 Location，绝不跟随重定向。"""
    connection = http.client.HTTPSConnection(CAS_HOST, 443, timeout=20)
    path = CAS_LOGIN_PATH + '?' + urllib.parse.urlencode({'service': SERVICE})
    connection.request(
        'GET',
        path,
        headers={'Cookie': f'CASTGC={CASTGC}', 'User-Agent': UA},
    )
    response = connection.getresponse()
    location = response.getheader('Location') or ''
    body = response.read()
    connection.close()

    if response.status != 302:
        raise RuntimeError(
            f'CAS 没有返回 302（HTTP {response.status}，{len(body)} 字节），'
            'TGT 可能已失效，或 CASTGC 没带上'
        )
    ticket = urllib.parse.parse_qs(
        urllib.parse.urlparse(location).query
    ).get('ticket', [''])[0]
    if not ticket.startswith('ST-'):
        raise RuntimeError(f'Location 里没有 ticket：{location}')
    return ticket


def post_to_auth(ticket):
    payload = json.dumps({'ticket': ticket}).encode('utf-8')
    headers = {'Content-Type': 'application/json'}
    if AUTH_TOKEN:
        headers['X-Auth-Token'] = AUTH_TOKEN
    request = urllib.request.Request(AUTH_URL, data=payload, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, json.loads(response.read().decode('utf-8'))
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read().decode('utf-8'))


def validate_with(service, ticket):
    query = urllib.parse.urlencode({'service': service, 'ticket': ticket})
    request = urllib.request.Request(
        f'{CAS_VALIDATE}?{query}', headers={'User-Agent': UA}
    )
    with urllib.request.urlopen(request, timeout=8) as response:
        return response.read().decode('utf-8', 'replace')


def summarize(body):
    keys = ('ticket', 'status', 'uid', 'name', 'error', 'detail', 'duplicate',
            'elapsed_ms')
    return {key: body.get(key) for key in keys if key in body}


def main():
    if not CASTGC or not SERVICE:
        print('需要 CASTGC 与 CAS_SERVICE 环境变量')
        return

    print(f'service = {SERVICE}')
    print(f'auth    = {AUTH_URL}')

    print('\n[1] 截取票据')
    ticket = fetch_ticket()
    print(f'    票 {ticket[:12]}…（未跟随重定向，票未被使用）')

    print('\n[2] 交给 auth 服务校验')
    code, body = post_to_auth(ticket)
    print(f'    HTTP {code} → {json.dumps(summarize(body), ensure_ascii=False)}')

    print('\n[3] 同一张票再交一次（验证一次性）')
    code, body = post_to_auth(ticket)
    print(f'    HTTP {code} → {json.dumps(summarize(body), ensure_ascii=False)}')

    print('\n[4] 另取一张票，用错误的 service 直接问 CAS')
    second = fetch_ticket()
    xml = validate_with('https://bbs.test.com/cas/callback', second)
    failed = 'authenticationFailure' in xml
    detail = xml[xml.find('authenticationFailure'):][:200].replace('\n', ' ')
    print(f'    失败={failed} → {detail}')


if __name__ == '__main__':
    main()
