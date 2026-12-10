# AGENTS.md — EZ-RUN project guide

> **Read this file first.** It is the map of the repository. Do not re-scan every
> file before reading it — this document tells you where everything lives, how the
> loader works, and which rules you must never break (especially the network rules).
>
> **Do NOT read whole files.** To save context, search for headings, function
> names and keywords (`search_files`) and read only the matching slice. The
> function map in §2 tells you which file to look in; never dump a full file
> "just to be sure".

---

## 1. What this project is

**EZ-RUN** is a Bash toolkit for provisioning and maintaining Linux servers
(mostly Ubuntu/Debian VPS used as proxy nodes). It is a menu-driven TUI:

- `ez-run.sh` is the **only** entry point. It is intentionally tiny.
- Everything else lives in `lib/` (functions) and `menus/` (screens).
- Modules are **loaded lazily**: a submenu file is only fetched/executed when the
  user actually opens that submenu.

The script is normally executed straight from GitHub:

```bash
sudo bash -c "$(curl -fsSL "https://raw.githubusercontent.com/sirpasha/ez-run/refs/heads/master/ez-run.sh?nocache=$(date +%s)")"
```

In that mode `ez-run.sh` has **no local files next to it**, so every `lib/` and
`menus/` file is downloaded on demand from GitHub and cached locally. That is the
intended design: the entry point stays small and fast, and only the code the user
actually needs is transferred.

---

## 2. Repository layout

```
ez-run.sh                 # bootstrap: env, loader, then main_menu
AGENTS.md                 # this file
README.md                 # user-facing docs
lib/
  common.sh               # colors, boxes, spinner, run_loading, fetch helpers
  net.sh                  # public IP detection, proxy-aware HTTP, Xray status line
  xray.sh                 # Xray-core release install / link parsing / connect
  mirrors.sh              # APT / npm / pip / yarn / docker mirrors
  dns.sh                  # DNS profiles, auto-select, resolv.conf handling
  system.sh               # update, hostname, timezone, password, certs, net info
  ipv6.sh                 # IPv6 enable/disable + connectivity test
  panels.sh               # 3X-UI, X-UI, Marzban, PasarGuard
  backhaul.sh             # Backhaul install + server/client config builders
  health.sh               # service / ping / DNS / disk / RAM-CPU / proxy checks
menus/
  main.sh                 # main_menu
  proxy.sh                # proxy_menu (Connect to Proxy/VPN)
  xray.sh                 # xray_menu
  system.sh               # system_settings
  mirrors.sh              # mirrors_menu
  software.sh             # install_software
  dns.sh                  # dns_menu
  ipv6.sh                 # ipv6_menu
  panels.sh               # panels_menu
  tunnels.sh              # tunnels_menu
  reverse_tunnels.sh      # reverse_tunnels_menu
  backhaul.sh             # backhaul_menu
  health.sh               # health_menu
```

### Function map (where to look)

| Need to change… | File |
|---|---|
| Box drawing, colors, spinner, `run_loading`, `fetch_fresh` | `lib/common.sh` |
| IP shown in the header, proxy detection, `xray_status_line` | `lib/net.sh` |
| Xray install (release zip + systemd unit), connect, link parsing, direct SOCKS5 | `lib/xray.sh` |
| Mirror lists and apply functions | `lib/mirrors.sh` |
| DNS profiles / auto-select | `lib/dns.sh` |
| apt update, hostname, timezone, password, certbot, network info | `lib/system.sh` |
| IPv6 sysctl logic | `lib/ipv6.sh` |
| Panel installers | `lib/panels.sh` |
| Backhaul binary + toml/systemd generation | `lib/backhaul.sh` |
| Health checks (service, ping, DNS, disk, RAM/CPU, proxy) | `lib/health.sh` |
| Backhaul menu, role picker, transport pickers | `menus/backhaul.sh` |
| Connect to Proxy/VPN menu (Direct SOCKS5 / Xray) | `menus/proxy.sh` |
| Menu text / numbering / navigation | `menus/*.sh` |

---

## 3. Bootstrap and the lazy module loader

`ez-run.sh` defines these globals before anything else:

| Variable | Default | Meaning |
|---|---|---|
| `EZRUN_VERSION` | `0.2.3` | shown in the footer; also invalidates the module cache |
| `EZRUN_ROOT` | dir of `ez-run.sh` (only if it is a real checkout) | where local modules are looked up; empty when piped via `bash -c` |
| `EZRUN_REPO_RAW` | GitHub raw base | override the primary download base |
| `EZRUN_CACHE_DIR` | `~/.cache/ez-run` | downloaded module cache |
| `EZRUN_CACHE_TTL` | `86400` | seconds a cached module stays valid |
| `EZRUN_OFFLINE` | `0` | `1` = never download, use cache only |
| `EZRUN_FRESH` | `0` | `1` = ignore the module cache for this run (`--fresh`) |
| `EZRUN_DEBUG` | `0` | `1` = print where each module was loaded from |
| `EZRUN_HTTP_PROXY` | auto | HTTP proxy used for module downloads |
| `EZRUN_NO_STATUS` | `0` | `1` = do not print the Xray status line |

