#!/usr/bin/env bash
# =============================================================================
#  lib/health.sh — server health checks
#
#  Every check prints its own detail lines and returns:
#     0 = PASS, 1 = FAIL, 2 = SKIP (not applicable / optional component)
#  so health_all can build a PASS/FAIL/SKIP summary at the end.
#
#  Requires lib/common.sh and lib/net.sh. Side-effect free at source time.
# =============================================================================

HEALTH_PING_TARGETS=("1.1.1.1" "8.8.8.8" "9.9.9.9")
HEALTH_DNS_DOMAIN="${HEALTH_DNS_DOMAIN:-www.google.com}"
HEALTH_DISK_WARN="${HEALTH_DISK_WARN:-85}"
HEALTH_RAM_WARN="${HEALTH_RAM_WARN:-90}"

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
_health_ok()   { echo -e "  ${GREEN}✔${NC} $*"; }
_health_bad()  { echo -e "  ${RED}✖${NC} $*"; }
_health_skip() { echo -e "  ${YELLOW}–${NC} $*"; }

# Average CPU usage over ~1s, computed from /proc/stat (no external tools).
_health_cpu_usage() {
  local a b
  [ -r /proc/stat ] || { echo "0"; return; }
  a=$(awk '/^cpu / {idle=$5; t=0; for(i=2;i<=NF;i++) t+=$i; print idle, t}' /proc/stat)
  sleep 1
  b=$(awk '/^cpu / {idle=$5; t=0; for(i=2;i<=NF;i++) t+=$i; print idle, t}' /proc/stat)
  awk -v a="$a" -v b="$b" 'BEGIN{
    split(a, x, " "); split(b, y, " ");
    dt = y[2] - x[2]; di = y[1] - x[1];
    if (dt <= 0) { print 0 } else { printf "%.0f", (dt - di) * 100 / dt }
  }'
}

# ---------------------------------------------------------------------------
#  1) Xray service
# ---------------------------------------------------------------------------
health_xray_service() {
  echo -e "${YELLOW}Xray service${NC}"
  if ! xray_installed; then
    _health_skip "Xray-core is not installed (optional component)"
    return 2
  fi

  local ver since
  ver=$(xray version 2>/dev/null | head -n1)
  echo -e "  Version : ${ver:-unknown}"

  if ! xray_is_running; then
    _health_bad "service is not running"
    echo -e "  ${YELLOW}Hint: sudo journalctl -u xray -n 20 --no-pager${NC}"
    return 1
  fi

  since=$(systemctl show -p ActiveEnterTimestamp --value xray 2>/dev/null)
  _health_ok "service is active${since:+ (since $since)}"

  # Local inbounds must be listening for the proxy to be usable.
  if ! command -v ss > /dev/null 2>&1; then
    _health_skip "ss not available — cannot verify listening ports"
    return 0
  fi

  local port missing=0
  for port in "$XRAY_SOCKS_PORT" "$XRAY_HTTP_PORT"; do
    if ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]$port\$"; then
      _health_ok "port $port is listening"
    else
      _health_bad "port $port is not listening"
      missing=1
    fi
  done
  return "$missing"
}

# ---------------------------------------------------------------------------
#  2) Ping / latency
# ---------------------------------------------------------------------------
health_ping() {
  echo -e "${YELLOW}Ping / latency${NC}"
  if ! command -v ping > /dev/null 2>&1; then
    _health_skip "ping is not installed (apt-get install iputils-ping)"
    return 2
  fi

  local t out avg loss rc=0
  for t in "${HEALTH_PING_TARGETS[@]}"; do
    out=$(ping -c 3 -W 2 "$t" 2>/dev/null)
    if [ -z "$out" ]; then
      _health_bad "$t  unreachable"
      rc=1
      continue
    fi
    avg=$(printf '%s\n' "$out" | awk -F'/' '/min\/avg\/max/ {print $5; exit}')
    loss=$(printf '%s\n' "$out" | awk -F', ' '/packet loss/ {print $3; exit}')
    if [ -n "$avg" ]; then
      _health_ok "$t  avg ${avg} ms${loss:+, $loss}"
    else
      _health_bad "$t  no reply"
      rc=1
    fi
  done
  return "$rc"
}

# ---------------------------------------------------------------------------
#  3) DNS
# ---------------------------------------------------------------------------
health_dns() {
  echo -e "${YELLOW}DNS${NC}"
  local ns
  if [ -r /etc/resolv.conf ]; then
    ns=$(awk '/^[[:space:]]*nameserver/ {print $2}' /etc/resolv.conf | tr '\n' ' ')
    echo -e "  Nameservers : ${ns:-none}"
  fi

  local ip rc=0
  if command -v getent > /dev/null 2>&1; then
    ip=$(getent hosts "$HEALTH_DNS_DOMAIN" 2>/dev/null | awk '{print $1; exit}')
  fi
  if [ -z "$ip" ] && command -v dig > /dev/null 2>&1; then
    ip=$(dig +short +time=3 +tries=1 "$HEALTH_DNS_DOMAIN" 2>/dev/null | head -n1)
  fi

  if [ -n "$ip" ]; then
    _health_ok "resolved $HEALTH_DNS_DOMAIN → $ip"
  else
    _health_bad "could not resolve $HEALTH_DNS_DOMAIN"
    rc=1
  fi

  # A poisoned/locked resolv.conf is a common failure mode on these servers.
  if [ -f /etc/resolv.conf ] && lsattr /etc/resolv.conf 2>/dev/null | grep -q '^....i'; then
    _health_bad "/etc/resolv.conf is immutable (chattr +i) — unlock it"
    rc=1
  fi
  return "$rc"
}

