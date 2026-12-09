# EZ-RUN
 ℹ️ All-in-one handy tools. Run this script and configure your server easily.
 
 #### 💻 Copy and Run...
Always fetches the latest version (cache-busting headers + unique query string):
 ~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache, no-store, max-age=0' -H 'Pragma: no-cache' "https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
 ~~~

Or download it first, then run:
 ~~~
 curl -fsSL -H 'Cache-Control: no-cache, no-store, max-age=0' -H 'Pragma: no-cache' "https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)" -o ez-run.sh
 chmod +x ez-run.sh
 sudo ./ez-run.sh
 ~~~

#### 🌐 If GitHub is blocked (Iran servers)
Use one of these mirrors to download the script:

**ghproxy**
~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "https://ghproxy.net/https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
~~~

**gitmirror**
~~~
 sudo bash -c "$(curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' "https://raw.gitmirror.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
~~~

> **Xray-core downloads:** `raw.githubusercontent.com` cannot serve release
> assets (a release `.zip` is always 404 there). EZ-RUN downloads the release
> from `github.com` first, then `ghproxy.net` / `gh-proxy.com`. If all of them
> are blocked, open **Xray Core → [7] Download source → `c`** and paste a full
> `.zip` URL from any mirror you can reach. The geo data files *are* fetched
> from `raw.githubusercontent.com` (they are committed to a repo).

#### 🧩 Project Structure (modular, lazy-loaded)
`ez-run.sh` is a tiny bootstrap. Every `lib/` and `menus/` file is downloaded
from GitHub **only when you open that submenu**, then cached locally
(`~/.cache/ez-run`, 24h TTL). This keeps the first download small and fast.

```
ez-run.sh            # bootstrap: env, lazy loader (ezrun_load), then main_menu
AGENTS.md            # developer map of the repo (read this first)
lib/
  common.sh          # colors, boxes, spinner, run_loading, fetch helpers
  net.sh             # public IP detection, proxy-aware HTTP, Xray status line
  xray.sh            # Xray-core install / link parsing / connect
  mirrors.sh         # APT / npm / pip / yarn / docker mirrors
  dns.sh             # DNS profiles, auto-select, resolv.conf handling
  system.sh          # update, hostname, timezone, password, certs, net info
  ipv6.sh            # IPv6 enable/disable + connectivity test
  panels.sh          # 3X-UI, X-UI, Marzban, PasarGuard
  backhaul.sh        # Backhaul install + server/client config builders
  health.sh          # service / ping / DNS / disk / RAM-CPU / proxy checks
menus/
  main.sh            # main_menu
  xray.sh            # xray_menu
  system.sh          # system_settings
  mirrors.sh         # mirrors_menu
  software.sh        # install_software
  dns.sh             # dns_menu
  ipv6.sh            # ipv6_menu
  panels.sh          # panels_menu
  tunnels.sh         # tunnels_menu
  reverse_tunnels.sh # reverse_tunnels_menu
  backhaul.sh        # backhaul_menu
  health.sh          # health_menu
```

Useful environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `EZRUN_OFFLINE` | `0` | `1` = never download, use cache only |
| `EZRUN_CACHE_DIR` | `~/.cache/ez-run` | downloaded module cache |
| `EZRUN_CACHE_TTL` | `86400` | seconds a cached module stays valid |
| `EZRUN_REPO_RAW` | GitHub raw base | override the primary download base |
| `EZRUN_NO_STATUS` | `0` | `1` = do not print the Xray status line |

#### ☑️ To-Do
+ Architecture
   - [x] Split the monolithic script into `lib/` (functions) and `menus/` (screens)
   - [x] Lazy module loader (`ezrun_load`) — submenus fetched from GitHub on demand
   - [x] Local module cache with TTL + offline mode
   - [x] HTML error-page detection so a 403 page is never cached/executed
   - [x] `AGENTS.md` developer map of the repository
+ Main Menu
   - [x] Loading indicator (spinner + elapsed time) for all internal operations
   - [x] Always downloads the latest script version (no CDN/proxy caching)
   - [x] Compact header: Xray state and IP on one row inside the title frame, separated by a bar
   - [x] Header never blocks: IPs come from cache, refreshed in the background
   - [x] First run shows a bounded "Please wait, we are getting IP info..." spinner
   - [x] Fixed: 403 HTML page no longer shown as the IP (validated with `_is_ip`, cache sanitized)
