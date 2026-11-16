#!/usr/bin/env python3
"""本地 WebDAV 测试服务器（零依赖，仅 Python 标准库）。

为梨课程的「WebDAV 备份」功能提供本地联调环境。核心只实现客户端真正用到的
PROPFIND / PUT / GET / DELETE，另外补齐 OPTIONS、HEAD、MKCOL、LOCK/UNLOCK、
COPY / MOVE，方便用桌面客户端或 curl 交叉验证。

用法:
    python tool/webdav_test_server.py
    python tool/webdav_test_server.py --port 9000 --user me --password secret
    python tool/webdav_test_server.py --rfc1123
    python tool/webdav_test_server.py --no-auth

默认账号 test / test123，监听 0.0.0.0，备份目录 <脚本目录>/_webdav_root/backup。

关于 getlastmodified:
    标准 WebDAV 服务器返回 RFC1123（"Mon, 16 Nov 2026 02:00:00 GMT"），但 Dart 的
    DateTime.tryParse 不认这种格式，会返回 null，导致客户端列表退化成按文件名排序。
    因此本服务默认返回 ISO 8601（客户端能解析，时间排序可被真正验证）；
    加 --rfc1123 可切换成真实服务器的行为，用来复现上述回退。
"""

from __future__ import annotations

import argparse
import base64
import email.utils
import os
import shutil
import socket
import sys
import urllib.parse
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

CHUNK_SIZE = 1 << 20

CONTENT_TYPES = {
    ".likecheng": "application/octet-stream",
    ".json": "application/json",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".txt": "text/plain; charset=utf-8",
    ".xml": "application/xml; charset=utf-8",
}


