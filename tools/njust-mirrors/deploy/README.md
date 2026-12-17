# 部署说明（systemd + nginx）

Node 侧是两个相互配合的部分：

- **crawl**：定时执行的批处理，抓取 → 解析 → 原子写入 `data/<source>/`；
- **serve**：常驻进程，只读查询 `data/`，提供 `/api/*` 与控制台页面。

控制台默认只监听 `127.0.0.1`，没有登录、没有写接口。需要从其他机器访问时，放在已有反向代理 / WebVPN 后面，或加一层 Basic Auth。

## 1. 准备目录

以 Debian 为例，Node 20+：

```sh
useradd --system --home /opt/njust-mirrors --shell /usr/sbin/nologin njust-mirrors
install -d -o njust-mirrors -g njust-mirrors -m 750 /opt/njust-mirrors
install -d -o njust-mirrors -g njust-mirrors -m 750 /opt/njust-mirrors/data
```

把 `tools/njust-mirrors/` 整个目录放到 `/opt/njust-mirrors/`（不要带本地的 Windows `node_modules`）。

## 2. 安装依赖

在服务器上执行：

```sh
cd /opt/njust-mirrors
npm install --omit=dev --ignore-scripts
```

`--ignore-scripts` 必须带：sdenv 的 canvas 依赖要本地编译，抓取用不到它；脚本会在缺 `documentAll.node` 时自动写入纯 JS 垫片。systemd 单元在运行期对 `/opt/njust-mirrors` 只读，所以先以运行用户预生成一次垫片：

```sh
node -e "require('./lib/sdenv-session').ensureDocumentAllShim()"
```

本仓库已包含服务器生成的 `package-lock.json`，线上使用 Node 22.16.0，可按锁定版本安装。

## 3. 先手动跑一次

```sh
cd /opt/njust-mirrors
node bin/mirror.js crawl all
node bin/mirror.js status
```

确认 `data/jwc-notices/index.json` 与 `items.json` 生成，且终端没有报错。

## 4. 安装 systemd 单元

```sh
cp deploy/mirror-crawl.service deploy/mirror-crawl.timer deploy/mirror-web.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now mirror-web.service
systemctl enable --now mirror-crawl.timer
systemctl list-timers mirror-crawl.timer --all
journalctl -u mirror-web.service -f
journalctl -u mirror-crawl.service -n 100 --no-pager
```

- `mirror-crawl.timer` 默认每天 00:15、06:15，以及 07:15～21:15 每两小时跑一次（带 5 分钟随机延迟）。
- `mirror-web.service` 只读服务，监听 `127.0.0.1:8787`。
- 手动立即抓取：`systemctl start mirror-crawl.service`，或在项目目录直接执行 `node bin/mirror.js crawl all`。

## 5. 反向代理示例

当前生产部署采用**静态控制台 + `/api/` 反代**，不把 Node 工程放进站点根目录：

- 把 `web/` 复制到 `/www/wwwroot/<domain>/`；
- 把 [`nginx-jwc-info.conf`](nginx-jwc-info.conf) 复制到宝塔 vhost 已 include 的
  `/www/server/panel/vhost/nginx/extension/<domain>/mirror.conf`，其中包含控制台安全响应头与 `/api/` 反代；
- 不修改宝塔主 vhost 文件，改完先 `nginx -t` 再 reload。

如不使用宝塔、而是把整个站点都反代到 Node 服务，可用下面的简化示例（控制台没有登录，对外暴露时至少加一层认证或只允许校园网/VPN）：

```nginx
server {
    listen 443 ssl http2;
    server_name mirror.example.com;

    # 控制台没有登录。对外暴露时至少加一层认证，或只允许校园网/VPN。
    auth_basic "njust-mirrors";
    auth_basic_user_file /etc/nginx/.htpasswd-mirrors;

    location / {
        proxy_pass http://127.0.0.1:8787;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 60s;
    }
}
```

## 6. 备份与运维

- 只需备份 `data/`（`items.json`、`index.json`、缓存可丢）与 `config.json`（如果使用）。
- 监控：`GET /healthz` 返回进程存活与各数据源条数；`last_run.status` 出现 `error` 时告警。
- 定时任务失败不会覆盖旧数据，只会把 `index.json` 的 `last_run` 标成 `error`；下次成功后恢复 `ok`。
- 抓取有数量保护：新条数少于旧快照默认拒绝写入并保留旧数据（退出码 3）；确认无误再在手动执行时加 `--allow-shrink`。
- 日志由 journald 收集：`journalctl -u mirror-crawl.service -u mirror-web.service`。
