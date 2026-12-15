#!/usr/bin/env python3
"""生成随包分发的第三方组件清单：THIRD-PARTY-NOTICES.md。

覆盖四类来源，全部读本机已装好的东西，不联网：
  1. Dart / Flutter 运行时依赖：`pubspec.lock` + 各包 LICENSE
  2. Android 原生依赖：`gradlew :app:dependencies` 解析结果（存于 tool/android_deps.json）
  3. 服务端 / 工具的子项目依赖：`package.json` + `package-lock.json` + node_modules
  4. Go：`go.mod` 的 require 段（本项目三个服务都只用标准库）

许可证全文不抄进 Markdown：Flutter 构建会把依赖 LICENSE 汇总进产物 `NOTICES`，
Android 库的许可声明在各库 POM/AAR 中；本文件只做索引。

用法：
    python tool/gen_third_party_notices.py                  # 生成
    python tool/gen_third_party_notices.py --check          # 校验是否过期（CI 用）
    python tool/gen_third_party_notices.py --scan-android   # 刷新 Android 依赖快照
"""

from __future__ import annotations

import glob
import json
import os
import re
import subprocess
import sys
from datetime import date

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NOTICES = os.path.join(ROOT, "THIRD-PARTY-NOTICES.md")
ANDROID_DEPS = os.path.join(ROOT, "tool", "android_deps.json")

BUILD_ONLY = {"hooks", "code_assets", "record_use"}
SDK_PACKAGES = {"flutter", "flutter_localizations", "flutter_test", "sky_engine", "flutter_web_plugins"}

LICENSE_FILES = ["LICENSE", "LICENSE.md", "LICENSE.txt", "LICENCE", "COPYING"]
BODY_MARKERS = [
    "Redistribution and use in source and binary forms",
    "Permission is hereby granted, free of charge",
    "Apache License",
    "Mozilla Public License",
    "GNU LESSER GENERAL PUBLIC LICENSE",
    "GNU GENERAL PUBLIC LICENSE",
]
FINGERPRINTS = [
    ("BSD-3-Clause", r"redistribution and use in source and binary forms[\s\S]{0,900}?neither the name"),
    ("BSD-2-Clause", r"redistribution and use in source and binary forms"),
    ("Apache-2.0", r"apache license\s*\n?\s*version 2\.0"),
    ("MIT", r"permission is hereby granted, free of charge"),
    ("MPL-2.0", r"mozilla public license\s*(?:version|v\.)\s*2\.0"),
]

# Android 侧的许可证按发布方归类：同一组织发布的工件许可一致，逐个解析 AAR 里的
# LICENSE 既不完整（多数 AAR 不带）也不稳定，这里按 Maven 组名归属并在文档里写明依据。
ANDROID_GROUP_LICENSES = [
    ("androidx.", "Apache-2.0"),
    ("com.google.", "Apache-2.0"),
    ("org.jetbrains", "Apache-2.0"),
    ("org.jspecify", "Apache-2.0"),
    ("org.apache.tika", "Apache-2.0"),
    ("commons-io", "Apache-2.0"),
    ("com.squareup.okio", "Apache-2.0"),
    ("com.getkeepsafe.relinker", "Apache-2.0"),
    ("org.slf4j", "MIT"),
    ("io.flutter", "BSD-3-Clause"),
]


def read_text(path: str) -> str:
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def parse_dep_block(text: str, key: str = "dependencies") -> dict[str, str]:
    deps: dict[str, str] = {}
    inside = False
    for line in text.replace("\r\n", "\n").split("\n"):
        if re.match(r"^%s:\s*$" % re.escape(key), line):
            inside = True
            continue
        if not inside:
            continue
        if line and not line.startswith((" ", "\t", "#")):
            break
        m = re.match(r"^  ([A-Za-z_]\w*):\s*(.*)$", line)
        if m:
            deps[m.group(1)] = m.group(2).strip()
    return deps


# ------------------------------------------------------------------ Dart


