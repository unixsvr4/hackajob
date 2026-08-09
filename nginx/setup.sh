#!/usr/bin/env bash
# hackajob.co challenge: 3 NGINX virtual hosts (8081/8082/8083, each returning
# "Hello From <port>") fronted by an NGINX round-robin load balancer on 8080.
# Port 8080 is pre-occupied by the challenge; this script detects and kills
# only the exact process(es) bound to it, nothing else.
#
# No systemd in this environment — nginx is started/reloaded directly via the
# `nginx` binary, never `systemctl`/`service`.
#
# SAFE TO RE-RUN: config files are regenerated unconditionally (cheap, no
# check-then-create needed for plain text), package install is skipped if
# nginx is already present, and the final start/reload step detects whether
# nginx is already running instead of double-starting it.
set -euo pipefail

PORT_8081=8081
PORT_8082=8082
PORT_8083=8083
PORT_LB=8080

# 1. Install nginx if it isn't already present. Package-manager install
#    needs root (via sudo, if we aren't already root) on Debian/RHEL/Alpine —
#    but NEVER on Homebrew, which refuses to run as root/sudo by design.
if command -v nginx &>/dev/null; then
  echo "[skip] nginx already installed ($(nginx -v 2>&1))"
else
  echo "[info] installing nginx..."
  PKG_SUDO=""
  if [[ "$(id -u)" -ne 0 ]] && command -v sudo &>/dev/null; then
    PKG_SUDO="sudo"
  fi

  if command -v apt-get &>/dev/null; then
    $PKG_SUDO apt-get update -qq
    $PKG_SUDO apt-get install -y nginx
  elif command -v yum &>/dev/null; then
    $PKG_SUDO yum install -y nginx
  elif command -v apk &>/dev/null; then
    $PKG_SUDO apk add --no-cache nginx
  elif command -v brew &>/dev/null; then
    brew install nginx
  else
    echo "[error] no supported package manager found (apt-get/yum/apk/brew) — install nginx manually." >&2
    exit 1
  fi
fi

# 2. Find nginx's actual config include directory — Debian/Alpine packages
#    include conf.d/*.conf, Homebrew's formula includes servers/* instead.
#    Written generically so this works on either without hardcoding a path.
NGINX_CONF_PATH="$(nginx -V 2>&1 | grep -oE -- '--conf-path=[^ ]+' | cut -d= -f2)"
NGINX_CONF_DIR="$(dirname "$NGINX_CONF_PATH")"

INCLUDE_FOUND=1
if grep -qF 'conf.d/*.conf' "$NGINX_CONF_PATH" 2>/dev/null; then
  INCLUDE_DIR="$NGINX_CONF_DIR/conf.d"
elif grep -qF 'servers/*' "$NGINX_CONF_PATH" 2>/dev/null; then
  INCLUDE_DIR="$NGINX_CONF_DIR/servers"
else
  INCLUDE_DIR="$NGINX_CONF_DIR/conf.d"
  INCLUDE_FOUND=0
fi

# 3. Decide whether nginx-related steps (config writes, starting/reloading,
#    killing whatever's on 8080) need sudo — based on whether we can
#    actually write to nginx's own config dir, NOT just "sudo is available".
#    A Debian/RHEL/Alpine package install is root-owned (/etc/nginx), so
#    non-root callers need sudo there. A Homebrew install is entirely
#    user-owned by design (that's why it defaults off port 80), so using
#    sudo there is wrong — it would start nginx as root while every other
#    step in this script (and a later `nginx -s stop` by the same user) runs
#    unprivileged, leaving a root-owned process a normal kill can't touch.
NGINX_SUDO=""
PROBE_DIR="$INCLUDE_DIR"
[[ -d "$PROBE_DIR" ]] || PROBE_DIR="$NGINX_CONF_DIR"
if [[ ! -w "$PROBE_DIR" ]]; then
  if command -v sudo &>/dev/null; then
    NGINX_SUDO="sudo"
  else
    echo "[error] $PROBE_DIR isn't writable and no sudo is available." >&2
    exit 1
  fi
fi

$NGINX_SUDO mkdir -p "$INCLUDE_DIR"

