# NGINX Load Balancer + 3 Virtual Hosts — hackajob.co Challenge

## Task

Set up 3 NGINX virtual hosts on ports 8081/8082/8083, each returning `Hello From <port>` (e.g. `http://localhost:8081` → `Hello From 8081`). Then set up an NGINX load balancer on port 8080, round-robin across those three — but port 8080 is pre-occupied by the challenge, so the first job is to detect and kill *only* whatever process is holding it (not a blanket kill of everything). No systemd in this environment, so NGINX is started/reloaded with the `nginx` binary directly, never `systemctl`/`service`.

## How to use `setup.sh`

```bash
bash setup.sh
```

That's it — one command. It installs NGINX if missing, frees port 8080 (surgically), writes all 4 server-block configs, starts or reloads NGINX, and finishes by curling all 4 ports so you can see the result immediately. **Safe to re-run**: configs are always rewritten (cheap for plain text, no need for check-then-create), and it detects whether NGINX is already running to reload instead of double-starting.

## Why this shape

- **Detecting the port-8080 blocker** uses `lsof`/`fuser`/`ss` (whichever is available) to get the exact PID(s) bound to 8080, then kills only those — never a broad `pkill -f` or anything that could take out unrelated processes, per the challenge's explicit warning not to kill everything.
- That kill step also checks whether the occupying process is NGINX itself (`ps -p $pid -o comm=`) — if a previous run of this same script left NGINX listening on 8080, it's left alone and reloaded later instead of being killed and restarted.
- **`return 200 "Hello From <port>";`** for each virtual host — no document root or static files needed, just a plain-text response matching the grading string exactly.
- **Round-robin needs no explicit directive** — it's NGINX's default `upstream` load-balancing algorithm, so the `upstream { server ...; server ...; server ...; }` block is all that's required.
- **The config include directory is detected, not hardcoded** (`nginx -V`'s `--conf-path`, then checking whether the stock config includes `conf.d/*.conf` or `servers/*`) — Debian/Alpine packages use the former, Homebrew's formula the latter, and the script works on either without assuming one.
- **Privilege escalation is based on an actual write-permission check on NGINX's config dir, not just "is sudo available"** — see the first gotcha below for why that distinction matters.

## Known gotchas (both found live, by actually running this against a real NGINX install)

This challenge is fully local — no cloud account needed — so unlike the Azure/GCP challenges in this repo, `setup.sh` was tested end-to-end for real (installed via Homebrew, run repeatedly, including deliberately starting a dummy process on 8080 first to confirm the surgical-kill behavior) rather than just doc-matched.

**1. Blindly using `sudo` whenever it's available breaks Homebrew's intentionally-unprivileged design.** The first version of this script used `sudo` for every NGINX-related step whenever the caller wasn't root and `sudo` existed on `PATH`. On Homebrew (macOS), NGINX is installed entirely user-owned by design — Homebrew even defaults its port to 8080 specifically *so it can run without sudo*. Using sudo anyway started NGINX as root, and a later unprivileged `nginx -s stop` by the same user failed with `Operation not permitted` — the classic "root-owned background process a normal user can't touch" trap. Fixed by checking actual write-access to NGINX's own config directory instead of assuming: if it's user-writable (Homebrew), nothing runs as root; if it isn't (a real `/etc/nginx` package install as a non-root user), sudo is used consistently for every step, including the kill.

**2. `pgrep -x nginx` silently fails on macOS once NGINX renames its own process title.** NGINX renames its master process to `nginx: master process nginx` (visible via `ps aux`), and on macOS this rename changes what `ps -o comm=`/`pgrep -x` treat as the exact process name — so `pgrep -x nginx` (exact match) returns nothing even though NGINX is running perfectly fine. The script's "is NGINX already running, so I should reload instead of start" check used exactly this, and the false negative made it attempt a second `nginx` start against a port set the first instance still had bound — five `bind() ... Address already in use` errors, repeated, until NGINX gave up with `still could not bind()`. Fixed by checking NGINX's own pid file (`nginx -V`'s `--pid-path`, then `kill -0` on the PID inside it) instead of matching on process name — the same thing NGINX's own tooling and standard init scripts use, and unaffected by how any given OS's `ps`/`pgrep` happens to display a setproctitle-renamed process. Confirmed fixed: re-running `setup.sh` against an already-running NGINX now reports the *same* master PID before and after (a clean reload), instead of failing to bind.

## Testing this locally via Homebrew (macOS)

A fresh Homebrew NGINX install ships with `listen 8080;` baked into its *own* default server block inside `nginx.conf` (not in `servers/`, so `setup.sh` doesn't touch it) — that's Homebrew's stock placeholder page, and it will collide with this challenge's load balancer, which also needs 8080. This is purely a Homebrew/macOS packaging detail (the real target environment for this challenge — the hackajob container — has no systemd and defaults its own stock NGINX to port 80, so there's no such collision there). If testing locally on macOS, change that one `listen 8080;` line in `/opt/homebrew/etc/nginx/nginx.conf`'s built-in default `server {}` block to something else (e.g. `8079`) before running `setup.sh`.
