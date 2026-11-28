#!/bin/sh
set -eu

log() { printf '[davbridge] %s\n' "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

UPSTREAM_TYPE="${UPSTREAM_TYPE:-ftp}"
UPSTREAM_PORT="${UPSTREAM_PORT:-}"
WEBDAV_USER="${WEBDAV_USER:-dav}"
WEBDAV_PASS="${WEBDAV_PASS:-}"
PORT="${PORT:-8080}"
VFS_CACHE_DIR="${VFS_CACHE_DIR:-/cache}"
VFS_CACHE_MODE="${VFS_CACHE_MODE:-writes}"
VFS_CACHE_MAX_SIZE="${VFS_CACHE_MAX_SIZE:-2G}"
VFS_CACHE_MAX_AGE="${VFS_CACHE_MAX_AGE:-24h}"
DIR_CACHE_TIME="${DIR_CACHE_TIME:-1m}"
READ_ONLY="${READ_ONLY:-false}"

[ -n "${UPSTREAM_HOST:-}" ] || die "UPSTREAM_HOST is required"
[ -n "${UPSTREAM_USER:-}" ] || die "UPSTREAM_USER is required"
[ -n "${UPSTREAM_PASS:-}" ] || die "UPSTREAM_PASS is required"

if [ -z "$WEBDAV_PASS" ]; then
  die "WEBDAV_PASS is required - refusing to expose an unauthenticated WebDAV endpoint"
fi

CONF_DIR="${XDG_CONFIG_HOME:-/tmp/rclone}"
CONF="$CONF_DIR/rclone.conf"
mkdir -p "$CONF_DIR" "$VFS_CACHE_DIR"

OBSCURED="$(rclone obscure "$UPSTREAM_PASS")"

case "$UPSTREAM_TYPE" in
  ftp)
    PORT_UP="${UPSTREAM_PORT:-8221}"
    log "upstream: ftp $UPSTREAM_HOST:$PORT_UP (explicit_tls=${UPSTREAM_TLS:-true})"
    cat > "$CONF" <<EOF
[upstream]
type = ftp
host = $UPSTREAM_HOST
port = $PORT_UP
user = $UPSTREAM_USER
pass = $OBSCURED
explicit_tls = ${UPSTREAM_TLS:-true}
EOF
    ;;
  sftp)
    PORT_UP="${UPSTREAM_PORT:-22}"
    [ -n "${UPSTREAM_HOST_KEY:-}" ] || die "SFTP requires UPSTREAM_HOST_KEY (get it with: ssh-keyscan -p $PORT_UP $UPSTREAM_HOST)"
    log "upstream: sftp $UPSTREAM_HOST:$PORT_UP"
    cat > "$CONF" <<EOF
[upstream]
type = sftp
host = $UPSTREAM_HOST
port = $PORT_UP
user = $UPSTREAM_USER
pass = $OBSCURED
host_key = $UPSTREAM_HOST_KEY
EOF
    ;;
  webdav)
    PORT_UP="${UPSTREAM_PORT:-443}"
    log "upstream: webdav $UPSTREAM_HOST"
    cat > "$CONF" <<EOF
[upstream]
type = webdav
url = https://$UPSTREAM_HOST:$PORT_UP${UPSTREAM_PATH:-/}
vendor = other
user = $UPSTREAM_USER
pass = $OBSCURED
EOF
    ;;
  *)
    die "unsupported UPSTREAM_TYPE '$UPSTREAM_TYPE' (ftp|sftp|webdav)"
    ;;
esac
chmod 600 "$CONF"

set -- serve webdav "upstream:${UPSTREAM_ROOT:-}" \
  --config "$CONF" \
  --addr "0.0.0.0:$PORT" \
  --user "$WEBDAV_USER" \
  --pass "$WEBDAV_PASS" \
  --cache-dir "$VFS_CACHE_DIR" \
  --vfs-cache-mode "$VFS_CACHE_MODE" \
  --vfs-cache-max-size "$VFS_CACHE_MAX_SIZE" \
  --vfs-cache-max-age "$VFS_CACHE_MAX_AGE" \
  --dir-cache-time "$DIR_CACHE_TIME" \
  --log-level INFO

if [ "$READ_ONLY" = "true" ]; then
  set -- "$@" --read-only
fi

log "serving WebDAV on 0.0.0.0:$PORT as user '$WEBDAV_USER' (read_only=$READ_ONLY)"
exec rclone "$@"
