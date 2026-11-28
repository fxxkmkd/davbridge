# davbridge

把只有 **FTP / SFTP / WebDAV** 的存储,变成标准 **WebDAV** 端点。

有些存储服务只给你 FTP 或 SFTP,而你的客户端只认 WebDAV。davbridge 夹在中间:一个容器、一个 env 文件,给你一个客户端真能用的 WebDAV 地址。

```
你的客户端  --WebDAV-->  davbridge  --FTP/SFTP-->  你的存储
```

## 为什么存在

从零写一个 SFTP 客户端加 WebDAV 服务端,坑非常多:`LOCK`/`UNLOCK`、各家 `PROPFIND` 的 XML 方言、`Range` 请求、流式背压、连接复用。`rclone` 这些全都做对了。

所以 davbridge 刻意做得很薄:把环境变量翻译成 rclone 配置,起 `rclone serve webdav`,然后让开。它补的是"能直接部署的产物",而不是一篇让你先装 rclone 的教程。

## 快速开始

```bash
docker run -d --name davbridge -p 8080:8080 \
  -e UPSTREAM_TYPE=ftp \
  -e UPSTREAM_HOST=eu1.workspace.org \
  -e UPSTREAM_PORT=8221 \
  -e UPSTREAM_USER=你的完整邮箱 \
  -e UPSTREAM_PASS=存储密码 \
  -e WEBDAV_USER=dav \
  -e WEBDAV_PASS=设一个够长的 \
  ghcr.io/yourname/davbridge:latest
```

然后把客户端指向 `http://localhost:8080`。

用 compose:

```bash
cp .env.example .env
vi .env
docker compose up -d
```

## 配置项

| 变量 | 默认值 | 说明 |
|---|---|---|
| `UPSTREAM_TYPE` | `ftp` | `ftp` / `sftp` / `webdav` |
| `UPSTREAM_HOST` | — | 必填 |
| `UPSTREAM_PORT` | ftp `8221` / sftp `22` / webdav `443` | |
| `UPSTREAM_USER` | — | 必填 |
| `UPSTREAM_PASS` | — | 必填,内部会自动 obscure |
| `UPSTREAM_ROOT` | 空 | 只暴露某个子目录作为 WebDAV 根 |
| `UPSTREAM_TLS` | `true` | 仅 ftp,显式 TLS |
| `UPSTREAM_HOST_KEY` | — | 仅 sftp,**必填**,用 `ssh-keyscan` 获取 |
| `WEBDAV_USER` | `dav` | |
| `WEBDAV_PASS` | — | **必填**,没设容器会拒绝启动 |
| `PORT` | `8080` | |
| `VFS_CACHE_MODE` | `writes` | `off` / `minimal` / `writes` / `full` |
| `VFS_CACHE_MAX_SIZE` | `2G` | 512MB 免费实例上要调小 |
| `VFS_CACHE_MAX_AGE` | `24h` | |
| `DIR_CACHE_TIME` | `1m` | 越长上游请求越少,列表越旧 |
| `READ_ONLY` | `false` | 只读端点设 `true` |

### NameCrane 预设

```env
UPSTREAM_TYPE=ftp
UPSTREAM_HOST=eu1.workspace.org   # 美区用 us1.workspace.org
UPSTREAM_PORT=8221
UPSTREAM_USER=你的完整邮箱
UPSTREAM_TLS=true
```

NameCrane 没有文件级 WebDAV——它的 WebDAV 只服务日历和联系人。davbridge 补的就是这一块。

### 任意 SFTP 服务器

```env
UPSTREAM_TYPE=sftp
UPSTREAM_HOST=box.example.com
UPSTREAM_PORT=22
UPSTREAM_HOST_KEY=ssh-ed25519 AAAAC3Nza...
```

不用连上去也能拿 host key:

```bash
ssh-keyscan -p 22 box.example.com
```

## 免费部署

不需要付费计划,但要说清楚代价:

| 平台 | 费用 | 会休眠吗 | 结论 |
|---|---|---|---|
| **Oracle Cloud Always Free** | $0 | 不休眠 | 最优。2 OCPU / 12GB ARM,相当于一台小 VPS。注册麻烦,闲置实例可能被回收。 |
| **Koyeb** | $0 | 有时 | 部署最快。512MB / 0.1 vCPU。无流量可能缩容,冷启动慢。 |
| **Google Cloud Run** | 免费额度 | 会 | 可用,但要计费账户,冷启动对 WebDAV 客户端不友好。 |
| **Render** | $0 | 15 分钟 | 不建议——47 秒冷启动会让多数 WebDAV 客户端直接超时。 |

Oracle 上整套部署:

```bash
git clone https://github.com/yourname/davbridge && cd davbridge
cp .env.example .env && vi .env
sudo docker compose up -d
```

512MB 的实例记得设 `VFS_CACHE_MAX_SIZE=512M`。

## 客户端怎么填

| 字段 | 值 |
|---|---|
| 地址 | `http://你的域名或IP:8080` |
| 用户名 | `WEBDAV_USER` |
| 密码 | `WEBDAV_PASS` |

**如果你的客户端只有一个地址栏、没有单独的用户名密码框**,把凭据写进 URL:

```
http://dav:你的密码@你的域名:8080
```

多数 WebDAV 客户端会把它转成 `Basic` 认证头。两种形式都不支持的客户端,就没法连带认证的端点——这种情况建议放在私有网络里(Tailscale / WireGuard),`WEBDAV_PASS` 照样设长一点。

### Windows 资源管理器

资源管理器默认只认 HTTPS。要么在前面套一层 TLS(Caddy、Cloudflare Tunnel),要么放宽客户端:

```
reg add HKLM\SYSTEM\CurrentControlSet\Services\WebClient\Parameters /v BasicAuthLevel /t REG_DWORD /d 2 /f
```

## 已知限制

- 一个容器对应一个上游。多个账号就多跑几个容器。
- 只有 Basic 认证,没有 OAuth,没有多用户。
- 不自带 TLS,需要在前面终止。
- 冷启动是平台的问题,不是 davbridge 的——休眠中的容器没法及时回 `PROPFIND`。
- 吞吐受免费实例 CPU 限制。0.1 vCPU 传小文件没问题,几 GB 的大文件会很吃力。

## 许可证

MIT
