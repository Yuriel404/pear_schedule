// 原生端的 PKCE 暂存：进程内存。
//
// 原生端授权跳转由系统浏览器完成，回调会重新拉起应用；若进程被回收，读取时
// 拿不到值，调用方按「授权已失效」处理并重新发起即可，不需要落盘。
final Map<String, String> _pending = <String, String>{};

void writePkceState(String key, String value) {
  _pending[key] = value;
}

String? readPkceState(String key) => _pending[key];

void removePkceState(String key) {
  _pending.remove(key);
}