### `ezrun_load <relative-path>`

This is the **only** way to pull in a module. It is idempotent (a module is
sourced at most once) and resolves in this order:

1. `$EZRUN_ROOT/<path>` — local checkout (development).
2. `$EZRUN_CACHE_DIR/<path>` — if the cached copy is younger than `EZRUN_CACHE_TTL`
   (skipped when `EZRUN_FRESH=1`).
3. Download from GitHub (primary base, then `ghproxy.net`, then `raw.gitmirror.com`),
   store in the cache, then source it.
4. Stale cache as a last resort.

### Cache invalidation — why a pushed fix used to "not work"

`_ezrun_cache_sync` runs once at startup and compares `$EZRUN_CACHE_DIR/.version`
with `EZRUN_VERSION`. On a mismatch the cache is **marked stale** (not deleted),
so every module is re-downloaded while the old copy stays available as the
last-resort fallback. **Bumping `EZRUN_VERSION` is what makes a fix reach
users** — otherwise a module cached 24 h ago keeps running and the change
appears to have no effect. Never ship a behavioural fix without bumping the
version.

For a one-off refresh without a version bump, run `sudo ./ez-run.sh --fresh`
(or `EZRUN_FRESH=1`). To see which copy is being used, set `EZRUN_DEBUG=1`.

Usage inside a menu file:

```bash
ezrun_load lib/xray.sh || { echo "cannot load xray module"; return 1; }
```

**Never** `source` a module directly and **never** add new functions to
`ez-run.sh`. If a menu needs a library, call `ezrun_load` at the top of the menu
function (or right before the call), not at file scope, so the download only
happens when the user opens that submenu.

### Download safety

`_ezrun_dl_path` refuses a downloaded file that looks like an HTML error page
(`<!doctype`, `<html`, `<head`, `<body`). This prevents a proxy/CDN 403 page from
being cached and later executed as shell code.

---

## 4. How to add a new menu

1. Create `menus/<name>.sh`:

```bash
# menus/foo.sh
ezrun_load lib/common.sh

foo_menu() {
  while true; do
    clear
    title_box "🧪 Foo"
    echo -e "${YELLOW} [1] → ${NC} Do something"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) ezrun_load lib/foo.sh && foo_do_something; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
```

2. Add an entry in `menus/main.sh` (or the relevant parent menu):

```bash
      8) ezrun_load menus/foo.sh && foo_menu ;;
```

3. Add the function itself to `lib/foo.sh` (create it if needed).

## 5. How to add a new function library

Create `lib/<name>.sh` with a header comment, no top-level side effects, and only
function definitions plus `UPPER_CASE` constants. It must be safe to source twice
(the loader already guards this, but keep it side-effect free anyway).

---

## 6. Network rules — **read before touching any `curl`**

These rules exist because of a real bug (see §7). They are mandatory.

1. **Always use `-f` (`--fail`) with `curl`.** Without it, a `403 Forbidden`
   response body (an HTML page) is written to stdout and treated as data.
2. **Never print or cache raw `curl` output.** Validate it first.
3. **Validate every IP** with `_is_ip` (from `lib/net.sh`) before displaying or
   caching it. `_is_ip` rejects HTML, empty strings, and out-of-range octets.
4. **Sanitize the cache on read.** `_cache_read_ip` deletes a cache file whose
   content is not a valid IP or the literal `unknown`.
5. **Use `--noproxy '*'` for direct requests** (public IP detection) so a stray
   `http_proxy` environment variable cannot hijack them.
6. **Use the proxy for downloads when Xray is up.** `fetch_fresh`, `net_download`
   and `run_loading` automatically add `--proxy http://127.0.0.1:10809` when
   `xray_is_running` is true.
7. **Cache-bust GitHub raw URLs** with a `?ezrun_nocache=<ts>-<rand>` query string
   plus `Cache-Control: no-cache` headers. `fetch_fresh` and `fresh_url` do this.
8. **Bound every request** with `--connect-timeout` and `--max-time`. The header
   must never block the UI: it reads from cache and refreshes in the background
   (`_bg_refresh`, at most once every 15 s, self-expiring marker file).
   On the very first run `net_wait_ip_info` shows a bounded
   `Please wait, we are getting IP info...` spinner (max 8 s) so the screen
   never looks frozen; afterwards the header shows `getting info...` until the
   background lookup fills the cache.
9. **Never `chattr +i /etc/resolv.conf`.** Locking it is what previously made
   servers unrecoverable. Use the systemd-resolved drop-in when possible.

