#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""南京理工大学图书馆研讨室（研修小间）客户端。

复用 `tool/cas_webvpn.py` 建立 WebVPN 会话，再走研讨室系统自己的表单登录
（ASP.NET WebForms），把页面上散落的 `Ajax.ashx` 调用整理成方法。

## 系统结构（2026-11-17 实测）

- 入口：`http://202.119.83.29/xabseat/`，校外必须走 WebVPN 包装地址；
- 账号：**校园卡号**，密码独立于 CAS（系统初始密码为空，改过密码的用户需自己输入）；
- 登录：`Login.aspx`，POST `txtUserName` / `txtPassword` / `BtnLogin` + VIEWSTATE；
- 主框架：`Main.aspx`，左侧 TreeView，右侧 iframe（target=rightList）；
- 业务页：`AllAspx/PC_SmallRoom/` 下的 `RoomOrder.aspx`（预约）、
  `OrderManage.aspx`（管理/签退/撤销）、`OrderList.aspx`（历史记录）。

## Ajax 协议（POST `AllAspx/PC_SmallRoom/Ajax.ashx`，参数 `key` 区分动作）

| key | 参数 | 返回 |
| --- | --- | --- |
| `GetRoonStateInfo` | `id`=房间号, `time`=**0~6 的日索引** | 房间名/人数上下限/开放时段/每 10 分钟一段的占用表 |
| `OrderRoomInfo` | `id` | 房间详情（bh/bm/eh/em 开放时间） |
| `OrderRoom` | `id`,`data`=日索引,`btime`,`etime`,`comment`=用途,`uarr`=成员学号逗号分隔 | `{errcode:0}` 成功，否则 `errmsg` |
| `DelUserOrder` | `idlist`=订单 id 逗号分隔 | `"1"` 成功 / `"0"` 失败 |
| `checkout` | 无（服务端按当前会话取进行中的预约） | `{errcode:0}` 成功 |
| `GetMenberList` | `key`字/分页 | 成员搜索结果 |
| `AddOrderMenber` / `DelUserOrder` | 成员增删 | — |

**日索引**很关键：`dtime` 下拉的 value 是 0~6（今天起 7 天），不是日期字符串，
服务端自己按会话里的当天换算。所以跨零点后必须重新拉页面。

## 用法

```bash
export NJUST_USER='922110800724'
export NJUST_CAS_PASSWORD='…'      # CAS（WebVPN 用）
export NJUST_XAB_PASSWORD='…'      # 研讨室系统密码

py -3 tool/xabseat.py rooms                 # 今日全部房间与占用概要
py -3 tool/xabseat.py state --room 2 --day 0
py -3 tool/xabseat.py orders                # 我的预约
```