# ---------------------------------------------------------------------------
#  4) Disk
# ---------------------------------------------------------------------------
health_disk() {
  echo -e "${YELLOW}Disk${NC}"
  local rc=0 use avail mount pct found=0
  # Only real block devices mounted at a system path. This skips tmpfs,
  # overlay, bind mounts, snap loops and WSL/container artifacts.
  while read -r use avail mount; do
    [ -z "$mount" ] && continue
    case "$mount" in
      /|/home|/var|/var/log|/var/lib|/boot|/boot/efi|/tmp|/usr|/opt|/srv) ;;
      *) continue ;;
    esac
    pct="${use%\%}"
    [[ "$pct" =~ ^[0-9]+$ ]] || continue
    found=1
    if [ "$pct" -ge "$HEALTH_DISK_WARN" ]; then
      _health_bad "$mount  ${use} used, ${avail} free"
      rc=1
    else
      _health_ok "$mount  ${use} used, ${avail} free"
    fi
  done < <(df -P -l 2>/dev/null | awk 'NR>1 && $1 ~ /^\/dev\// {print $5, $4, $6}')

  [ "$found" -eq 0 ] && _health_skip "no local block devices found"
  return "$rc"
}

# ---------------------------------------------------------------------------
#  5) RAM / CPU
# ---------------------------------------------------------------------------
health_ram_cpu() {
  echo -e "${YELLOW}Memory / CPU${NC}"
  local rc=0 total used pct load cores cpu

  if command -v free > /dev/null 2>&1; then
    read -r total used < <(free -m | awk '/^Mem:/ {print $2, $3}')
  elif [ -r /proc/meminfo ]; then
    total=$(awk '/^MemTotal:/ {printf "%d", $2/1024}' /proc/meminfo)
    used=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {printf "%d", (t-a)/1024}' /proc/meminfo)
  fi

  if [[ "$total" =~ ^[0-9]+$ ]] && [ "$total" -gt 0 ]; then
    pct=$((used * 100 / total))
    if [ "$pct" -ge "$HEALTH_RAM_WARN" ]; then
      _health_bad "RAM ${used}/${total} MB (${pct}%)"
      rc=1
    else
      _health_ok "RAM ${used}/${total} MB (${pct}%)"
    fi
  else
    _health_skip "RAM usage unavailable"
  fi

  cores=$(nproc 2>/dev/null || echo "?")
  load=$(awk '{print $1", "$2", "$3}' /proc/loadavg 2>/dev/null)
  cpu=$(_health_cpu_usage)
  echo -e "  Cores : ${cores}   Load : ${load:-?}   CPU : ${cpu}%"
  return "$rc"
}

# ---------------------------------------------------------------------------
#  6) Proxy traffic (only meaningful while Xray is connected)
# ---------------------------------------------------------------------------
health_proxy() {
  echo -e "${YELLOW}Proxy traffic${NC}"
  if ! xray_is_running; then
    _health_skip "Xray is not running — nothing to route through"
    return 2
  fi

  local direct proxy
  direct=$(server_public_ip_cached)
  proxy=$(curl -fsS --connect-timeout 5 --max-time 15 \
            --socks5-hostname "127.0.0.1:$XRAY_SOCKS_PORT" \
            https://api.ipify.org 2>/dev/null | tr -d '[:space:]')

  if ! _is_ip "$proxy"; then
    _health_bad "no valid response through SOCKS 127.0.0.1:$XRAY_SOCKS_PORT"
    echo -e "  ${YELLOW}Hint: sudo journalctl -u xray -n 30 --no-pager${NC}"
    return 1
  fi

  _health_ok "traffic exits through $proxy"
  echo -e "  Server IP : ${direct}"
  if [ "$proxy" = "$direct" ]; then
    _health_skip "exit IP equals the server IP (config may be a direct/freedom outbound)"
  fi
  return 0
}

# ---------------------------------------------------------------------------
#  Run everything and print a summary
# ---------------------------------------------------------------------------
health_all() {
  local -a names=() states=()
  local rc

  echo -e "${BLUE}══════════════ Health Check ══════════════${NC}"
  echo ""

  health_xray_service; rc=$?; names+=("Xray service");  states+=("$rc"); echo ""
  health_ping;         rc=$?; names+=("Ping/latency");  states+=("$rc"); echo ""
  health_dns;          rc=$?; names+=("DNS");           states+=("$rc"); echo ""
  health_disk;         rc=$?; names+=("Disk");          states+=("$rc"); echo ""
  health_ram_cpu;      rc=$?; names+=("RAM/CPU");       states+=("$rc"); echo ""
  health_proxy;        rc=$?; names+=("Proxy traffic"); states+=("$rc"); echo ""

  local i pass=0 fail=0 skip=0 label
  echo -e "${BLUE}────────────── Summary ──────────────${NC}"
  for i in "${!names[@]}"; do
    case "${states[$i]}" in
      0) label="${GREEN}PASS${NC}"; pass=$((pass + 1)) ;;
      1) label="${RED}FAIL${NC}"; fail=$((fail + 1)) ;;
      *) label="${YELLOW}SKIP${NC}"; skip=$((skip + 1)) ;;
    esac
    printf ' %-16s %b\n' "${names[$i]}" "$label"
  done
  echo -e "${BLUE}─────────────────────────────────────${NC}"
  echo -e " ${GREEN}PASS: $pass${NC}   ${RED}FAIL: $fail${NC}   ${YELLOW}SKIP: $skip${NC}"

  [ "$fail" -eq 0 ]
}
