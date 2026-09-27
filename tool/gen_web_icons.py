#!/usr/bin/env python3
"""生成 Web 端的 favicon 与 PWA 图标。

Flutter 不会自动缩放 `web/` 下的图标：直接把 1648x1648 的源图拷进来会让每个
PNG 达到 1.7MB，浏览器还要按 `manifest.json` 声明的尺寸在设备侧再缩一次。
因此这里按 manifest 声明的尺寸重新采样并压掉 alpha 通道（图标本就不透明）。

用法（需要 Pillow：pip install pillow）：

    python tool/gen_web_icons.py

源图变动后才需要重跑；产物 web/favicon.png 与 web/icons/*.png 已入库。
maskable 图标按 Android 自适应图标的规范把内容缩到 80% 居中，四周留白，
避免系统遮罩（圆形、水滴形等）裁掉主体。
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "icon" / "app_icon.png"
# 图标底色（源图四角像素），用于填充透明区域与 maskable 留白。
BACKGROUND = (255, 255, 255, 255)
MASKABLE_SCALE = 0.8


def to_opaque(size):
    canvas = Image.new("RGBA", size, BACKGROUND)
    canvas.alpha_composite(base.resize(size, Image.LANCZOS))
    return canvas.convert("RGB")


def to_maskable(size):
    canvas = Image.new("RGBA", size, BACKGROUND)
    inner = round(size[0] * MASKABLE_SCALE)
    canvas.alpha_composite(
        base.resize((inner, inner), Image.LANCZOS),
        (((size[0] - inner) // 2), (size[1] - inner) // 2),
    )
    return canvas.convert("RGB")


base = Image.open(SOURCE).convert("RGBA")

targets = {
    ROOT / "web" / "favicon.png": to_opaque((64, 64)),
    ROOT / "web" / "icons" / "Icon-192.png": to_opaque((192, 192)),
    ROOT / "web" / "icons" / "Icon-512.png": to_opaque((512, 512)),
    ROOT / "web" / "icons" / "Icon-maskable-192.png": to_maskable((192, 192)),
    ROOT / "web" / "icons" / "Icon-maskable-512.png": to_maskable((512, 512)),
}

for path, image in targets.items():
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, "PNG", optimize=True)
    print(f"{path.relative_to(ROOT)} {image.size} {path.stat().st_size / 1024:.1f}KB")
