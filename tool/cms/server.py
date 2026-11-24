"""本地 headless CMS：管理 App 从 CDN 拉取的 6 份内容 JSON。

启动：
    py -3 tool/cms/server.py --port 8765

路由：
    GET  /                  管理首页
    GET  /edit/<name>       编辑某一份
    POST /save/<name>       保存（表单字段 text）
    GET  /api/<name>        对外读取，返回 JSON 原文
    GET  /api               清单

数据放在同目录 data/，保存前把旧内容写成 <name>.json.bak。
只监听 127.0.0.1，不提供鉴权，不要暴露到公网。
"""

from __future__ import annotations

import argparse
import html
import json
import os
import shutil
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, quote, unquote, urlparse

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DATA = HERE / "data"

ITEMS = {
    "package_info": {
        "seed": ROOT / "release" / "package_info.json",
        "check": lambda d: _require(d, {"version": str, "versionCode": int}),
    },
    "notice": {
        "seed": ROOT / "release" / "notice.json",
        "check": lambda d: _require(d, {"items": list}),
    },
    "semester_dates": {
        "seed": ROOT / "release" / "semester_dates.json",
        "check": lambda d: _require(d, {"semesters": list}),
    },
    "common_links": {
        "seed": None,
        "check": lambda d: _require(d, {"version": int, "groups": list}),
    },
    "credits": {
        "seed": None,
        "check": lambda d: _require(d, {"version": int, "sections": list}),
    },
    "feature_flags": {
        "seed": ROOT / "release" / "feature_flags.json",
        "check": lambda d: _require(d, {}, allow_any=True),
    },
}

EMPTY = {
    "common_links": {"version": 1, "groups": []},
    "credits": {"version": 1, "sections": []},
}


def _require(data: object, fields: dict, allow_any: bool = False) -> str | None:
    if not isinstance(data, dict):
        return "根节点必须是对象"
    if allow_any:
        return None
    for key, expected in fields.items():
        if key not in data:
            return f"缺少 {key}"
        value = data[key]
        if expected is int and isinstance(value, bool):
            return f"{key} 必须是整数"
        if not isinstance(value, expected):
            return f"{key} 类型不对"
    return None


def init_data() -> None:
    DATA.mkdir(parents=True, exist_ok=True)
    for name, item in ITEMS.items():
        target = DATA / f"{name}.json"
        if target.exists():
            continue
        seed = item["seed"]
        if seed is not None and seed.is_file():
            shutil.copyfile(seed, target)
        else:
            target.write_text(
                json.dumps(EMPTY[name], ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )


def read_raw(name: str) -> str:
    return (DATA / f"{name}.json").read_text(encoding="utf-8")


def write_raw(name: str, text: str) -> None:
    target = DATA / f"{name}.json"
    backup = DATA / f"{name}.json.bak"
    if target.exists():
        shutil.copyfile(target, backup)
    tmp = DATA / f"{name}.json.tmp"
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, target)


def page(title: str, body: str) -> bytes:
    doc = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<style>
body {{ font: 14px/1.6 system-ui, sans-serif; margin: 0 auto; padding: 32px 20px; max-width: 860px; color: #222; }}
h1 {{ font-size: 20px; margin: 0 0 20px; }}
a {{ color: #4a3fb5; }}
ul {{ list-style: none; padding: 0; }}
li {{ border: 1px solid #ddd; border-radius: 8px; padding: 12px 16px; margin-bottom: 8px; }}
textarea {{ width: 100%; min-height: 60vh; box-sizing: border-box; font: 13px/1.5 ui-monospace, monospace; padding: 12px; }}
button {{ padding: 8px 20px; cursor: pointer; }}
.msg {{ padding: 10px 12px; background: #f2f0ff; border-radius: 6px; margin-bottom: 12px; }}
.err {{ background: #fff0f0; }}
small {{ color: #666; }}
</style>
</head>
<body>
{body}
</body>
</html>
"""
    return doc.encode("utf-8")


def index_page() -> bytes:
    rows = []
    for name in ITEMS:
        path = DATA / f"{name}.json"
        size = path.stat().st_size if path.exists() else 0
        rows.append(
            f'<li><a href="/edit/{name}">{html.escape(name)}.json</a> '
            f"<small>{size} B</small></li>"
        )
    body = "<h1>JSON 内容管理</h1><ul>" + "".join(rows) + "</ul>"
    return page("JSON 内容管理", body)


def edit_page(name: str, raw: str, message: str = "", is_error: bool = False) -> bytes:
    msg = ""
    if message:
        cls = "msg err" if is_error else "msg"
        msg = f'<div class="{cls}">{html.escape(message)}</div>'
    body = f"""<h1>{html.escape(name)}.json</h1>
{msg}
<form method="post" action="/save/{name}">
<textarea name="text" spellcheck="false">{html.escape(raw)}</textarea>
<p><button type="submit">保存</button> <a href="/">返回</a></p>
</form>
"""
    return page(f"{name}.json", body)


class Handler(BaseHTTPRequestHandler):
    server_version = "CmsHttp/1.0"

    def _send(self, code: int, body: bytes, content_type: str) -> None:
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(body)

    def _html(self, code: int, body: bytes) -> None:
        self._send(code, body, "text/html; charset=utf-8")

    def _text(self, code: int, text: str) -> None:
        self._send(code, text.encode("utf-8"), "text/plain; charset=utf-8")

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        path = unquote(parsed.path)
        if path == "/":
            self._html(200, index_page())
            return
        if path == "/api":
            body = json.dumps(list(ITEMS), ensure_ascii=False).encode("utf-8")
            self._send(200, body, "application/json; charset=utf-8")
            return
        if path.startswith("/api/"):
            name = path[len("/api/") :]
            if name not in ITEMS:
                self._text(404, "unknown name")
                return
            self._send(200, read_raw(name).encode("utf-8"), "application/json; charset=utf-8")
            return
        if path.startswith("/edit/"):
            name = path[len("/edit/") :]
            if name not in ITEMS:
                self._text(404, "unknown name")
                return
            self._html(200, edit_page(name, read_raw(name)))
            return
        self._text(404, "not found")

    def do_POST(self) -> None:
        parsed = urlparse(self.path)
        path = unquote(parsed.path)
        if not path.startswith("/save/"):
            self._text(404, "not found")
            return
        name = path[len("/save/") :]
        if name not in ITEMS:
            self._text(404, "unknown name")
            return
        length = int(self.headers.get("Content-Length", "0"))
        raw_body = self.rfile.read(length).decode("utf-8")
        form = parse_qs(raw_body, keep_blank_values=True)
        text = form.get("text", [""])[0]
        try:
            data = json.loads(text)
        except json.JSONDecodeError as error:
            self._html(400, edit_page(name, text, f"JSON 解析失败：{error.msg}", True))
            return
        problem = ITEMS[name]["check"](data)
        if problem:
            self._html(400, edit_page(name, text, problem, True))
            return
        normalized = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
        write_raw(name, normalized)
        self.send_response(303)
        self.send_header("Location", f"/edit/{quote(name)}?saved=1")
        self.end_headers()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    init_data()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"serving http://{args.host}:{args.port}/", file=sys.stderr)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
