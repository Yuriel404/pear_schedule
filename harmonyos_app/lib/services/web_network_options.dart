// IDS 直连测试已确认被 CORS 拦截，默认启用 Web 代理。
// 仅在诊断时通过 --dart-define=WEB_USE_PROXY=false 临时直连。
const useWebProxy = bool.fromEnvironment('WEB_USE_PROXY', defaultValue: true);
