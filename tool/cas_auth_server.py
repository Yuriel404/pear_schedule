#!/usr/bin/env python3
"""本地 CAS 校验服务（调试用）。

职责：接收客户端递来的 CAS service ticket，用**与签发时完全一致的 service**
向 CAS 的 serviceValidate 校验，解析出学号姓名并记录，供调试面板查看。

零第三方依赖（标准库）。只用于验证链路，正式使用前请自行加固。

环境变量：
  CAS_SERVICE   必填，与客户端换票时使用的 service 字符串逐字符一致
  AUTH_TOKEN    可选，设置后所有请求需带 X-Auth-Token 头或 ?token=
  PORT          可选，默认 8099
  CAS_VALIDATE  可选，默认南理工 CAS 校验端点

跑法：
  CAS_SERVICE=https://bkjw.njust.edu.cn/... python tool/cas_auth_server.py
"""

import json
import os
import threading
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CAS_VALIDATE = os.environ.get(
    'CAS_VALIDATE', 'https://ids.njust.edu.cn/authserver/serviceValidate'
)
SERVICE = os.environ.get('CAS_SERVICE', '')
AUTH_TOKEN = os.environ.get('AUTH_TOKEN', '')
PORT = int(os.environ.get('PORT', '8099'))

UA = (
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36'
)

MAX_RECORDS = 100
RECORDS = []
LOCK = threading.Lock()
SEEN_TICKETS = {}


def mask(value, keep=4):
    """保留首尾若干字符，中间打码；长度不足时整体打码。"""
    value = value or ''
    if len(value) <= keep * 2:
        return '*' * len(value)
    return f'{value[:keep]}…{value[-keep:]}'


def validate_ticket(ticket):
    """调用 CAS 校验，返回 (状态, 数据字典)。"""
    started = time.time()
    query = urllib.parse.urlencode({'service': SERVICE, 'ticket': ticket})
    request = urllib.request.Request(
        f'{CAS_VALIDATE}?{query}',
        headers={'User-Agent': UA, 'Cache-Control': 'no-cache'},
    )
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            xml_text = response.read().decode('utf-8', 'replace')
    except Exception as error:  # noqa: BLE001 - 调试服务，任何异常都要展示
        return 'fail', {
            'error': 'CAS_UNREACHABLE',
            'detail': str(error),
            'elapsed_ms': int((time.time() - started) * 1000),
        }

    try:
        root = ET.fromstring(xml_text)
    except ET.ParseError as error:
        return 'fail', {
            'error': 'UNPARSEABLE',
            'detail': str(error),
            'raw': xml_text[:4000],
            'elapsed_ms': int((time.time() - started) * 1000),
        }

    def local_name(tag):
        return tag.rsplit('}', 1)[-1]

    for node in root.iter():
        name = local_name(node.tag)
        if name == 'authenticationSuccess':
            data = {'uid': '', 'name': ''}
            for child in node:
                child_name = local_name(child.tag)
                if child_name == 'user':
                    data['uid'] = (child.text or '').strip()
                elif child_name == 'attributes':
                    for attr in child:
                        attr_name = local_name(attr.tag)
                        if attr_name == 'uid' and not data['uid']:
                            data['uid'] = (attr.text or '').strip()
                        elif attr_name in ('cn', 'userName'):
                            data['name'] = (attr.text or '').strip()
            return 'success', {
                **data,
                'raw': xml_text[:4000],
                'elapsed_ms': int((time.time() - started) * 1000),
            }
        if name == 'authenticationFailure':
            return 'fail', {
                'error': node.attrib.get('code', 'UNKNOWN'),
                'detail': (node.text or '').strip(),
                'raw': xml_text[:4000],
                'elapsed_ms': int((time.time() - started) * 1000),
            }

    return 'fail', {
        'error': 'NO_RESULT',
        'detail': '响应里既没有 success 也没有 failure',
        'raw': xml_text[:4000],
        'elapsed_ms': int((time.time() - started) * 1000),
    }


def add_record(client_ip, ticket, status, data):
    duplicate = ticket in SEEN_TICKETS
    SEEN_TICKETS.setdefault(ticket, time.time())
    record = {
        'time': time.strftime('%H:%M:%S'),
        'ip': client_ip,
        'ticket': mask(ticket, 6),
        'service': SERVICE,
        'status': status,
        'duplicate': duplicate,
        'uid': mask(data.get('uid', ''), 3),
        'name': mask(data.get('name', ''), 1),
        'error': data.get('error', ''),
        'detail': data.get('detail', ''),
        'elapsed_ms': data.get('elapsed_ms', 0),
        'raw': data.get('raw', ''),
    }
    with LOCK:
        RECORDS.insert(0, record)
        del RECORDS[MAX_RECORDS:]
    return record


