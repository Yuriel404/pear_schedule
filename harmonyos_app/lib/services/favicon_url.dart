/// 由站点页面地址推导该站点的图标（favicon）地址。
///
/// 推导规则：保留主机名与端口，路径固定为根目录下的 `/favicon.ico`，
/// 协议一律用 https。这样处理的两个原因：
///
/// 1. 站点图标按惯例放在根路径，页面自身是深层路径（例如缴费平台的
///    `/payment/pay/payment.jsp`）时不能直接沿用页面路径；
/// 2. 少数登记的是 http 地址（四六级、普通话、学习通），明文请求既容易被
///    劫持，Web 端还会被浏览器按「混合内容」拦截，因此统一按 https 请求。
///    取不到图标时由界面回退到默认图标，不会显示破图。
///
/// 无法解析出主机名时原样返回入参，交由调用方按加载失败处理。
String faviconUrlFor(String pageUrl) {
  final uri = Uri.tryParse(pageUrl);
  if (uri == null || uri.host.isEmpty) {
    return pageUrl;
  }
  // 显式端口要保留（本地调试地址可能带端口）；标准端口不写出来。
  final port = uri.hasPort ? ':${uri.port}' : '';
  return 'https://${uri.host}$port/favicon.ico';
}