+ Xray Core (background proxy) — optional, listed like the other items in the main menu
   - [x] No forced first-run setup; install only if you want it (e.g. blocked servers)
   - [x] Installs the release binary directly + a systemd unit (no remote install script)
   - [x] Download source picker (GitHub, ghproxy, gh-proxy, ghfast, moeyy) for blocked servers
   - [x] After a fresh install it offers to paste a config link right away
   - [x] Paste a config link: vless://, vmess://, ss://, socks:// (plain or base64-wrapped)
   - [x] Transports: tcp, ws, grpc, h2 + TLS / REALITY
   - [x] Runs as a systemd service in the background (survives menu exit)
   - [x] Local-only inbounds (SOCKS 127.0.0.1:10808, HTTP 127.0.0.1:10809) — SSH is never touched
   - [x] Connect / Disconnect / Test connection / Show proxy env / Uninstall
   - [x] Downloads inside the script automatically use the proxy when connected
+ Mirrors
   - [x] Shows the currently active mirror in every mirror menu
   - [x] Auto Select (tests every mirror, picks the fastest)
   - [x] Ubuntu / Debian APT (Official, ArvanCloud, Liara, Kargadan)
   - [x] npm (Official, ArvanCloud, Liara, Kargadan)
   - [x] pip / PyPI (Official, ArvanCloud, Liara, Kargadan)
   - [x] Yarn (Official, ArvanCloud, Liara, Kargadan)
   - [x] Docker Registry (ArvanCloud, Liara, Kargadan)
+ System Settings
   - [x] Update/Upgrade
   - [x] DNS Settings
      - [x] Shows the currently active DNS profile in the menu
      - [x] Auto Select Best DNS (tests every DNS against Docker registries, measures speed, recommends the fastest)
      - [x] Google + Cloudflare
      - [x] Google
      - [x] Cloudflare
      - [x] Shecan
      - [x] Online 403
      - [x] Radar Game
      - [x] Begzar
      - [x] Pishgaman
      - [x] Kargadan
      - [x] Unlock resolv.conf (manual edit)
      - [x] Auto restart resolver + flush cache + DNS verification
   - [x] Hostname Settings
   - [x] Timezone IRST
   - [x] Change Password
   - [x] Certificate Management
   - [x] Network Information
   - [x] Software Installation [docker, haproxy, nginx, apache, ufw, jq, netplan]
      - [x] Internal Docker Registries (auto-picks fastest mirror)
   - [x] IPv6 Settings (enable/disable via sysctl.conf + connectivity ping test)
+ Tunnels
   - [ ] 6TO4 using rc.local
   - [ ] Chisel SIT + Netplan
   - [ ] ipvsadm
+ Reverse Tunnels
   - [x] Backhaul Freemium
   - [ ] RTT Radkesvat [Armanibash]
   - [ ] Rathole
+ Panels
   - [x] 3XUI By MHSanaei
   - [x] XUI By Alireza0
   - [x] Marzban
   - [ ] Marzneshin
   - [x] S-UI By Alireza0
   - [x] PasarGuard [TimescaleDB, PostgreSQL, MySQL, MariaDB, SQLite]
 + Health Check
   - [x] One-shot run with a PASS / FAIL / SKIP summary
   - [x] Xray service state + local SOCKS/HTTP port check
   - [x] Ping / latency to 1.1.1.1, 8.8.8.8, 9.9.9.9
   - [x] DNS resolution + immutable resolv.conf detection
   - [x] Disk usage on real block devices (warn at 85%)
   - [x] RAM usage + load average + CPU usage (warn at 90%)
   - [x] Proxy traffic test (exit IP through SOCKS)
 + Firewall and Security
   - [ ] TBD!
  
 #### ©️ Credits
 - [Backhaul](https://github.com/musixal/)
 - [RTT](https://github.com/radkesvat)
 - [Armanibash](https://github.com/armanibash)
 - [MHSanaei](https://github.com/MHSanaei)
 - [Alireza0](https://github.com/Alireza0)
 - [Marzban](https://github.com/Gozargah)
 - [PasarGuard](https://github.com/PasarGuard)