PAGE = '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<title>CAS 校验调试面板</title>
<style>
 body{font:13px/1.5 -apple-system,"Segoe UI",sans-serif;margin:0;background:#f6f7f9;color:#222}
 header{padding:14px 18px;background:#fff;border-bottom:1px solid #e3e6ea}
 h1{font-size:15px;margin:0 0 6px}
 .svc{font-family:Consolas,monospace;font-size:12px;background:#f0f2f5;padding:6px 8px;border-radius:6px;word-break:break-all}
 table{width:100%;border-collapse:collapse;background:#fff}
 th,td{padding:7px 10px;border-bottom:1px solid #eceff3;text-align:left;font-size:12px;vertical-align:top}
 th{background:#fafbfc;color:#666;font-weight:600}
 .ok{color:#0a7a33}.fail{color:#b3261e}.dup{color:#8a6d00}
 code{font-family:Consolas,monospace}
 details summary{cursor:pointer;color:#06c}
 pre{max-width:520px;white-space:pre-wrap;word-break:break-all;background:#f7f8fa;padding:8px;border-radius:6px;font-size:11px}
 .empty{padding:30px;text-align:center;color:#888}
</style></head><body>
<header>
 <h1>CAS 校验调试面板</h1>
 <div class="svc" id="svc">service = …</div>
</header>
<table><thead><tr>
 <th>时间</th><th>来源</th><th>ticket</th><th>状态</th><th>学号</th><th>姓名</th>
 <th>错误</th><th>耗时</th><th>原始响应</th>
</tr></thead><tbody id="rows"><tr><td colspan="9" class="empty">等待请求…</td></tr></tbody></table>
<script>
const token = new URLSearchParams(location.search).get('token') || '';
async function tick(){
  const r = await fetch('/api/records?token=' + encodeURIComponent(token));
  const data = await r.json();
  document.getElementById('svc').textContent = 'service = ' + data.service;
  const rows = data.records.map(x => {
    const st = x.status === 'success'
      ? '<span class="ok">success' + (x.duplicate ? '（重复票）' : '') + '</span>'
      : '<span class="fail">fail' + (x.duplicate ? '（重复票）' : '') + '</span>';
    const raw = x.raw ? '<details><summary>展开</summary><pre>' +
      x.raw.replace(/[<>&]/g, c => ({'<':'&lt;','>':'&gt;','&':'&amp;'}[c])) + '</pre></details>' : '';
    return '<tr><td>' + x.time + '</td><td>' + x.ip + '</td><td><code>' + x.ticket +
      '</code></td><td>' + st + '</td><td><code>' + x.uid + '</code></td><td>' + x.name +
      '</td><td>' + (x.error || '') + ' ' + (x.detail || '') + '</td><td>' + x.elapsed_ms +
      ' ms</td><td>' + raw + '</td></tr>';
  }).join('');
  document.getElementById('rows').innerHTML = rows ||
    '<tr><td colspan="9" class="empty">等待请求…</td></tr>';
}
tick(); setInterval(tick, 2000);
</script></body></html>
'''


class Handler(BaseHTTPRequestHandler):
    server_version = 'CasProbe/1.0'

    def _authorized(self, query):
        if not AUTH_TOKEN:
            return True
        header = self.headers.get('X-Auth-Token', '')
        if header == AUTH_TOKEN:
            return True
        return query.get('token', [''])[0] == AUTH_TOKEN

    def _json(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):  # noqa: N802 - BaseHTTPRequestHandler 约定
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        if not self._authorized(query):
            self._json(401, {'error': 'unauthorized'})
            return
        if parsed.path == '/':
            body = PAGE.encode('utf-8')
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if parsed.path == '/api/records':
            with LOCK:
                payload = {'service': SERVICE, 'records': list(RECORDS)}
            self._json(200, payload)
            return
        self._json(404, {'error': 'not_found'})

    def do_POST(self):  # noqa: N802
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        if not self._authorized(query):
            self._json(401, {'error': 'unauthorized'})
            return
        if parsed.path != '/api/cas':
            self._json(404, {'error': 'not_found'})
            return
        if not SERVICE:
            self._json(500, {'error': 'CAS_SERVICE_not_configured'})
            return
        length = int(self.headers.get('Content-Length', '0') or '0')
        raw = self.rfile.read(length) if length else b''
        try:
            payload = json.loads(raw.decode('utf-8') or '{}')
        except ValueError:
            self._json(400, {'error': 'invalid_json'})
            return
        ticket = str(payload.get('ticket', '')).strip()
        if not ticket.startswith('ST-'):
            self._json(400, {'error': 'invalid_ticket_format'})
            return
        status, data = validate_ticket(ticket)
        record = add_record(self.client_address[0], ticket, status, data)
        print(
            f"[{record['time']}] {record['ip']} {record['status']} "
            f"ticket={record['ticket']} uid={record['uid']} "
            f"error={record['error']} {record['elapsed_ms']}ms",
            flush=True,
        )
        self._json(200 if status == 'success' else 401, record)

    def log_message(self, fmt, *args):  # 安静一点，日志走 print
        return


def main():
    if not SERVICE:
        print('缺少 CAS_SERVICE 环境变量（必须与客户端换票时的 service 完全一致）')
        return
    print(f'service = {SERVICE}')
    print(f'listen  = http://127.0.0.1:{PORT}/')
    print('POST   /api/cas  {"ticket":"ST-..."}')
    server = ThreadingHTTPServer(('127.0.0.1', PORT), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == '__main__':
    main()