if [[ "$INCLUDE_FOUND" -eq 0 ]]; then
  # Neither include glob was present in the stock config — add one rather
  # than assume it's there. Done via a temp-file rewrite (not `sed -i`,
  # whose in-place flag differs between GNU and BSD sed) so this works on
  # both Linux and macOS.
  echo "[info] no conf.d/servers include found in $NGINX_CONF_PATH — adding one"
  awk -v inc="    include $INCLUDE_DIR/*.conf;" '
    { print }
    /^http[ \t]*\{/ && !done { print inc; done=1 }
  ' "$NGINX_CONF_PATH" | $NGINX_SUDO tee "$NGINX_CONF_PATH.new" >/dev/null
  $NGINX_SUDO mv "$NGINX_CONF_PATH.new" "$NGINX_CONF_PATH"
fi

echo "[ok] writing virtual host configs into $INCLUDE_DIR"

# 4. Free port 8080 — kill ONLY the exact PID(s) bound to it, and only if
#    that PID isn't nginx itself (a previous run of this same script left
#    nginx listening there, in which case step 7 below just reloads it
#    rather than killing and restarting).
free_port_8080() {
  local port="$PORT_LB"
  local pids=""

  if command -v lsof &>/dev/null; then
    pids="$($NGINX_SUDO lsof -ti tcp:"$port" 2>/dev/null || true)"
  elif command -v fuser &>/dev/null; then
    pids="$($NGINX_SUDO fuser "$port"/tcp 2>/dev/null || true)"
  elif command -v ss &>/dev/null; then
    pids="$($NGINX_SUDO ss -ltnp "sport = :$port" 2>/dev/null | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u || true)"
  else
    echo "[error] none of lsof/fuser/ss are available to find what's on port $port." >&2
    exit 1
  fi

  if [[ -z "$pids" ]]; then
    echo "[ok] port $port is already free"
    return 0
  fi

  for pid in $pids; do
    local cmd
    cmd="$(ps -p "$pid" -o comm= 2>/dev/null || echo unknown)"
    if [[ "$cmd" == *nginx* ]]; then
      echo "[skip] port $port is held by an existing nginx process (PID $pid) — will reload it later instead of killing"
      continue
    fi
    echo "[info] port $port is held by PID $pid ($cmd) — killing only this process, nothing else"
    $NGINX_SUDO kill "$pid" 2>/dev/null || true
    sleep 1
    if kill -0 "$pid" 2>/dev/null; then
      echo "[warn] PID $pid still alive after SIGTERM, sending SIGKILL"
      $NGINX_SUDO kill -9 "$pid" 2>/dev/null || true
    fi
    echo "[ok] PID $pid killed, port $port freed"
  done
}

free_port_8080

# 5. The three virtual hosts — each just returns "Hello From <port>" as
#    plain text, no document root needed.
write_backend() {
  local port="$1"
  $NGINX_SUDO tee "$INCLUDE_DIR/hackajob-$port.conf" >/dev/null <<EOF
server {
    listen $port;
    server_name localhost;

    location / {
        default_type text/plain;
        return 200 "Hello From $port";
    }
}
EOF
}

write_backend "$PORT_8081"
write_backend "$PORT_8082"
write_backend "$PORT_8083"

# 6. The load balancer — round-robin is nginx's default upstream algorithm,
#    so no explicit directive is needed for it.
$NGINX_SUDO tee "$INCLUDE_DIR/hackajob-lb.conf" >/dev/null <<EOF
upstream hackajob_backend {
    server 127.0.0.1:$PORT_8081;
    server 127.0.0.1:$PORT_8082;
    server 127.0.0.1:$PORT_8083;
}

server {
    listen $PORT_LB;
    server_name localhost;

    location / {
        proxy_pass http://hackajob_backend;
        proxy_set_header Host \$host;
    }
}
EOF

# 7. Validate the config, then start or reload — no systemd, so it's the
#    `nginx` binary directly either way. Checked via nginx's own pid file,
#    not a process-name match: on macOS, nginx's setproctitle rename means
#    the master's actual `comm` becomes "nginx: master process nginx", so
#    `pgrep -x nginx` never matches even though it's running fine — caught
#    live by testing this script, where that false negative made it try a
#    second `nginx` start against an already-bound set of ports, repeatedly
#    failing to bind all five and needing a manual kill to recover. The pid
#    file is what nginx itself and standard init scripts check, and isn't
#    affected by how any given OS's ps/pgrep displays a renamed process.
$NGINX_SUDO nginx -t

NGINX_PID_PATH="$(nginx -V 2>&1 | grep -oE -- '--pid-path=[^ ]+' | cut -d= -f2)"
if [[ -f "$NGINX_PID_PATH" ]] && $NGINX_SUDO kill -0 "$(cat "$NGINX_PID_PATH")" 2>/dev/null; then
  echo "[info] nginx already running (PID $(cat "$NGINX_PID_PATH")) — reloading with the new config"
  $NGINX_SUDO nginx -s reload
else
  echo "[info] starting nginx"
  $NGINX_SUDO nginx
fi

sleep 1

# --- Verification ---
echo ""
echo "=== Virtual hosts ==="
for port in "$PORT_8081" "$PORT_8082" "$PORT_8083"; do
  actual="$(curl -s "http://localhost:$port")"
  expected="Hello From $port"
  if [[ "$actual" == "$expected" ]]; then
    echo "[ok] localhost:$port -> \"$actual\""
  else
    echo "[FAIL] localhost:$port -> \"$actual\" (expected \"$expected\")" >&2
  fi
done

echo ""
echo "=== Load balancer on $PORT_LB (round-robin — expect the three ports to cycle) ==="
for i in 1 2 3 4 5 6; do
  curl -s "http://localhost:$PORT_LB"
  echo
done
