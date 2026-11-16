# WebDAV 备份

WebDAV 备份允许用户把 `.likecheng` 文件保存到自己的网盘目录，不经过梨课程
服务器。适用于坚果云、Nextcloud、群晖、alist 等兼容标准 WebDAV 的服务。

## 用户配置

设置 → 备份与恢复 → WebDAV 网盘：

1. 填写备份目录地址，例如
   `https://dav.jianguoyun.com/dav/梨课程备份/`。
2. 填写 WebDAV 用户名和应用密码。
3. 点击「保存并连接」，客户端用 `PROPFIND` 验证目录和认证。

应优先使用网盘提供的应用密码。地址、用户名和密码只保存在本机
SharedPreferences，其中密码使用本地混淆格式，不随备份或云端同步上传。

## 协议

客户端只使用标准方法：

- `PROPFIND Depth: 1`：列出目录中的 `.likecheng` 文件。
- `PUT`：上传备份文件。
- `GET`：下载选中的备份。
- `DELETE`：删除用户明确确认过的备份。

请求使用 Basic Auth，单次连接和读取响应均设置 30 秒超时。服务器返回
`401` 时提示账号或密码错误，返回 `404` 时提示先创建目录，返回 `507` 时提示
空间不足。

## 目录解析

- 目录和根节点会被跳过，只保留以 `.likecheng` 结尾的文件。
- `getlastmodified` 支持 ISO 8601、RFC1123、RFC850 和 asctime。
- 解析出的时间统一按 UTC 保存，界面展示时转换成本机时区。
- 文件地址由目录 URL 通过标准 URI 相对解析得到，不手工拼主机名。

## 恢复

选择备份后使用共享云端恢复面板：

- 选择「覆盖本机数据」或「仅补齐缺失项」。
- WebDAV 只有主备份文件，没有单独背景图资产，因此默认询问是否恢复备份内背景图。
- 下载完成后由本地恢复流程校验口令、解密并写入本机。

## 本地联调

`tool/webdav_test_server.py` 是无第三方依赖的测试服务器：

```powershell
python tool\webdav_test_server.py
```

默认地址为 `http://127.0.0.1:8080/backup/`，账号 `test`，密码 `test123`。
Android 模拟器使用 `http://10.0.2.2:8080/backup/`。本地数据目录
`tool/_webdav_root/` 已加入 `.gitignore`。
