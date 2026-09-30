// Flutter 构建时会把下面三个占位符替换成 flutter.js、本次构建的 buildConfig
// 和服务版本号，含义见
// https://docs.flutter.dev/platform-integration/web/initialization
{{flutter_js}}
{{flutter_build_config}}

// Flutter Web 的产物里没有中文字体：Skia 排版遇到自己没有的字形时，会从
// `fontFallbackBaseUrl`（默认 https://fonts.gstatic.com/s/）按需下载，中文拉
// 的是 Noto Sans SC 的字形分片，表情是 Noto Color Emoji。首屏文字要等这些
// 下载完成才画得出来。
//
// 两个常见的误解：
// 1. 这不是 CSS @font-face，做不到「用系统字体」—— Web 端由 CanvasKit/Skwasm
//    里的 Skia 自己排版，它拿不到浏览器的系统字体，只能从这里下载。
// 2. 因此不存在「关掉它就退回系统字体」的选项，缺字形的结果是豆腐块。
//
// 部署环境访问 fonts.gstatic.com 慢或不可达时，把 gstatic 上的 woff2 按原
// 路径放到自己的静态目录（或 nginx 反代 + proxy_cache），再构建时指定：
//   flutter build web --web-define=FONT_FALLBACK_BASE_URL=https://你的域名/fonts/
// 注意结尾斜杠；路径规则为 `${FONT_FALLBACK_BASE_URL}${字体族}/v${版本}/*.woff2`。
// 未指定该 define 时占位符不会被替换，下面的判断会退回官方地址。
const _configuredFontFallbackBaseUrl = '{{FONT_FALLBACK_BASE_URL}}';
const FONT_FALLBACK_BASE_URL = _configuredFontFallbackBaseUrl.startsWith('{{')
  ? 'https://fonts.gstatic.com/s/'
  : _configuredFontFallbackBaseUrl;

_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: FONT_FALLBACK_BASE_URL,
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
});
