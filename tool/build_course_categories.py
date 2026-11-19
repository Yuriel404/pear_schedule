#!/usr/bin/env python3
"""生成课程类别映射库：`assets/course_categories.json`。

数据来源是课程大纲站的全量索引 `https://kcdg.njust.store/index.json`
（每条含 `code` / `name` / `dept` / `active`）。只取 `active == true` 的
「在用」课程，按下面的顺序判定类别：

1. 思政关键词（必修思政课、军事理论类）——优先，因为教务处/艺术教育部也会
   开「习近平新时代…概论」「军事理论」这类课，靠院系会漏。
2. 实践关键词（实验 / 实习 / 实训 / 课程设计 / 上机 / 大作业 / 毕业设计 /
   实践）——跨院系单列，反映动手课占的时间。
3. 数理基础关键词（高数、线代、概率、大学物理、大学化学、工程力学…）——
   只认公共基础课的课名，不按数统/物理学院整院归类，否则数学专业的
   「微分几何」「代数数论」会被算成基础课。
4. 院系映射：外语 / 思政 / 体育 / 通识素质（教务处、艺术教育部、学工处等）。
5. 其余一律「专业课」。

用法：
    python tool/build_course_categories.py [--source URL] [--output PATH]
"""

from __future__ import annotations

import argparse
import collections
import json
import sys
import urllib.request
from datetime import datetime, timezone, timedelta

DEFAULT_SOURCE = "https://kcdg.njust.store/index.json"
DEFAULT_OUTPUT = "assets/course_categories.json"

# 类别顺序就是输出 JSON 里 categories 的下标，**不要随意调整**。
CATEGORIES = ["专业课", "实验实践", "数理基础", "外语", "思政", "体育", "通识素质"]

POLITICS = [
    "习近平", "马克思主义", "毛泽东思想", "中国特色社会主义", "思想道德与法治",
    "中国近现代史纲要", "形势与政策", "军事理论", "军事思想", "军事技能",
    "军事训练", "军事体育", "军事法", "军事高技术", "战争简史", "人民军队",
    "国家安全教育", "党史", "共和国史",
]
PRACTICE = ["实验", "实习", "实训", "课程设计", "上机", "大作业", "毕业设计", "实践"]
BASIC = [
    "高等数学", "高数", "线性代数", "概率论", "数理统计", "复变函数", "数理方程",
    "大学物理", "普通物理", "大学化学", "无机化学", "有机化学", "分析化学",
    "物理化学", "工程力学", "工程制图", "大学计算机",
]

# 院系 → 类别。没列出的院系（各专业学院）一律「专业课」。
DEPARTMENTS = {
    "外国语学院": "外语",
    "国际交流合作处": "外语",
    "马克思主义学院": "思政",
    "军区培养办公室": "思政",
    "宣传部": "思政",
    "体育部": "体育",
    "教务处": "通识素质",
    "艺术与文化素质教育部": "通识素质",
    "学生工作处": "通识素质",
    "外单位": "通识素质",
    "国际教育学院": "通识素质",
    "工程训练中心": "通识素质",
    "图书馆": "通识素质",
    "校医院": "通识素质",
    "团委": "通识素质",
    "校园管理与保卫处（部）": "通识素质",
    "江阴校区教务办": "通识素质",
    "创新创业教育学院": "通识素质",
}


def classify(name: str, dept: str) -> str:
    if any(k in name for k in POLITICS):
        return "思政"
    if any(k in name for k in PRACTICE):
        return "实验实践"
    if any(k in name for k in BASIC):
        return "数理基础"
    return DEPARTMENTS.get(dept, "专业课")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", default=DEFAULT_SOURCE)
    parser.add_argument("--output", default=DEFAULT_OUTPUT)
    args = parser.parse_args()

    print(f"下载课程索引：{args.source}", file=sys.stderr)
    with urllib.request.urlopen(args.source, timeout=120) as response:
        payload = json.loads(response.read().decode("utf-8"))
    if not isinstance(payload, list):
        print("索引格式错误：顶层必须是数组", file=sys.stderr)
        return 2

    index = {name: i for i, name in enumerate(CATEGORIES)}
    courses: dict[str, int] = {}
    dept_hits: collections.Counter[str] = collections.Counter()
    cat_hits: collections.Counter[str] = collections.Counter()

    for raw in payload:
        if not isinstance(raw, dict) or raw.get("active") is not True:
            continue
        code = str(raw.get("code") or "").strip()
        name = str(raw.get("name") or "").strip()
        if not code or not name:
            continue
        category = classify(name, str(raw.get("dept") or "").strip())
        courses[code] = index[category]
        cat_hits[category] += 1
        dept_hits[str(raw.get("dept") or "").strip()] += 1

    tz = timezone(timedelta(hours=8))
    document = {
        "version": 1,
        "source": args.source,
        "generatedAt": datetime.now(tz).strftime("%Y-%m-%dT%H:%M:%S%z"),
        "categories": CATEGORIES,
        "departments": {k: index[v] for k, v in DEPARTMENTS.items()},
        "courses": dict(sorted(courses.items())),
    }
    with open(args.output, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(document, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")

    total = sum(cat_hits.values())
    print(f"已写入 {args.output}：{total} 门在用课程，{len(dept_hits)} 个院系", file=sys.stderr)
    for name in CATEGORIES:
        count = cat_hits[name]
        share = count / total * 100 if total else 0
        print(f"  {name:<6} {count:6d}  {share:5.1f}%", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