def escape_xml(value: str) -> str:
    return (
        value.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def candidate_ips() -> list[str]:
    """尽力列出可被局域网设备访问的本机地址，192.168.* 优先。"""
    ips: list[str] = []
    try:
        ips = socket.gethostbyname_ex(socket.gethostname())[2]
    except OSError:
        ips = []
    ips = [ip for ip in ips if not ip.startswith("127.") and not ip.startswith("169.254.")]
    ips.sort(key=lambda ip: (not ip.startswith("192.168."), ip))
    return ips


class WebDavHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "LiKeChengWebDavTest/1.0"
    sys_version = ""

    root: Path = Path(".")
    dprefix: str = ""
    username: str = "test"
    password: str = "test123"
    anonymous: bool = False
    rfc1123_dates: bool = False

    # ---------- 基础工具 ----------

    def log_message(self, fmt: str, *args) -> None:  # 关掉默认访问日志
        pass

    def log_request(self, code="-", size="-") -> None:  # 关掉默认访问日志
        pass

    def _log(self, status: int, note: str = "") -> None:
        stamp = datetime.now().strftime("%H:%M:%S")
        suffix = f"  {note}" if note else ""
        print(f"[{stamp}] {self.command:<8} {self.path}  -> {status}{suffix}", flush=True)

    def _send(
        self,
        status: int,
        body: bytes = b"",
        content_type: str = "text/plain; charset=utf-8",
        extra_headers: dict[str, str] | None = None,
        note: str = "",
        head_only: bool = False,
    ) -> None:
        self.send_response(status)
        if status not in (204, 304):
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
        for key, value in (extra_headers or {}).items():
            self.send_header(key, value)
        self.end_headers()
        if body and not head_only and status not in (204, 304):
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass
        self._log(status, note)

    def _authorized(self) -> bool:
        if self.anonymous:
            return True
        header = self.headers.get("Authorization", "")
        if not header.lower().startswith("basic "):
            return False
        try:
            raw = base64.b64decode(header[6:].strip()).decode("utf-8", "replace")
        except (ValueError, TypeError):
            return False
        user, _, password = raw.partition(":")
        return user == self.username and password == self.password

    def _require_auth(self) -> bool:
        if self._authorized():
            return True
        body = b"401 Unauthorized\n"
        # 未读的请求体留在连接里会污染后续请求，直接断连最省事。
        self.close_connection = True
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="WebDAV Test"')
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass
        self._log(401, "认证失败：账号或密码不对")
        return False

    def _read_body(self) -> bytes:
        length = self.headers.get("Content-Length")
        if not length:
            return b""
        try:
            remaining = int(length)
        except ValueError:
            return b""
        chunks = []
        while remaining > 0:
            chunk = self.rfile.read(min(remaining, CHUNK_SIZE))
            if not chunk:
                break
            chunks.append(chunk)
            remaining -= len(chunk)
        return b"".join(chunks)

    # ---------- 路径映射 ----------

    def _segments(self) -> list[str] | None:
        raw = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
        if self.dprefix and raw.startswith(self.dprefix):
            raw = raw[len(self.dprefix):]
        segments = [part for part in raw.split("/") if part not in ("", ".")]
        if any(part == ".." for part in segments) or "\\" in raw:
            return None
        return segments

    def _fs(self, segments: list[str]) -> Path | None:
        target = self.root.joinpath(*segments) if segments else self.root
        try:
            real = Path(os.path.realpath(target))
            base = Path(os.path.realpath(self.root))
        except OSError:
            return None
        if real != base and base not in real.parents:
            return None
        return target

    def _href(self, segments: list[str], is_dir: bool) -> str:
        encoded = "/".join(urllib.parse.quote(part, safe="") for part in segments)
        path = f"{self.dprefix}/{encoded}" if encoded else f"{self.dprefix}/"
        if is_dir and not path.endswith("/"):
            path += "/"
        return path or "/"

    def _date(self, timestamp: float) -> str:
        if self.rfc1123_dates:
            return email.utils.formatdate(timestamp, usegmt=True)
        return datetime.fromtimestamp(timestamp, timezone.utc).strftime(
            "%Y-%m-%dT%H:%M:%SZ"
        )

    # ---------- 响应构造 ----------

    def _response_xml(self, fs: Path, segments: list[str]) -> str:
        try:
            stat = fs.stat()
        except OSError:
            return ""
        is_dir = fs.is_dir()
        href = self._href(segments, is_dir)
        props = [f"<d:displayname>{escape_xml(fs.name or '/')}</d:displayname>"]
        if is_dir:
            props.append("<d:resourcetype><d:collection/></d:resourcetype>")
        else:
            props.append("<d:resourcetype/>")
            props.append(f"<d:getcontentlength>{stat.st_size}</d:getcontentlength>")
        props.append(f"<d:getlastmodified>{self._date(stat.st_mtime)}</d:getlastmodified>")
        if not is_dir:
            ctype = CONTENT_TYPES.get(fs.suffix.lower(), "application/octet-stream")
            props.append(f"<d:getcontenttype>{ctype}</d:getcontenttype>")
        return (
            "<d:response>"
            f"<d:href>{escape_xml(href)}</d:href>"
            "<d:propstat><d:prop>"
            + "".join(props)
            + "</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>"
            "</d:response>"
        )

    # ---------- HTTP 方法 ----------

    def do_OPTIONS(self) -> None:
        if not self._require_auth():
            return
        self._send(
            200,
            b"",
            extra_headers={
                "DAV": "1, 2",
                "MS-Author-Via": "DAV",
                "Allow": "OPTIONS, HEAD, GET, PUT, DELETE, MKCOL, PROPFIND, PROPPATCH, LOCK, UNLOCK, COPY, MOVE",
            },
        )

    def do_PROPFIND(self) -> None:
        if not self._require_auth():
            return
        self._read_body()  # 请求体只是 prop 列表，这里统一返回固定字段
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n")
        fs = self._fs(segments)
        if fs is None:
            return self._send(400, b"bad path\n")
        if not fs.exists():
            return self._send(404, b"not found\n", note="目录/文件不存在")

        depth = (self.headers.get("Depth") or "1").strip().lower()
        items: list[tuple[Path, list[str]]] = [(fs, segments)]
        entries = 0
        if depth != "0" and fs.is_dir():
            for child in sorted(fs.iterdir(), key=lambda item: item.name):
                items.append((child, segments + [child.name]))
                entries += 1

        parts = [self._response_xml(path, path_segments) for path, path_segments in items]
        xml = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<d:multistatus xmlns:d="DAV:">' + "".join(parts) + "</d:multistatus>"
        ).encode("utf-8")
        self._send(
            207,
            xml,
            content_type="application/xml; charset=utf-8",
            note=f"Depth={depth} 子项={entries}",
        )

    def do_PROPPATCH(self) -> None:
        if not self._require_auth():
            return
        self._read_body()
        xml = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<d:multistatus xmlns:d="DAV:"><d:response>'
            f"<d:href>{escape_xml(self.path)}</d:href>"
            "<d:propstat><d:prop/><d:status>HTTP/1.1 403 Forbidden</d:status></d:propstat>"
            "</d:response></d:multistatus>"
        ).encode("utf-8")
        self._send(207, xml, content_type="application/xml; charset=utf-8")

    def do_HEAD(self) -> None:
        self._serve_file(head_only=True)

    def do_GET(self) -> None:
        self._serve_file(head_only=False)

    def _serve_file(self, head_only: bool) -> None:
        if not self._require_auth():
            return
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n", head_only=head_only)
        fs = self._fs(segments)
        if fs is None:
            return self._send(400, b"bad path\n", head_only=head_only)
        if not fs.exists():
            return self._send(404, b"not found\n", note="文件不存在", head_only=head_only)
        if fs.is_dir():
            return self._send(405, b"is a collection\n", head_only=head_only)

        size = fs.stat().st_size
        ctype = CONTENT_TYPES.get(fs.suffix.lower(), "application/octet-stream")
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(size))
        self.send_header("Last-Modified", email.utils.formatdate(fs.stat().st_mtime, usegmt=True))
        self.end_headers()
        if not head_only:
            try:
                with fs.open("rb") as handle:
                    shutil.copyfileobj(handle, self.wfile, CHUNK_SIZE)
            except (BrokenPipeError, ConnectionResetError):
                pass
        self._log(200, f"{size} bytes")

    def do_PUT(self) -> None:
        if not self._require_auth():
            return
        body = self._read_body()
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n")
        fs = self._fs(segments)
        if fs is None:
            return self._send(400, b"bad path\n")
        if fs.is_dir():
            return self._send(405, b"is a collection\n")
        existed = fs.exists()
        fs.parent.mkdir(parents=True, exist_ok=True)
        try:
            fs.write_bytes(body)
        except OSError as error:
            return self._send(507, f"write failed: {error}\n".encode())
        self._send(
            204 if existed else 201,
            b"",
            note=f"{len(body)} bytes, 落到 {fs.relative_to(self.root) if fs != self.root else '.'}",
        )

    def do_DELETE(self) -> None:
        if not self._require_auth():
            return
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n")
        fs = self._fs(segments)
        if fs is None:
            return self._send(400, b"bad path\n")
        if not fs.exists():
            return self._send(404, b"not found\n")
        try:
            if fs.is_dir():
                shutil.rmtree(fs)
            else:
                fs.unlink()
        except OSError as error:
            return self._send(507, f"delete failed: {error}\n".encode())
        self._send(204, b"")

    def do_MKCOL(self) -> None:
        if not self._require_auth():
            return
        self._read_body()
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n")
        fs = self._fs(segments)
        if fs is None:
            return self._send(400, b"bad path\n")
        if fs.exists():
            return self._send(405, b"already exists\n")
        try:
            fs.mkdir(parents=True, exist_ok=True)
        except OSError as error:
            return self._send(507, f"mkcol failed: {error}\n".encode())
        self._send(201, b"")

    def _destination(self) -> Path | None:
        raw = self.headers.get("Destination", "")
        if not raw:
            return None
        path = urllib.parse.unquote(urllib.parse.urlsplit(raw).path)
        if self.dprefix and path.startswith(self.dprefix):
            path = path[len(self.dprefix):]
        segments = [part for part in path.split("/") if part not in ("", ".")]
        if any(part == ".." for part in segments):
            return None
        return self._fs(segments)

    def do_COPY(self) -> None:
        self._transfer(copy=True)

    def do_MOVE(self) -> None:
        self._transfer(copy=False)

    def _transfer(self, copy: bool) -> None:
        if not self._require_auth():
            return
        self._read_body()
        segments = self._segments()
        if segments is None:
            return self._send(400, b"bad path\n")
        src = self._fs(segments)
        dst = self._destination()
        if src is None or dst is None:
            return self._send(400, b"bad destination\n")
        if not src.exists():
            return self._send(404, b"not found\n")
        existed = dst.exists()
        if existed:
            if (self.headers.get("Overwrite") or "T").upper() == "F":
                return self._send(412, b"destination exists\n")
            shutil.rmtree(dst) if dst.is_dir() else dst.unlink()
        dst.parent.mkdir(parents=True, exist_ok=True)
        try:
            shutil.copytree(src, dst) if (copy and src.is_dir()) else (
                shutil.copy2(src, dst) if copy else shutil.move(str(src), str(dst))
            )
        except OSError as error:
            return self._send(507, f"transfer failed: {error}\n".encode())
        self._send(204 if existed else 201, b"")

    def do_LOCK(self) -> None:
        if not self._require_auth():
            return
        self._read_body()
        token = f"opaquelocktoken:{id(self):08x}-likecheng"
        xml = (
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<d:prop xmlns:d="DAV:"><d:lockdiscovery><d:activelock>'
            "<d:locktype><d:write/></d:locktype>"
            "<d:lockscope><d:exclusive/></d:lockscope>"
            "<d:depth>infinity</d:depth><d:timeout>Second-1800</d:timeout>"
            f"<d:locktoken><d:href>{token}</d:href></d:locktoken>"
            "</d:activelock></d:lockdiscovery></d:prop>"
        ).encode("utf-8")
        self._send(
            200,
            xml,
            content_type="application/xml; charset=utf-8",
            extra_headers={"Lock-Token": f"<{token}>"},
            note="假锁（仅兼容桌面客户端挂载）",
        )

    def do_UNLOCK(self) -> None:
        if not self._require_auth():
            return
        self._read_body()
        self._send(204, b"")


