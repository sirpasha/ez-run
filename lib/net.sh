#!/usr/bin/env bash
# =============================================================================
#  lib/net.sh — public IP detection, proxy-aware HTTP, Xray status line
#
#  NETWORK RULES (see AGENTS.md §6):
#    * every curl uses -f so a 403 body is never treated as data
#    * every IP is validated with _is_ip before it is cached or printed
#    * the cache is sanitized on read (poisoned files are deleted)
#    * direct requests use --noproxy '*' so a stray http_proxy cannot hijack them
#    * the header never blocks: cached value + background refresh
# =============================================================================

XRAY_STATE_DIR="${XRAY_STATE_DIR:-/var/lib/ezrun}"
XRAY_IP_CACHE="${XRAY_IP_CACHE:-$XRAY_STATE_DIR/ip}"
XRAY_SOCKS_PORT="${XRAY_SOCKS_PORT:-10808}"
XRAY_HTTP_PORT="${XRAY_HTTP_PORT:-10809}"

# ---------------------------------------------------------------------------
#  Xray predicates (tiny, so the header works before lib/xray.sh is loaded)
# ---------------------------------------------------------------------------
xray_installed() { command -v xray > /dev/null 2>&1; }
xray_is_running() { systemctl is-active --quiet xray 2>/dev/null; }