写操作（预约 / 撤销 / 签退）默认只打印将要发送的参数，加 `--commit` 才真正提交。
"""

from __future__ import annotations

import argparse
import os
import random
import re
import sys
from typing import Dict, List, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cas_webvpn as vpn  # noqa: E402

if hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    except Exception:  # noqa: BLE001
        pass

BASE = "http://202.119.83.29/xabseat"
ROOM_DIR = f"{BASE}/AllAspx/PC_SmallRoom"


def log(message: str = "") -> None:
    print(message, flush=True)


def _hidden(html: str) -> Dict[str, str]:
    return dict(re.findall(r'name="(__[A-Z]+)"[^>]*value="([^"]*)"', html))


class XabSeatClient:
    def __init__(self, session) -> None:
        self.session = session
        self.ajax_url = vpn.wrap_url(f"{ROOM_DIR}/Ajax.ashx")
        self.room_page = vpn.wrap_url(f"{ROOM_DIR}/RoomOrder.aspx")
        self.manage_page = vpn.wrap_url(f"{ROOM_DIR}/OrderManage.aspx")
        self.login_url = vpn.wrap_url(f"{BASE}/Login.aspx")
        self.logged_in = False

    # -- 登录 ---------------------------------------------------------------

    def login(self, username: str, password: str) -> bool:
        page = self.session.get(self.login_url, timeout=60)
        log(f"[XAB] GET Login.aspx → {page.status_code} {len(page.content)}B")
        if "Main.aspx" in page.url:
            log("    ✓ 已有研讨室会话")
            self.logged_in = True
            return True
        fields = _hidden(page.text)
        fields.update(
            {"txtUserName": username, "txtPassword": password, "BtnLogin": "登录"}
        )
        result = self.session.post(
            self.login_url,
            data=fields,
            headers={"Referer": self.login_url},
            timeout=60,
            allow_redirects=True,
        )
        ok = "Main.aspx" in result.url
        log(f"    POST → {result.status_code} · 落地 {result.url.split('?')[0]}")
        log(f"    {'✓ 登录成功' if ok else '✗ 登录失败（密码错？）'}")
        self.logged_in = ok
        return ok

    # -- Ajax ---------------------------------------------------------------

    def _ajax(self, key: str, **fields) -> str:
        payload = {"r": random.random(), "key": key}
        payload.update(fields)
        response = self.session.post(
            self.ajax_url,
            data=payload,
            headers={
                "Referer": self.room_page,
                "Origin": vpn.WEBVPN_BASE,
                "X-Requested-With": "XMLHttpRequest",
            },
            timeout=60,
        )
        if not response.text.strip():
            raise RuntimeError("Ajax 返回空：会话已超时，需要重新登录")
        return response.text

    def state(self, room_id: int, day: int = 0) -> Dict:
        import json

        return json.loads(self._ajax("GetRoonStateInfo", id=room_id, time=day))

    def room_info(self, room_id: int) -> Dict:
        import json

        return json.loads(self._ajax("OrderRoomInfo", id=room_id))

    def find_member(self, code: str) -> Optional[Dict[str, str]]:
        """按学号搜成员。注意返回的是**内部 id**，`OrderRoom` 的 uarr 要的是它，不是学号。"""
        import json

        data = json.loads(self._ajax("SGetMenber", type="1", val=code))
        for item in data.get("ulist", []):
            if item.get("code") == code:
                return item
        return None

    def resolve_members(self, codes: List[str]) -> List[str]:
        ids: List[str] = []
        for code in codes:
            code = code.strip()
            if not code:
                continue
            member = self.find_member(code)
            if member is None:
                raise ValueError(f"找不到成员：{code}")
            ids.append(member["id"])
        return ids

    def rooms(self, day: int = 0) -> List[Dict[str, str]]:
        """解析预约页房间表：返回 [{id, name, tip, max, min, used}]。"""
        page = self.session.get(self.room_page, timeout=60)
        html = page.text
        rows: List[Dict[str, str]] = []
        # 每行：<input type="hidden" name="griDate$ctlNN$hidItem" value="2">
        for match in re.finditer(
            r'name="griDate\$ctl\d+\$hidItem"[^>]*value="(\d+)"', html
        ):
            rows.append({"id": match.group(1)})
        names = re.findall(r'<td class="Tree1_treView_\d+"[^>]*>([^<]*)</td>', html)
        for index, row in enumerate(rows):
            try:
                detail = self.state(int(row["id"]), day)
                row["name"] = detail.get("name", "")
                row["max"] = str(detail.get("maxcount", ""))
                row["min"] = str(detail.get("mincount", ""))
                row["state"] = str(detail.get("state", ""))
                row["tip"] = detail.get("tip", "")
                used = [
                    item for item in detail.get("list", []) if item.get("state") != "0"
                ]
                row["used"] = f"{len(used)}/{len(detail.get('list', []))}"
            except Exception as error:  # noqa: BLE001
                row["name"] = f"(读取失败 {error!r})"
        return rows


def main() -> int:
    parser = argparse.ArgumentParser(description="研讨室预约系统客户端")
    parser.add_argument(
        "command", choices=["rooms", "state", "orders", "member", "order", "cancel", "checkout"]
    )
    parser.add_argument("--room", type=int, default=0)
    parser.add_argument("--day", type=int, default=0, help="0~6，今天起算")
    parser.add_argument("--begin", default="", help="开始时间 HH:MM")
    parser.add_argument("--end", default="", help="结束时间 HH:MM")
    parser.add_argument("--purpose", default="")
    parser.add_argument("--members", default="", help="组员学号，逗号分隔")
    parser.add_argument("--ids", default="", help="订单 id，逗号分隔")
    parser.add_argument("--commit", action="store_true", help="真正提交写操作")
    parser.add_argument("--username", default=os.environ.get("NJUST_USER", ""))
    parser.add_argument("--cas-password", default=os.environ.get("NJUST_CAS_PASSWORD", ""))
    parser.add_argument("--password", default=os.environ.get("NJUST_XAB_PASSWORD", ""))
    args = parser.parse_args()

    if not (args.username and args.cas_password and args.password):
        log("需要 NJUST_USER / NJUST_CAS_PASSWORD（WebVPN） / NJUST_XAB_PASSWORD（研讨室）")
        return 2

    session = vpn.ensure_session(args.username, args.cas_password)
    client = XabSeatClient(session)
    if not client.login(args.username, args.password):
        return 1

    if args.command == "rooms":
        rows = client.rooms(args.day)
        log(f"[房间] 第 {args.day} 天，共 {len(rows)} 间（state: 0=可约 1=需现场登记 2=不可约）")
        for row in rows:
            log(f"    id={row['id']:>3}  {row['name']:<22} 人数 {row['min']}-{row['max']}  "
                f"state={row.get('state', '?')}  占用 {row.get('used', '?')}")
        return 0

    if args.command == "member":
        if not args.members:
            log("member 需要传学号：--members <学号>")
            return 2
        for code in args.members.split(","):
            found = client.find_member(code.strip())
            log(f"    {code} -> {found if found else '未找到'}")
        return 0

    if args.command == "state":
        detail = client.state(args.room, args.day)
        log(f"[{detail.get('name')}] 开放 {detail.get('btime')} ~ {detail.get('etime')}")
        log(f"    人数 {detail.get('mincount')}-{detail.get('maxcount')} · "
            f"整体状态 {detail.get('state')} · 段数 {detail.get('count')}")
        for item in detail.get("list", []):
            flag = "空闲" if item.get("state") == "0" else f"占用({item.get('state')})"
            log(f"    {item.get('code')}  {flag}")
        return 0

    if args.command == "orders":
        page = client.session.get(client.manage_page, timeout=60)
        text = re.sub(r"<[^>]+>", "|", page.text)
        cells = [item.strip() for item in text.split("|") if item.strip()]
        log(f"[预约管理] HTTP {page.status_code} · {len(page.content)}B")
        log("    关键列：" + " | ".join(cells[:40]))
        return 0

    # 写操作：默认只打印参数
    payload: Dict[str, object] = {}
    if args.command == "order":
        if not (args.room and args.begin and args.end and args.purpose):
            log("order 需要 --room/--begin/--end/--purpose")
            return 2
        if not args.members:
            log("order 还需要 --members（组员学号，逗号分隔；人数下限见 state 输出）")
            return 2
        try:
            member_ids = client.resolve_members(args.members.split(","))
        except ValueError as error:
            log(f"    ✗ {error}")
            return 2
        # uarr 要的是成员内部 id，不是学号——这一步最容易搞错。
        log(f"    uarr 解析：{args.members} -> {','.join(member_ids)}")
        payload = {
            "key": "OrderRoom", "id": args.room, "data": args.day,
            "btime": args.begin, "etime": args.end,
            "comment": args.purpose, "uarr": ",".join(member_ids),
        }
    elif args.command == "cancel":
        if not args.ids:
            log("cancel 需要 --ids（订单 id，逗号分隔）")
            return 2
        payload = {"key": "DelUserOrder", "idlist": args.ids}
    else:
        payload = {"key": "checkout"}

    log("[写操作] 将要发送：" + str(payload))
    if not args.commit:
        log("    （只打印参数；确认无误后加 --commit 才真正提交）")
        return 0
    result = client._ajax(str(payload.pop("key")), **payload)
    log(f"    返回：{result[:400]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