### IP endpoints used (in order)

`https://api.ipify.org`, `https://ifconfig.me/ip`, `https://icanhazip.com`,
`https://ipinfo.io/ip`, `https://api.my-ip.io/ip`, then the local route
(`ip -4 route get 1.1.1.1` → `src` field). If all fail the value is `unknown`.

### Xray-core install — no install script

`xray_install` does **not** run `XTLS/Xray-install`. It downloads the release
asset directly and installs it as a systemd service, so a server that cannot
reach `github.com` can still be set up:

1. `xray_arch` maps `uname -m` to the asset suffix (`64`, `arm64-v8a`, …).
2. `xray_download_release` tries, in order: the saved source
   (`$XRAY_STATE_DIR/xray.mirror`, set via menu option `[7]`), then
   `https://github.com/XTLS/Xray-core/releases/latest/download`, then
   `ghproxy.net`, `gh-proxy.com`.
   The download is accepted only if it starts with `PK` (a real zip).
3. `unzip` extracts `xray` → `/usr/local/bin/xray` (mode 755).
4. `xray_fetch_geo_files` best-effort downloads `geoip.dat` / `geosite.dat`
   into `/usr/local/share/xray` (never fatal — our configs use no geo rules).
   Primary source is `raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/`
   (verified HTTP 200), with the GitHub release and `ghproxy.net` as fallbacks.
5. `xray_write_service` writes `/etc/systemd/system/xray.service`
   (`ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json`).

`xray_uninstall` removes the unit, the binary, the share dir and the state files
— it never calls a remote script.

#### Download sources — what actually works

Verified on 2026-12-09 (HTTP status for `Xray-linux-64.zip`):

| Source | Result |
|---|---|
| `github.com/.../releases/latest/download` | **206** (works) |
| `ghproxy.net/<github url>` | **206** (works) |
| `gh-proxy.com/<github url>` | **206** (works) |
| `ghfast.top` | 403 — removed |
| `github.moeyy.xyz` | 000 — removed |
| `hub.gitmirror.com` | 000 — removed |
| `gh.llkk.cc` | 000 — removed |
| `ghproxy.cc` | 000 — removed |
| `gh-proxy.net` | parked domain — removed |
| `raw.githubusercontent.com/.../Xray-linux-64.zip` | **404** |

**`raw.githubusercontent.com` cannot serve release assets.** It only serves files
committed to a repository, so a release `.zip` is always 404 there. It *is* used
for the geo data files (which are committed to the `release` branch) and as the
base for a user-supplied raw link.

`xray_download_release` shows a **live spinner per source** with a bounded
timeout (`--connect-timeout 8 --max-time 120`). If every source fails it does
**not** drop the user back to a silent failure: it offers the mirror picker and
a single retry, then returns to the menu. This is what previously forced users
to Ctrl+C out of the whole script when `github.com` was blocked.

Menu option `[7]` therefore accepts three kinds of input:

- `0` — auto (GitHub, then the two live mirrors).
- a numbered mirror — pins that base.
- `c` — paste a full URL. If it ends in `.zip` it is used verbatim; otherwise it
  is treated as a base directory and `Xray-linux-<arch>.zip` is appended.

---

### IPv6 disable/enable — why it used to roll back

The old code appended `net.ipv6.conf.*.disable_ipv6` to `/etc/sysctl.conf` and
then restarted `systemd-networkd`. Two things went wrong:

1. Restarting `systemd-networkd` briefly drops the IPv4 address, so the box
   looked dead until the user restarted it manually and ran `sysctl -p`.
2. The IPv4 health check used ICMP only. Many providers block ICMP, so the check
   failed, the code "rolled back", and the setting never stuck.

Current behaviour (`lib/ipv6.sh`):

- The setting is written to a **drop-in** `/etc/sysctl.d/zz-ezrun-ipv6.conf`
  (`all`, `default` = value, `lo` = 0 so `::1` keeps working). The `zz-` prefix
  sorts **after** every other drop-in (cloud-init, `99-*`, …), so our value is
  the one that wins on `sysctl --system`. The old `99-ezrun-ipv6.conf` is
  removed, and legacy lines are stripped from `/etc/sysctl.conf`.
- The value is applied with `sysctl -w` **and** `sysctl --system`, then
  re-asserted with `sysctl -w` afterwards (cloud-init can re-apply its own value
  during `--system`). **No network restart.**
- **There is NO post-change check and NO automatic rollback.** The setting is
  written and applied, and that is all. The old IPv4 health check (which used
  the internet and could fail on blocked ICMP/TCP) and the `ipv6_reload_network`
  recovery step were removed entirely — they were what made IPv6 "come back".