def main() -> int:
    parser = argparse.ArgumentParser(description="本地 WebDAV 测试服务器")
    parser.add_argument("--port", type=int, default=8080, help="监听端口，默认 8080")
    parser.add_argument("--host", default="0.0.0.0", help="监听地址，默认 0.0.0.0")
    parser.add_argument("--user", default="test", help="Basic 认证用户名，默认 test")
    parser.add_argument("--password", default="test123", help="Basic 认证密码，默认 test123")
    parser.add_argument("--root", default="", help="数据目录，默认 <脚本目录>/_webdav_root")
    parser.add_argument("--prefix", default="", help="URL 路径前缀，如 /dav，默认无")
    parser.add_argument("--no-auth", action="store_true", help="关闭认证（仅本机调试用）")
    parser.add_argument(
        "--rfc1123",
        action="store_true",
        help="getlastmodified 返回 RFC1123（真实服务器格式，可复现客户端时间解析失败）",
    )
    args = parser.parse_args()

    root = Path(args.root).expanduser().resolve() if args.root else Path(__file__).resolve().parent / "_webdav_root"
    root.mkdir(parents=True, exist_ok=True)
    (root / "backup").mkdir(exist_ok=True)
    # 放一个占位文件，避免空目录在部分客户端里不显示
    marker = root / "backup" / "README.txt"
    if not marker.exists():
        marker.write_text("梨课程 WebDAV 测试目录，备份文件会出现在这里。\n", encoding="utf-8")

    prefix = args.prefix.strip()
    if prefix and not prefix.startswith("/"):
        prefix = "/" + prefix
    prefix = prefix.rstrip("/")

    WebDavHandler.root = root
    WebDavHandler.dprefix = prefix
    WebDavHandler.username = args.user
    WebDavHandler.password = args.password
    WebDavHandler.anonymous = args.no_auth
    WebDavHandler.rfc1123_dates = args.rfc1123

    try:
        server = ThreadingHTTPServer((args.host, args.port), WebDavHandler)
    except OSError as error:
        print(f"端口 {args.port} 启动失败: {error}", flush=True)
        print("换个端口试试，例如 --port 8081", flush=True)
        return 1
    server.daemon_threads = True

    date_mode = "RFC1123（真实服务器格式）" if args.rfc1123 else "ISO 8601"
    print("=" * 62, flush=True)
    print("百度网盘之外，WebDAV 本地测试服务已启动", flush=True)
    print(f"数据目录   {root}", flush=True)
    print(f"时间格式   {date_mode}", flush=True)
    if args.no_auth:
        print("认证       已关闭（--no-auth）", flush=True)
    else:
        print(f"认证       Basic  {args.user} / {args.password}", flush=True)
    print("-" * 62, flush=True)
    print("App 里填写的地址（设置 -> 备份与恢复 -> WebDAV）:", flush=True)
    print(f"  本机 / 桌面端   http://127.0.0.1:{args.port}{prefix}/backup/", flush=True)
    print(f"  Android 模拟器  http://10.0.2.2:{args.port}{prefix}/backup/", flush=True)
    for ip in candidate_ips():
        print(f"  局域网真机      http://{ip}:{args.port}{prefix}/backup/", flush=True)
    print("-" * 62, flush=True)
    print("Ctrl+C 停止", flush=True)
    print("=" * 62, flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止", flush=True)
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
