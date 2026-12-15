# 图标源文件

| 文件 | 状态 | 说明 |
| --- | --- | --- |
| `app_icon.png` | ✅ 当前唯一源文件 | 紫色书本图标。`flutter_launcher_icons`、`tool/gen_web_icons.py` 与关于页图标 `assets/images/app_icon_about.png` 都从它生成 |
| `app_icon.ico` | 当前 | Windows 窗口图标（`flutter_launcher_icons` 生成） |
| `appicon.DEPRECATED.png` | ❌ **已废弃** | 旧版**蓝色**书本图标，仅留档，**禁止**再用于任何构建产物或界面 |

> ⚠️ **废弃提醒**：`appicon.DEPRECATED.png` 是历史遗留的蓝色图标，不是当前品牌图标。
> 任何地方需要应用图标，请从 `app_icon.png`（紫色）重新生成，不要引用或复制
> `appicon.DEPRECATED.png`。