def scan_dart():
    pubspec = read_text(os.path.join(ROOT, "pubspec.yaml"))
    lock = read_text(os.path.join(ROOT, "pubspec.lock"))

    versions: dict[str, str] = {}
    kinds: dict[str, str] = {}
    current = None
    for line in lock.split("\n"):
        header = re.match(r"^  (\S+):$", line)
        if header:
            current = header.group(1)
            continue
        if not current:
            continue
        m = re.match(r"^    dependency: \"?([\w ]+)\"?$", line)
        if m:
            kinds[current] = m.group(1)
        m = re.match(r"^    version: \"?([^\"]*)\"?$", line)
        if m:
            versions[current] = m.group(1)

    installed: dict[str, str] = {}
    config = json.loads(read_text(os.path.join(ROOT, ".dart_tool", "package_config.json")))
    for entry in config["packages"]:
        uri = entry["rootUri"]
        path = uri[len("file:///"):] if uri.startswith("file:///") else uri
        installed[entry["name"]] = os.path.normpath(path.replace("/", os.sep))

    graph: dict[str, set[str]] = {}
    for name, path in installed.items():
        p = os.path.join(path, "pubspec.yaml")
        graph[name] = set(parse_dep_block(read_text(p)).keys()) if os.path.isfile(p) else set()

    seen: set[str] = set()
    queue = [name for name in parse_dep_block(pubspec) if name in installed]
    while queue:
        name = queue.pop()
        if name in seen:
            continue
        seen.add(name)
        queue.extend(d for d in graph.get(name, ()) if d in installed and d not in seen and d not in BUILD_ONLY)

    def row(name: str) -> dict:
        return {
            "name": name,
            "version": versions.get(name, ""),
            "license": license_of(installed[name]),
            "url": f"https://pub.dev/packages/{name}",
        }

    names = sorted(n for n in installed if n not in SDK_PACKAGES and n != "njust_schedule")
    runtime = [row(n) for n in names if n in seen]
    dev = [row(n) for n in names if n not in seen]
    return runtime, dev


def license_of(directory: str) -> str:
    path = next((os.path.join(directory, f) for f in LICENSE_FILES if os.path.isfile(os.path.join(directory, f))), None)
    if not path:
        return "NOASSERTION"
    text = read_text(path).replace("\r\n", "\n")
    index = None
    for marker in BODY_MARKERS:
        m = re.search(re.escape(marker), text, re.I)
        if m and (index is None or m.start() < index):
            index = m.start()
    body = text[index:] if index is not None else text
    best = None
    for license_id, pattern in FINGERPRINTS:
        m = re.search(pattern, body, re.I)
        if m and (best is None or m.start() < best[0]):
            best = (m.start(), license_id)
    return best[1] if best else "NOASSERTION"


# ---------------------------------------------------------------- Android


def android_license(group: str) -> str:
    for prefix, license_id in ANDROID_GROUP_LICENSES:
        if group.startswith(prefix):
            return license_id
    return "NOASSERTION"