- `ipv6_cancel_rollback` still runs at the **start** of every change and removes
  any leftover `ezrun-ipv6-rollback.timer`/`.service` from an older version, so
  a stale timer can never re-enable IPv6 behind the user's back.
- Disabling is refused when the SSH session is over IPv6, when `sshd` listens on
  IPv6 only, or when the server has no global IPv4 address.

---

## 7. The 403 HTML bug (root cause and fix)

**Symptom** (old version):

```
○ Xray: disconnected  IP:
<html><head><title>403 Forbidden</title>...
```

The status row is now drawn inside the `title_box` frame as
`● Xray: connected │ IP: <ip>` (or `○ Xray: disconnected │ IP: <ip>`), so the
header stays compact and the IP is visually separated from the state.

**Root cause:** `server_public_ip()` ran `curl -s` (no `-f`). When the endpoint
returned `403 Forbidden`, the HTML body was assigned to `ip`. The `_is_ip` check
failed, but the variable still held the HTML, and the code then did
`[ -n "$ip" ] && cache_write "$ip"` — so the HTML page was **cached** and printed
on every subsequent render (and the cache was considered fresh for 300 s).

**Fix (now in `lib/net.sh`):**

- `curl -f` → a 403 produces no body at all.
- The result is validated with `_is_ip` **before** it is cached or printed.
- `_cache_read_ip` validates on read and deletes poisoned cache files.
- Multiple endpoints are tried, then the local route, then `unknown`.
- The header never blocks: cached value + background refresh.

**If you see HTML in the header again**, the cache is poisoned. Clear it:

```bash
sudo rm -f /var/lib/ezrun/ip.*
```

---

## 8. Coding conventions

- Bash 4+, `#!/usr/bin/env bash`, `set -o pipefail` in the entry point only.
  **Do not** use `set -e` — menus rely on non-zero returns.
- Indent with 2 spaces. Quote every expansion: `"$var"`, `"${arr[@]}"`.
- Use `local` for all function variables.
- Colors: `$RED $GREEN $YELLOW $BLUE $NC` from `lib/common.sh`.
- Menu items: `echo -e "${YELLOW} [N] → ${NC} Label"`.
- Always end a menu with `[0] → Previous Menu` and `break` on `0`.
- Use `ezrun_pause` instead of a bare `read -p "Press Enter..."`.
- Never call `exit` from inside a menu action — `return` instead, otherwise the
  whole program dies and the user loses the menu.
- `sudo` is used inline; do not require the whole script to run as root.
- Keep functions side-effect free at source time (no commands at file scope).

### Menu layout rules

- **Every item uses the exact same style, colour and size**:
  `echo -e "${YELLOW} [N] → ${NC}  Label"`. Never colour one item differently
  (no green/blue "special" entries) — it looks broken and unreadable.
- **No explanatory text above the items.** The screen under the header is only
  the item list. Any `ℹ` note belongs *below* the items, just above
  `footer_box`, so the user sees it after the menu, not before it.
- An item may be **set apart** with a single blank line (e.g. Xray Core is last
  and separated), but its style must stay identical to the rest.
- The main menu order is: System Settings, Mirrors, Tunnels, Reverse Tunnels,
  Panels, Health Check, Firewall (coming soon), then a blank line and Xray Core.

### Never block the UI silently

Any operation that can take more than ~1 second **must** show progress:

- Use `run_loading "Message" command args...` for commands whose output is not
  needed (it shows a spinner, elapsed time, and the last lines on failure).
- If you need the command's **stdout** (e.g. a measured score), do not use
  `run_loading` — it redirects stdout to a log. Write a small spinner helper
  that sends the spinner to **stderr** and the value to **stdout**, so
  `value=$(helper)` stays clean. See `_dns_try_spin` in `lib/dns.sh`.
- DNS apply/verify/auto-select all use spinners now. `dns_works` deliberately
  does **not** use a TCP/53 probe: that succeeds even when the resolver is
  broken, which would mask a bad config and prevent the rollback.
- On startup, `net_wait_ip_info` prints
  `Please wait, we are getting IP info...` (bounded, with elapsed seconds) so
  the first IP lookup never looks like a freeze.

---

## 9. Testing

```bash
# syntax check every file
for f in ez-run.sh lib/*.sh menus/*.sh; do bash -n "$f" || echo "FAIL $f"; done

# shellcheck (optional but recommended)
shellcheck -x ez-run.sh lib/*.sh menus/*.sh

# run locally (uses the local files, no downloads)
sudo ./ez-run.sh

# run with a clean module cache
rm -rf ~/.cache/ez-run && sudo ./ez-run.sh

# force offline mode (must work from cache only)
EZRUN_OFFLINE=1 sudo ./ez-run.sh
```

---

## 10. Versioning

`EZRUN_VERSION` lives in `ez-run.sh` and is printed in the footer. Bump it when
the module layout or the loader changes.