# ---------------------------------------------------------------------------
#  IP validation
# ---------------------------------------------------------------------------
# True only for a plausible IPv4/IPv6 literal (rejects HTML error pages).
_is_ip() {
  local s="$1"
  [ -z "$s" ] && return 1
  [ ${#s} -gt 45 ] && return 1
  if [[ "$s" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
    local o
    for o in "${BASH_REMATCH[@]:1}"; do
      [ "$o" -le 255 ] || return 1
    done
    return 0
  fi
  [[ "$s" =~ ^[0-9a-fA-F:]+$ && "$s" == *:* ]] && return 0
  return 1
}

# ---------------------------------------------------------------------------
#  Cache helpers
# ---------------------------------------------------------------------------
_net_state_init() {
  sudo -n mkdir -p "$XRAY_STATE_DIR" 2>/dev/null || mkdir -p "$XRAY_STATE_DIR" 2>/dev/null
  sudo -n chmod 700 "$XRAY_STATE_DIR" 2>/dev/null
}

# Write a cache file, preferring sudo but falling back to a plain write.
# Never prompts: this is also called from background refresh jobs.
_cache_write() {
  local file="$1" value="$2"
  _net_state_init
  if ! printf '%s' "$value" | sudo -n tee "$file" > /dev/null 2>&1; then
    printf '%s' "$value" > "$file" 2>/dev/null
  fi
}

_cache_fresh() {
  local f="$1" ttl="$2" mtime now
  [ -f "$f" ] || return 1
  mtime=$(stat -c %Y "$f" 2>/dev/null || echo 0)
  now=$(date +%s)
  [ $((now - mtime)) -lt "$ttl" ]
}

# Read a cached IP and validate it. A poisoned cache file is deleted.
_cache_read_ip() {
  local f="$1" v=""
  [ -f "$f" ] || return 1
  v=$(tr -d '[:space:]' < "$f" 2>/dev/null)
  if _is_ip "$v" || [ "$v" = "unknown" ]; then
    printf '%s' "$v"
    return 0
  fi
  sudo -n rm -f "$f" 2>/dev/null || rm -f "$f" 2>/dev/null
  return 1
}

xray_ip_cache_clear() {
  sudo -n rm -f "$XRAY_IP_CACHE".* 2>/dev/null || rm -f "$XRAY_IP_CACHE".* 2>/dev/null
}

# ---------------------------------------------------------------------------
#  Public (server) IP
# ---------------------------------------------------------------------------
_IP_ENDPOINTS=(
  "https://api.ipify.org"
  "https://ifconfig.me/ip"
  "https://icanhazip.com"
  "https://ipinfo.io/ip"
  "https://api.my-ip.io/ip"
)

# Blocking lookup. Always returns a valid IP or the literal "unknown".
server_public_ip() {
  local cache="$XRAY_IP_CACHE.server" ip="" url

  if _cache_fresh "$cache" 300; then
    ip=$(_cache_read_ip "$cache")
    if [ -n "$ip" ]; then printf '%s' "$ip"; return; fi
  fi

  for url in "${_IP_ENDPOINTS[@]}"; do
    # -f: a 403 produces no body at all. --noproxy: never hijacked by env proxy.
    ip=$(curl -fsS --noproxy '*' --connect-timeout 3 --max-time 5 "$url" 2>/dev/null | tr -d '[:space:]')
    if _is_ip "$ip"; then
      _cache_write "$cache" "$ip"
      printf '%s' "$ip"
      return
    fi
  done

  # Local route fallback (no network needed).
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')
  if _is_ip "$ip"; then
    _cache_write "$cache" "$ip"
    printf '%s' "$ip"
    return
  fi

  printf 'unknown'
}

# Spawn a background refresh, but at most once every 15s.
# Uses a self-expiring marker (mtime based) so a killed background job
# can never leave a permanent lock behind.
_bg_refresh() {
  local fn="$1" mark="$XRAY_IP_CACHE.$1.attempt" mtime now
  if [ -f "$mark" ]; then
    mtime=$(stat -c %Y "$mark" 2>/dev/null || echo 0)
    now=$(date +%s)
    [ $((now - mtime)) -lt 15 ] && return 0
  fi
  touch "$mark" 2>/dev/null
  ( "$fn" > /dev/null 2>&1 < /dev/null ) &
  disown 2>/dev/null || true
}

# True when a valid server IP is already cached (no network needed).
_net_ip_ready() {
  local v
  v=$(_cache_read_ip "$XRAY_IP_CACHE.server")
  _is_ip "$v"
}

# One-time startup helper: show a friendly message while the first IP lookup
# runs in the background, so the UI never looks frozen. Bounded by $1 seconds.
net_wait_ip_info() {
  local max="${1:-8}" i=0 spin='|/-\'
  _net_ip_ready && return 0

  # Kick off the lookup in the background (it writes the cache when done).
  ( server_public_ip > /dev/null 2>&1 < /dev/null ) &

  echo ""
  while [ "$i" -lt $((max * 10)) ]; do
    if _net_ip_ready; then
      printf '\r\033[K'
      echo -e "${GREEN}✔${NC} IP info received."
      return 0
    fi
    printf '\r\033[K  %s Please wait, we are getting IP info... (%ss)' \
      "${BLUE}[${spin:i%4:1}]${NC}" "$((i / 10))"
    sleep 0.1
    i=$((i + 1))
  done
  printf '\r\033[K'
  echo -e "${YELLOW}  IP lookup is slow; the menu will open and fill it in shortly.${NC}"
  return 1
}

# Non-blocking variant for menus/headers: cached value, an instant local guess,
# or a friendly placeholder while the first lookup runs in the background.
server_public_ip_cached() {
  local cache="$XRAY_IP_CACHE.server" ip=""
  ip=$(_cache_read_ip "$cache")
  if [ -z "$ip" ]; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')
    _is_ip "$ip" || ip="getting info..."
  fi
  printf '%s' "$ip"
  if ! _cache_fresh "$cache" 300; then
    _bg_refresh server_public_ip
  fi
}

# ---------------------------------------------------------------------------
#  Proxy (exit) IP — only meaningful while Xray is connected
# ---------------------------------------------------------------------------
xray_proxy_ip() {
  local cache="$XRAY_IP_CACHE.proxy" ip=""
  if _cache_fresh "$cache" 60; then
    ip=$(_cache_read_ip "$cache")
    if [ -n "$ip" ]; then printf '%s' "$ip"; return; fi
  fi
  ip=$(curl -fsS --connect-timeout 4 --max-time 8 \
        --socks5-hostname "127.0.0.1:$XRAY_SOCKS_PORT" \
        https://api.ipify.org 2>/dev/null | tr -d '[:space:]')
  _is_ip "$ip" || ip="unknown"
  _cache_write "$cache" "$ip"
  printf '%s' "$ip"
}

# Non-blocking variant: cached value, or a placeholder while a refresh runs.
xray_proxy_ip_cached() {
  local cache="$XRAY_IP_CACHE.proxy" ip=""
  ip=$(_cache_read_ip "$cache")
  _is_ip "$ip" || ip="getting info..."
  printf '%s' "$ip"
  if ! _cache_fresh "$cache" 60; then
    _bg_refresh xray_proxy_ip
  fi
}

# ---------------------------------------------------------------------------
#  Status row — drawn inside the title_box frame (see title_box in common.sh).
#  Deliberately short: the Xray state and the IP, separated by a thin bar.
# ---------------------------------------------------------------------------
xray_status_line() {
  local ip w inner plain colored pad bottom ipcolor
  w=$(_ezrun_term_width)
  inner=$((w - 2))
  bottom=$(printf '─%.0s' $(seq 1 "$inner"))

  if xray_is_running; then
    ip=$(xray_proxy_ip_cached)
    if _is_ip "$ip"; then ipcolor="$GREEN"; else ipcolor="$YELLOW"; fi
    plain=" ● Xray: connected  │  IP: $ip"
    colored="${GREEN} ● Xray: connected${NC}  ${NC}│${NC}  ${ipcolor}IP: $ip${NC}"
  else
    ip=$(server_public_ip_cached)
    if _is_ip "$ip"; then ipcolor="$NC"; else ipcolor="$YELLOW"; fi
    plain=" ○ Xray: disconnected  │  IP: $ip"
    colored="${NC} ○ Xray: disconnected${NC}  ${NC}│${NC}  ${ipcolor}IP: $ip${NC}"
  fi

  pad=$((inner - ${#plain}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%b│%b%*s%b│%b\n' "$BLUE" "$colored" "$pad" "" "$BLUE" "$NC"
  echo -e "${BLUE}└${bottom}┘${NC}"
}
