#!/usr/bin/env python3
"""生成 Web 端的 favicon、apple-touch-icon 与 PWA 图标。

Flutter 不会自动缩放 `web/` 下的图标：直接把 1648x1648 的源图拷进来会让每个
PNG 达到 1.7MB，浏览器还要按 `manifest.json` 声明的尺寸在设备侧再缩一次。
因此这里按 manifest 声明的尺寸重新采样并压掉 alpha 通道（图标本就不透明）。

用法（需要 Pillow：pip install pillow）：

    python tool/gen_web_icons.py

源图变动后才需要重跑；产物 web/favicon.ico、web/favicon.png、
web/apple-touch-icon.png 与 web/icons/*.png 均已入库（ico 与 png 由同一份源图
产出，避免两处图标不一致）。
maskable 图标按 Android 自适应图标的规范把内容缩到 80% 居中，四周留白，
避免系统遮罩（圆形、水滴形等）裁掉主体。apple-touch-icon 相反：iOS 自己会
加圆角，内容铺满即可，且**不能带透明通道**——透明处 iOS 会填成黑色。
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "icon" / "app_icon.png"
# 图标底色（源图四角像素），用于填充透明区域与 maskable 留白。
BACKGROUND = (255, 255, 255, 255)
MASKABLE_SCALE = 0.8
# iOS「添加到主屏幕」图标的规范尺寸：文件名与尺寸都由 Apple 规定，
# 被 web/index.html 里的 <link rel="apple-touch-icon"> 按这个名字引用。
APPLE_TOUCH_ICON_SIZE = (180, 180)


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

# 多尺寸 favicon.ico：浏览器标签页、书签、桌面快捷方式默认取这个文件，
# 没有它时部分浏览器会退回默认图标（分享出去的站点尤其明显）。
FAVICON_ICO_SIZES = [(16, 16), (32, 32), (48, 48), (64, 64)]

targets = {
    ROOT / "web" / "favicon.png": to_opaque((64, 64)),
    # iOS 会主动探测根目录下的这个固定文件名（index.html 里也显式引用了），
    # 既要存在、也要是规定尺寸，缺了会退回页面截图。
    ROOT / "web" / "apple-touch-icon.png": to_opaque(APPLE_TOUCH_ICON_SIZE),
    ROOT / "web" / "icons" / "Icon-192.png": to_opaque((192, 192)),
    ROOT / "web" / "icons" / "Icon-512.png": to_opaque((512, 512)),
    ROOT / "web" / "icons" / "Icon-maskable-192.png": to_maskable((192, 192)),
    ROOT / "web" / "icons" / "Icon-maskable-512.png": to_maskable((512, 512)),
}

for path, image in targets.items():
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, "PNG", optimize=True)
    print(f"{path.relative_to(ROOT)} {image.size} {path.stat().st_size / 1024:.1f}KB")

# favicon.ico 必须由脚本一起产出：Flutter 只会原样拷贝 web/ 目录，
# 手工放进来的 ico 一旦漏跑就会在下一次打包时消失。
# Pillow 直接写多尺寸 ICO（基准图取最大尺寸那一档）。
ico_path = ROOT / "web" / "favicon.ico"
to_opaque(FAVICON_ICO_SIZES[-1]).save(
    ico_path, "ICO", sizes=FAVICON_ICO_SIZES
)
print(
    f"{ico_path.relative_to(ROOT)} "
    f"{'x'.join(str(s) for s in FAVICON_ICO_SIZES[-1])} "
    f"({len(FAVICON_ICO_SIZES)} sizes) "
    f"{ico_path.stat().st_size / 1024:.1f}KB"
)
