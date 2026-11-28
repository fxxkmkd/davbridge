# davbridge

Turn any **FTP / SFTP / WebDAV** storage into a standard **WebDAV** endpoint.

Some storage providers hand you FTP or SFTP and nothing else. Many clients — file managers, note apps, backup tools, NAS boxes — only speak WebDAV. davbridge sits in between: one container, one env file, a WebDAV URL your client can actually use.

```
your client  --WebDAV-->  davbridge  --FTP/SFTP-->  your storage
```

## Why this exists

Writing an SFTP client and a WebDAV server from scratch is a solved problem with a lot of sharp edges: `LOCK`/`UNLOCK`, `PROPFIND` XML dialects, `Range` requests, streaming backpressure, connection reuse. `rclone` already implements all of it correctly.

davbridge is therefore deliberately thin: it turns environment variables into an rclone config, starts `rclone serve webdav`, and gets out of the way. What it adds is a deployable artifact instead of a wiki page telling you to install rclone first.

## Quick start

```bash
docker run -d --name davbridge -p 8080:8080 \
  -e UPSTREAM_TYPE=ftp \
  -e UPSTREAM_HOST=eu1.workspace.org \
  -e UPSTREAM_PORT=8221 \
  -e UPSTREAM_USER=you@example.com \
  -e UPSTREAM_PASS=your-storage-password \
  -e WEBDAV_USER=dav \
  -e WEBDAV_PASS=pick-something-long \
  ghcr.io/fxxkmkd/davbridge:latest
```

Then point your client at `http://localhost:8080`.

With compose:

```bash
cp .env.example .env
# edit .env
docker compose up -d
```

## Configuration

| Variable | Default | Notes |
|---|---|---|
| `UPSTREAM_TYPE` | `ftp` | `ftp`, `sftp` or `webdav` |
| `UPSTREAM_HOST` | — | required |
| `UPSTREAM_PORT` | `8221` ftp / `22` sftp / `443` webdav | |
| `UPSTREAM_USER` | — | required |
| `UPSTREAM_PASS` | — | required, obscured internally |
| `UPSTREAM_ROOT` | *(empty)* | subdirectory to expose as the WebDAV root |
| `UPSTREAM_TLS` | `true` | ftp only: explicit TLS |
| `UPSTREAM_HOST_KEY` | — | sftp only, **required** — get with `ssh-keyscan` |
| `WEBDAV_USER` | `dav` | |
| `WEBDAV_PASS` | — | **required** — the container refuses to start without it |
| `PORT` | `8080` | |
| `VFS_CACHE_MODE` | `writes` | `off` / `minimal` / `writes` / `full` |
| `VFS_CACHE_MAX_SIZE` | `2G` | lower this on 512 MB free tiers |
| `VFS_CACHE_MAX_AGE` | `24h` | |
| `DIR_CACHE_TIME` | `1m` | longer = fewer upstream round-trips, staler listings |
| `READ_ONLY` | `false` | set `true` for a browse-only endpoint |

### Provider presets

**NameCrane** (CraneMail 250 GB storage — FTP only upstream)

```env
UPSTREAM_TYPE=ftp
UPSTREAM_HOST=eu1.workspace.org   # or us1.workspace.org
UPSTREAM_PORT=8221
UPSTREAM_USER=your-full-email
UPSTREAM_TLS=true
```

NameCrane has no file-level WebDAV. Its WebDAV support covers calendars and contacts only, so `davbridge` is the missing piece.

**Any SFTP box**

```env
UPSTREAM_TYPE=sftp
UPSTREAM_HOST=box.example.com
UPSTREAM_PORT=22
UPSTREAM_HOST_KEY=ssh-ed25519 AAAAC3Nza...
```

Get the host key without connecting:

```bash
ssh-keyscan -p 22 box.example.com
```

## Deploying for free

Nothing here needs a paid plan. Ranked by how well it actually works:

| Platform | Cost | Sleeps? | Verdict |
|---|---|---|---|
| **Oracle Cloud Always Free** | $0 | No | Best. 2 OCPU / 12 GB ARM, runs like a small VPS. Registration is fussy and idle instances may be reclaimed. |
| **Koyeb** | $0 | Sometimes | Fastest to deploy. 512 MB / 0.1 vCPU. May scale to zero — first request after idle is slow. |
| **Google Cloud Run** | free quota | Yes | Works, but billing account required and cold starts hurt WebDAV clients. |
| **Render** | $0 | After 15 min | Not recommended — a 47 s cold start makes most WebDAV clients time out. |

On Oracle, the whole deployment is:

```bash
git clone https://github.com/fxxkmkd/davbridge && cd davbridge
cp .env.example .env && vi .env
sudo docker compose up -d
```

Set `VFS_CACHE_MAX_SIZE=512M` on any 512 MB tier.

## Client setup

| Field | Value |
|---|---|
| URL | `http://your-host:8080` |
| Username | `WEBDAV_USER` |
| Password | `WEBDAV_PASS` |

If your client only has a **single URL field** and no separate username/password inputs, embed the credentials:

```
http://dav:your-password@your-host:8080
```

Most WebDAV clients convert that into a `Basic` auth header. Clients that support neither form cannot be used with an authenticated endpoint — in that case run davbridge behind a private network (Tailscale, WireGuard) and set `WEBDAV_PASS` to something long anyway.

### Windows Explorer

Explorer only accepts HTTPS by default. Either put davbridge behind a TLS-terminating reverse proxy (Caddy, Cloudflare Tunnel), or relax the client:

```
reg add HKLM\SYSTEM\CurrentControlSet\Services\WebClient\Parameters /v BasicAuthLevel /t REG_DWORD /d 2 /f
```

## Known limits

- One upstream per container. Run several containers for several accounts.
- Basic auth only. No OAuth, no per-user accounts.
- No built-in TLS. Terminate it in front.
- Cold starts are the platform's, not davbridge's — a sleeping container cannot answer `PROPFIND` in time.
- **WebDAV has no resumable upload.** An interrupted upload restarts from zero, in every cache mode.

## Uploading large files

**Check the platform before touching rclone.** Hosting platforms cap the HTTP request body; over the cap you get a `413` and the request never reaches the container, so no rclone flag can help.

On Koyeb's edge the cap measured as exactly **100 MiB (104,857,600 bytes)** — that size returns `201`, one byte more returns `413`. Measure your own platform with a binary search before picking a strategy.

| File size | Strategy |
|---|---|
| < 100 MiB | Just upload it, WebDAV handles it |
| 100 MiB – 2 GB | Use a platform without a body cap (own VPS, Oracle Always Free), or split the file |
| > 2 GB | Don't use WebDAV. Use `rclone copy` or an FTP client straight to the upstream |

### Choosing a cache mode

`VFS_CACHE_MODE` decides whether large files can pass at all:

- `writes` (default): the whole file is buffered to container disk before upload. Best compatibility, and failed uploads are **retried with exponential backoff**. Costs disk space equal to the file size and writes data twice.
- `off`: streams straight through, no disk. Roughly twice as fast. Failed uploads **cannot be retried** — you start over.

Measured on a Koyeb free instance (0.1 vCPU, same client, same upstream): `writes` ≈ 4.8 MB/s, `off` ≈ 9.3 MB/s.

If your files always fit under the platform cap, `writes` is the better trade — disk is not a problem and the retry logic saves you from transient network errors. Pick `off` only when you want the speed and can accept a restart.

## License

MIT