def scan_android() -> dict:
    """跑一次 gradle 依赖解析，把结果存成快照；需要 Android 工具链与本地缓存。"""
    gradlew = os.path.join(ROOT, "android", "gradlew.bat")
    result = subprocess.run(
        [gradlew, ":app:dependencies", "--configuration", "releaseRuntimeClasspath", "--offline", "--console=plain"],
        cwd=os.path.join(ROOT, "android"),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode != 0:
        raise SystemExit("gradle 解析失败，保留旧快照：\n" + (result.stderr or result.stdout)[-2000:])

    pattern = re.compile(r"([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-]+):([A-Za-z0-9_.+\-]+)(?:\s*->\s*([A-Za-z0-9_.+\-]+))?")
    modules: dict[tuple[str, str], str] = {}
    for line in result.stdout.split("\n"):
        if "(c)" in line:
            continue
        m = pattern.search(line)
        if not m:
            continue
        group, artifact, version, resolved = m.groups()
        if group == "project":
            continue
        modules[(group, artifact)] = resolved or version

    rows = [
        {"group": group, "artifact": artifact, "version": version, "license": android_license(group)}
        for (group, artifact), version in sorted(modules.items())
    ]
    snapshot = {
        "source": "android/gradlew :app:dependencies --configuration releaseRuntimeClasspath --offline",
        "generated": date.today().isoformat(),
        "modules": rows,
    }
    with open(ANDROID_DEPS, "w", encoding="utf-8", newline="\n") as f:
        json.dump(snapshot, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"wrote {os.path.relpath(ANDROID_DEPS, ROOT)}：{len(rows)} 个 Android 模块")
    return snapshot


def load_android() -> dict | None:
    if not os.path.isfile(ANDROID_DEPS):
        return None
    return json.loads(read_text(ANDROID_DEPS))


# -------------------------------------------------------------------- npm


def scan_npm() -> tuple[list[dict], list[dict]]:
    prod: list[dict] = []
    dev: list[dict] = []
    for project in ("subprojects/announce-platform", "subprojects/cf-proxy"):
        base = os.path.join(ROOT, project)
        pkg_path = os.path.join(base, "package.json")
        if not os.path.isfile(pkg_path):
            continue
        meta = json.loads(read_text(pkg_path))
        lock: dict[str, dict] = {}
        lock_path = os.path.join(base, "package-lock.json")
        if os.path.isfile(lock_path):
            lock = json.loads(read_text(lock_path)).get("packages", {})

        def describe(deps: dict, bucket: list[dict]) -> None:
            for name in sorted(deps):
                info = lock.get(f"node_modules/{name}", {})
                version = info.get("version", "")
                license_id = info.get("license", "")
                module_dir = os.path.join(base, "node_modules", name)
                pkg_json = os.path.join(module_dir, "package.json")
                if os.path.isfile(pkg_json):
                    installed = json.loads(read_text(pkg_json))
                    version = installed.get("version", version)
                    license_id = installed.get("license") or license_id
                bucket.append(
                    {
                        "name": name,
                        "version": version,
                        "license": license_id or "NOASSERTION",
                        "url": f"https://www.npmjs.com/package/{name}",
                        "where": os.path.basename(project),
                    }
                )

        describe(meta.get("dependencies", {}), prod)
        describe(meta.get("devDependencies", {}), dev)
    return prod, dev


# --------------------------------------------------------------------- Go


def scan_go() -> list[dict]:
    rows: list[dict] = []
    for go_mod in glob.glob(os.path.join(ROOT, "**", "go.mod"), recursive=True):
        if any(seg in go_mod for seg in (".agents", "node_modules", ".tools", "build")):
            continue
        text = read_text(go_mod)
        requires = re.findall(r"^\s*([\w.\-]+\.[\w]+/[^\s]+)\s+(v[\w.\-+]+)", text, re.M)
        for module, version in requires:
            rows.append(
                {
                    "name": module,
                    "version": version,
                    "license": "NOASSERTION",
                    "url": f"https://{module.split('/')[0]}/{module}",
                    "where": os.path.relpath(os.path.dirname(go_mod), ROOT),
                }
            )
    return rows


# ------------------------------------------------------------------- 渲染


def md_table(header: list[str], rows: list[list[str]]) -> list[str]:
    out = ["| " + " | ".join(header) + " |", "| " + " | ".join(["---"] * len(header)) + " |"]
    out.extend("| " + " | ".join(cell) + " |" for cell in rows)
    return out


def render(runtime, dev, npm_prod, npm_dev, go_rows, android: dict | None, app_version: str) -> str:
    modules = (android or {}).get("modules", [])
    flutter_modules = [m for m in modules if m["group"] == "io.flutter"]
    android_modules = [m for m in modules if m["group"] != "io.flutter"]

    lines = [
        "# 第三方组件清单",
        "",
        f"梨课程（南京理工大学课程表）v{app_version}。本文件是随包分发的第三方组件索引，"
        "由 `tool/gen_third_party_notices.py` 生成，勿手工编辑。",
        "",
        f"覆盖四类来源：应用 Dart/Flutter 运行时（{len(runtime)}）、应用 Android 原生（{len(android_modules)}）、"
        f"服务端与工具链、开发与构建期依赖（Dart {len(dev)} + npm {len(npm_dev)}）。"
        "前两类随安装包分发，后两类不随包分发，分节列出以免混淆。",
        "",
        "许可证全文不在此处重复：Flutter 构建会把 Dart 依赖的 LICENSE 汇总进产物 `NOTICES`"
        "（Web 端位于 `assets/NOTICES`）；Android 库的许可声明随各库 POM/AAR 分发；"
        "应用内「关于 → 开源许可」读的是同一份 Flutter 数据。",
        "",
        "```powershell",
        "flutter pub get",
        "python tool/gen_third_party_notices.py",
        "python tool/gen_third_party_notices.py --check    # CI 校验是否为最新",
        "```",
        "",
        f"## 一、应用：Dart / Flutter 运行时依赖（{len(runtime)} 个，随包分发）",
        "",
    ]
    lines.extend(md_table(["组件", "版本", "许可证", "地址"], [[r["name"], r["version"], r["license"], f"<{r['url']}>"] for r in runtime]))

    lines.extend(
        [
            "",
            f"## 二、应用：Android 原生依赖（{len(android_modules)} 个，随包分发）",
            "",
        ]
    )
    if android is None:
        lines.append("尚未生成快照。运行 `python tool/gen_third_party_notices.py --scan-android` 后重新生成本文件。")
    elif not android_modules:
        lines.append("未解析到第三方 Android 模块。")
    else:
        lines.append(
            "由 `gradlew :app:dependencies --configuration releaseRuntimeClasspath` 解析"
            f"（快照生成于 {android.get('generated', '未知')}），已按 Gradle 解析后的版本列出。"
            "许可证按发布方归属：`androidx.*`、`com.google.*`、"
            "`org.jetbrains*`、`org.jspecify`、`org.apache.tika`、`commons-io`、`com.squareup.okio`、"
            "`com.getkeepsafe.relinker` 为 Apache-2.0，`org.slf4j` 为 MIT。"
        )
        lines.append("")
        lines.extend(
            md_table(
                ["模块", "版本", "许可证"],
                [[f"{m['group']}:{m['artifact']}", m["version"], m["license"]] for m in android_modules],
            )
        )
        if flutter_modules:
            lines.extend(
                [
                    "",
                    f"另有 {len(flutter_modules)} 个 `io.flutter` 引擎 AAR（BSD-3-Clause，"
                    f"按 ABI 拆分：{'、'.join(sorted(m['artifact'] for m in flutter_modules))}），"
                    "其许可文本同样收录在 `NOTICES`。",
                ]
            )

    lines.extend(
        [
            "",
            f"## 三、服务端与工具链（不随包分发）",
            "",
            "这些组件只用于独立部署的子项目或开发脚本，不进入应用安装包：",
            "",
        ]
    )
    if npm_prod:
        lines.append(f"**npm 生产依赖**（{len(npm_prod)} 个）：")
        lines.append("")
        lines.extend(
            md_table(
                ["组件", "版本", "许可证", "所属子项目"],
                [[r["name"], r["version"], r["license"], r["where"]] for r in npm_prod],
            )
        )
        lines.append("")
    if go_rows:
        lines.append(f"**Go 模块**（{len(go_rows)} 个）：")
        lines.append("")
        lines.extend(
            md_table(
                ["模块", "版本", "所属目录"],
                [[f"<{r['url']}>", r["version"], r["where"]] for r in go_rows],
            )
        )
        lines.append("")
    else:
        lines.append("**Go 模块**：`server/`、`subprojects/go_proxy/`、`tool/gateway_go/` 的 `go.mod` "
                     "均无第三方 require，只依赖 Go 标准库（BSD-3-Clause）。")
        lines.append("")
    lines.append(
        "**Python 脚本**：`tool/` 下的抓取脚本使用 requests、urllib3、cryptography、pycryptodome、"
        "beautifulsoup4、Pillow，未固定版本，随执行环境提供，不随包分发。"
    )
    lines.append("")
    lines.append(
        "**鸿蒙工程**：`harmonyos_app/` 是同一应用的独立分支，依赖为上述 Dart 清单的子集但版本不同，"
        "以其自身的 `pubspec.lock` 为准。"
    )

    lines.extend(
        [
            "",
            f"## 四、开发与构建期依赖（Dart {len(dev)} 个 + npm {len(npm_dev)} 个，不随包分发）",
            "",
            "根包的 `dev_dependencies` 及其独占依赖，以及 `subprojects/cf-proxy` 的构建工具。",
            "",
        ]
    )
    lines.extend(md_table(["组件", "版本", "许可证", "地址"], [[r["name"], r["version"], r["license"], f"<{r['url']}>"] for r in dev]))
    if npm_dev:
        lines.extend(["", f"**npm 构建工具**（{len(npm_dev)} 个）：", ""])
        lines.extend(
            md_table(
                ["组件", "版本", "许可证", "所属子项目"],
                [[r["name"], r["version"], r["license"], r["where"]] for r in npm_dev],
            )
        )
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    if "--scan-android" in argv:
        scan_android()
        return 0

    runtime, dev = scan_dart()
    npm_prod, npm_dev = scan_npm()
    go_rows = scan_go()
    android = load_android()
    version_match = re.search(r"^version:\s*(\S+)", read_text(os.path.join(ROOT, "pubspec.yaml")), re.M)
    content = render(runtime, dev, npm_prod, npm_dev, go_rows, android, version_match.group(1) if version_match else "未知")

    if "--check" in argv:
        if not os.path.isfile(NOTICES) or read_text(NOTICES) != content:
            print("THIRD-PARTY-NOTICES.md 已过期，请重跑 python tool/gen_third_party_notices.py")
            return 1
        print("up to date")
        return 0

    with open(NOTICES, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    print(
        f"wrote {os.path.basename(NOTICES)}：Dart 运行时 {len(runtime)}、Dart 开发期 {len(dev)}、"
        f"npm 生产 {len(npm_prod)}、npm 开发 {len(npm_dev)}、Go {len(go_rows)}、"
        f"Android {len((android or {}).get('modules', []))}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
