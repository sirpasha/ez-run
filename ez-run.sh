#!/bin/bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m'

VERSION="0.0.1"

title_box () {
  title="$1"
  width=$(tput cols 2>/dev/null || echo 80)
  inner_width=$((width - 2))
  title_len=$(echo -n "$title" | wc -m)

  title_width_guess=$((title_len + 2))

  left_pad=$(((inner_width - title_width_guess) / 2))
  right_pad=$((inner_width - title_width_guess - left_pad + 1))

  top_line=$(printf '─%.0s' $(seq 1 $inner_width))

  echo -e "${BLUE}┌$top_line┐"
  printf '│%*s%s%*s│\n' "$left_pad" '' "$title" "$right_pad" ''
  echo -e "└$top_line┘${NC}"
  xray_status_line
}

footer_box () {
  title="©️  Allrights reserved by github.com/sirpasha | 2025 | $VERSION"
  width=$(tput cols)
  inner_width=$((width - 2))
  title_len=$(echo -n "$title" | wc -m)

  title_width_guess=$((title_len + 2))

  left_pad=$(((inner_width - title_width_guess) / 2))
  right_pad=$((inner_width - title_width_guess - left_pad + 3))

  top_line=$(printf '─%.0s' $(seq 1 $inner_width))

  echo -e "${BLUE}┌$top_line┐"
  printf '│%*s%s%*s│\n' "$left_pad" '' "$title" "$right_pad" ''
  echo -e "└$top_line┘${NC}"
}

# ============================================================
#  XRAY CORE — background proxy client
#  Inbounds listen ONLY on 127.0.0.1, so the SSH session and
#  the server's own routing are never touched.
# ============================================================

XRAY_CONFIG="/usr/local/etc/xray/config.json"
XRAY_SOCKS_PORT=10808
XRAY_HTTP_PORT=10809
XRAY_STATE_DIR="/var/lib/ezrun"
XRAY_LINK_FILE="$XRAY_STATE_DIR/xray.link"
XRAY_META_FILE="$XRAY_STATE_DIR/xray.meta"
XRAY_IP_CACHE="$XRAY_STATE_DIR/xray.ipcache"

XR_PROTO=""
XR_REMARK=""
XR_OUTBOUND=""

url_decode() {
  local s="${1//+/ }"
  printf '%b' "${s//%/\\x}"
}

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

xray_installed() { command -v xray > /dev/null 2>&1; }
xray_is_running() { systemctl is-active --quiet xray 2>/dev/null; }

xray_state_init() {
  # -n: never block on a password prompt (this also runs in background jobs).
  sudo -n mkdir -p "$XRAY_STATE_DIR" 2>/dev/null || mkdir -p "$XRAY_STATE_DIR" 2>/dev/null
  sudo -n chmod 700 "$XRAY_STATE_DIR" 2>/dev/null
}

xray_ip_cache_clear() {
  sudo rm -f "$XRAY_IP_CACHE".* 2>/dev/null
}

# Write a cache file, preferring sudo but falling back to a plain write.
# Never prompts: this is also called from background refresh jobs.
_xray_cache_write() {
  local file="$1" value="$2"
  xray_state_init
  if ! printf '%s' "$value" | sudo -n tee "$file" > /dev/null 2>&1; then
    printf '%s' "$value" > "$file" 2>/dev/null
  fi
}

_xray_cache_fresh() {
  local f="$1" ttl="$2" mtime now
  [ -f "$f" ] || return 1
  mtime=$(stat -c %Y "$f" 2>/dev/null || echo 0)
  now=$(date +%s)
  [ $((now - mtime)) -lt "$ttl" ]
}

# True only for a plausible IPv4/IPv6 literal (rejects HTML error pages).
_is_ip() {
  local s="$1"
  [ -z "$s" ] && return 1
  [ ${#s} -gt 45 ] && return 1
  [[ "$s" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] && return 0
  [[ "$s" =~ ^[0-9a-fA-F:]+$ && "$s" == *:* ]] && return 0
  return 1
}

server_public_ip() {
  local cache="$XRAY_IP_CACHE.server" ip
  if _xray_cache_fresh "$cache" 300; then cat "$cache" 2>/dev/null; return; fi
  ip=$(curl -s --max-time 2 https://api.ipify.org 2>/dev/null)
  _is_ip "$ip" || ip=$(curl -s --max-time 2 https://ifconfig.me 2>/dev/null)
  _is_ip "$ip" || ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')
  # Cache the result (even a local fallback) so we do not hammer the network.
  if [ -n "$ip" ]; then
    _xray_cache_write "$cache" "$ip"
  fi
  echo "${ip:-unknown}"
}

# Spawn a background refresh, but at most once every 15s.
# Uses a self-expiring marker (mtime based) so a killed background job
# can never leave a permanent lock behind.
_xray_bg_refresh() {
  local fn="$1" mark="$XRAY_IP_CACHE.$1.attempt"
  if [ -f "$mark" ]; then
    local mtime now
    mtime=$(stat -c %Y "$mark" 2>/dev/null || echo 0)
    now=$(date +%s)
    [ $((now - mtime)) -lt 15 ] && return 0
  fi
  touch "$mark" 2>/dev/null
  ( "$fn" > /dev/null 2>&1 < /dev/null ) &
}

# Non-blocking variant for menus/headers: cached value or a local guess,
# with a background refresh when the cache is stale.
server_public_ip_cached() {
  local cache="$XRAY_IP_CACHE.server" ip=""
  if [ -f "$cache" ]; then
    ip=$(cat "$cache" 2>/dev/null)
  fi
  _is_ip "$ip" || ip=""
  if [ -z "$ip" ]; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}')
    [ -z "$ip" ] && ip="unknown"
  fi
  echo "$ip"
  if ! _xray_cache_fresh "$cache" 300; then
    _xray_bg_refresh server_public_ip
  fi
}

xray_proxy_ip() {
  local cache="$XRAY_IP_CACHE.proxy" ip
  if _xray_cache_fresh "$cache" 60; then cat "$cache" 2>/dev/null; return; fi
  ip=$(curl -s --max-time 6 --socks5-hostname "127.0.0.1:$XRAY_SOCKS_PORT" https://api.ipify.org 2>/dev/null)
  _is_ip "$ip" || ip=""
  # Cache failures too (short TTL) so menus do not spawn a request every render.
  _xray_cache_write "$cache" "${ip:-unknown}"
  echo "${ip:-unknown}"
}

# Non-blocking variant for menus/headers: never waits on the network.
# Returns the cached proxy IP, or "connected" if we have not resolved it yet,
# and kicks off a background refresh when the cache is stale.
xray_proxy_ip_cached() {
  local cache="$XRAY_IP_CACHE.proxy" ip=""
  if [ -f "$cache" ]; then
    ip=$(cat "$cache" 2>/dev/null)
  fi
  _is_ip "$ip" || ip="resolving..."
  echo "$ip"
  if ! _xray_cache_fresh "$cache" 60; then
    _xray_bg_refresh xray_proxy_ip
  fi
}

# Printed under every title_box: green when connected, neutral when not.
xray_status_line() {
  local ip
  if xray_is_running; then
    ip=$(xray_proxy_ip_cached)
    echo -e "${GREEN}● Xray: CONNECTED${NC}  ${GREEN}IP: $ip${NC}"
  else
    ip=$(server_public_ip_cached)
    echo -e "${NC}○ Xray: disconnected  IP: $ip${NC}"
  fi
}

# --- tiny JSON helpers (no jq dependency) ---
_xray_json_raw() {
  printf '%s' "$1" | grep -o "\"$2\"[[:space:]]*:[[:space:]]*\(\"[^\"]*\"\|[0-9]*\)" \
    | head -n1 | sed 's/^[^:]*:[[:space:]]*//; s/^"//; s/"$//'
}

# --- VLESS ---
xray_parse_vless() {
  local body="$1" remark=""
  if [[ "$body" == *"#"* ]]; then
    remark=$(url_decode "${body#*#}")
    body="${body%%#*}"
  fi
  if [[ "$body" != *"@"* ]]; then
    echo -e "${RED}vless: missing '@' (invalid link).${NC}"
    return 1
  fi

  local uuid="${body%%@*}"
  local rest="${body#*@}"
  local hostport="${rest%%\?*}"
  local query=""
  [[ "$rest" == *"?"* ]] && query="${rest#*\?}"

  local addr="${hostport%:*}"
  local port="${hostport##*:}"
  if [[ "$addr" == \[*\] ]]; then addr="${addr#[}"; addr="${addr%]}"; fi
  if ! [[ "$port" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}vless: invalid port.${NC}"
    return 1
  fi

  local security="" sni="" net="tcp" path="" hosthdr="" flow="" fp="" pbk="" sid="" spx="" alpn="" serviceName="" mode=""
  if [ -n "$query" ]; then
    local kv k v oldifs="$IFS"
    IFS='&'
    for kv in $query; do
      k="${kv%%=*}"
      v="${kv#*=}"
      v=$(url_decode "$v")
      case "$k" in
        security) security="$v" ;;
        sni) sni="$v" ;;
        type) net="$v" ;;
        path) path="$v" ;;
        host) hosthdr="$v" ;;
        flow) flow="$v" ;;
        fp) fp="$v" ;;
        pbk) pbk="$v" ;;
        sid) sid="$v" ;;
        spx) spx="$v" ;;
        alpn) alpn="$v" ;;
        serviceName) serviceName="$v" ;;
        mode) mode="$v" ;;
      esac
    done
    IFS="$oldifs"
  fi

  local stream
  case "$net" in
    ws)
      stream="\"network\":\"ws\",\"wsSettings\":{\"path\":\"$(json_escape "$path")\""
      [ -n "$hosthdr" ] && stream="$stream,\"headers\":{\"Host\":\"$(json_escape "$hosthdr")\"}"
      stream="$stream}"
      ;;
    grpc)
      stream="\"network\":\"grpc\",\"grpcSettings\":{\"serviceName\":\"$(json_escape "$serviceName")\""
      [ "$mode" = "multi" ] && stream="$stream,\"multiMode\":true"
      stream="$stream}"
      ;;
    http|h2)
      stream="\"network\":\"h2\",\"httpSettings\":{\"path\":\"$(json_escape "$path")\""
      [ -n "$hosthdr" ] && stream="$stream,\"host\":[\"$(json_escape "$hosthdr")\"]"
      stream="$stream}"
      ;;
    tcp|raw|"")
      stream="\"network\":\"tcp\""
      ;;
    *)
      stream="\"network\":\"$(json_escape "$net")\""
      ;;
  esac

  case "$security" in
    tls)
      stream="$stream,\"security\":\"tls\",\"tlsSettings\":{\"serverName\":\"$(json_escape "${sni:-${hosthdr:-$addr}}")\""
      [ -n "$alpn" ] && stream="$stream,\"alpn\":[\"$(json_escape "$alpn")\"]"
      [ -n "$fp" ] && stream="$stream,\"fingerprint\":\"$(json_escape "$fp")\""
      stream="$stream}"
      ;;
    reality)
      stream="$stream,\"security\":\"reality\",\"realitySettings\":{\"serverName\":\"$(json_escape "$sni")\",\"fingerprint\":\"$(json_escape "${fp:-chrome}")\",\"publicKey\":\"$(json_escape "$pbk")\",\"shortId\":\"$(json_escape "$sid")\""
      [ -n "$spx" ] && stream="$stream,\"spiderX\":\"$(json_escape "$spx")\""
      stream="$stream}"
      ;;
    *)
      stream="$stream,\"security\":\"none\""
      ;;
  esac

  local flowjson=""
  [ -n "$flow" ] && flowjson=",\"flow\":\"$(json_escape "$flow")\""

  XR_PROTO="vless"
  XR_REMARK="${remark:-$addr:$port}"
  XR_OUTBOUND="{\"protocol\":\"vless\",\"settings\":{\"vnext\":[{\"address\":\"$(json_escape "$addr")\",\"port\":$port,\"users\":[{\"id\":\"$(json_escape "$uuid")\",\"encryption\":\"none\"$flowjson}]}]},\"streamSettings\":{$stream}}"
}

# --- VMess ---
xray_parse_vmess() {
  local body="$1" json
  json=$(printf '%s' "$body" | base64 -d 2>/dev/null)
  [ -z "$json" ] && { echo -e "${RED}vmess: base64 decode failed.${NC}"; return 1; }

  local add port id aid scy net host path tls sni ps
  add=$(_xray_json_raw "$json" add)
  port=$(_xray_json_raw "$json" port)
  id=$(_xray_json_raw "$json" id)
  aid=$(_xray_json_raw "$json" aid)
  scy=$(_xray_json_raw "$json" scy)
  net=$(_xray_json_raw "$json" net)
  host=$(_xray_json_raw "$json" host)
  path=$(_xray_json_raw "$json" path)
  tls=$(_xray_json_raw "$json" tls)
  sni=$(_xray_json_raw "$json" sni)
  ps=$(_xray_json_raw "$json" ps)

  [ -z "$add" ] && { echo -e "${RED}vmess: missing address.${NC}"; return 1; }
  [[ "$port" =~ ^[0-9]+$ ]] || port=443
  [[ "$aid" =~ ^[0-9]+$ ]] || aid=0
  [ -z "$scy" ] && scy="auto"
  [ -z "$net" ] && net="tcp"

  local stream
  case "$net" in
    ws)
      stream="\"network\":\"ws\",\"wsSettings\":{\"path\":\"$(json_escape "$path")\""
      [ -n "$host" ] && stream="$stream,\"headers\":{\"Host\":\"$(json_escape "$host")\"}"
      stream="$stream}"
      ;;
    grpc)
      stream="\"network\":\"grpc\",\"grpcSettings\":{\"serviceName\":\"$(json_escape "$path")\"}"
      ;;
    h2|http)
      stream="\"network\":\"h2\",\"httpSettings\":{\"path\":\"$(json_escape "$path")\""
      [ -n "$host" ] && stream="$stream,\"host\":[\"$(json_escape "$host")\"]"
      stream="$stream}"
      ;;
    *)
      stream="\"network\":\"tcp\""
      ;;
  esac

  if [ "$tls" = "tls" ]; then
    stream="$stream,\"security\":\"tls\",\"tlsSettings\":{\"serverName\":\"$(json_escape "${sni:-$host}")\"}"
  else
    stream="$stream,\"security\":\"none\""
  fi

  XR_PROTO="vmess"
  XR_REMARK="${ps:-$add:$port}"
  XR_OUTBOUND="{\"protocol\":\"vmess\",\"settings\":{\"vnext\":[{\"address\":\"$(json_escape "$add")\",\"port\":$port,\"users\":[{\"id\":\"$(json_escape "$id")\",\"alterId\":$aid,\"security\":\"$(json_escape "$scy")\"}]}]},\"streamSettings\":{$stream}}"
}

# --- Shadowsocks ---
xray_parse_ss() {
  local body="$1" remark=""
  if [[ "$body" == *"#"* ]]; then
    remark=$(url_decode "${body#*#}")
    body="${body%%#*}"
  fi
  body="${body%%\?*}"

  local method pass addr port userinfo hostport dec rest
  if [[ "$body" == *"@"* ]]; then
    userinfo="${body%%@*}"
    hostport="${body#*@}"
    if [[ "$userinfo" != *":"* ]]; then
      userinfo=$(printf '%s' "$userinfo" | base64 -d 2>/dev/null)
    fi
    method="${userinfo%%:*}"
    pass="${userinfo#*:}"
    addr="${hostport%:*}"
    port="${hostport##*:}"
  else
    dec=$(printf '%s' "$body" | base64 -d 2>/dev/null)
    [ -z "$dec" ] && { echo -e "${RED}ss: base64 decode failed.${NC}"; return 1; }
    method="${dec%%:*}"
    rest="${dec#*:}"
    pass="${rest%%@*}"
    hostport="${rest#*@}"
    addr="${hostport%:*}"
    port="${hostport##*:}"
  fi

  if [[ "$addr" == \[*\] ]]; then addr="${addr#[}"; addr="${addr%]}"; fi
  [[ "$port" =~ ^[0-9]+$ ]] || { echo -e "${RED}ss: invalid port.${NC}"; return 1; }

  XR_PROTO="shadowsocks"
  XR_REMARK="${remark:-$addr:$port}"
  XR_OUTBOUND="{\"protocol\":\"shadowsocks\",\"settings\":{\"servers\":[{\"address\":\"$(json_escape "$addr")\",\"port\":$port,\"method\":\"$(json_escape "$method")\",\"password\":\"$(json_escape "$pass")\"}]},\"streamSettings\":{\"network\":\"tcp\",\"security\":\"none\"}}"
}

# --- SOCKS ---
xray_parse_socks() {
  local body="$1" remark=""
  if [[ "$body" == *"#"* ]]; then
    remark=$(url_decode "${body#*#}")
    body="${body%%#*}"
  fi
  body="${body%%\?*}"

  local user="" pass="" addr port userinfo hostport
  if [[ "$body" == *"@"* ]]; then
    userinfo="${body%%@*}"
    hostport="${body#*@}"
    if [[ "$userinfo" != *":"* ]]; then
      userinfo=$(printf '%s' "$userinfo" | base64 -d 2>/dev/null)
    fi
    user="${userinfo%%:*}"
    pass="${userinfo#*:}"
    addr="${hostport%:*}"
    port="${hostport##*:}"
  else
    addr="${body%:*}"
    port="${body##*:}"
  fi

  if [[ "$addr" == \[*\] ]]; then addr="${addr#[}"; addr="${addr%]}"; fi
  [[ "$port" =~ ^[0-9]+$ ]] || { echo -e "${RED}socks: invalid port.${NC}"; return 1; }

  local users=""
  [ -n "$user" ] && users=",\"users\":[{\"user\":\"$(json_escape "$user")\",\"pass\":\"$(json_escape "$pass")\"}]"

  XR_PROTO="socks"
  XR_REMARK="${remark:-$addr:$port}"
  XR_OUTBOUND="{\"protocol\":\"socks\",\"settings\":{\"servers\":[{\"address\":\"$(json_escape "$addr")\",\"port\":$port$users}]},\"streamSettings\":{\"network\":\"tcp\",\"security\":\"none\"}}"
}

# Parse any supported link (or a base64-wrapped one) into XR_* globals.
xray_parse_link() {
  local raw="$1"
  raw="$(printf '%s' "$raw" | tr -d '\r\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -z "$raw" ] && { echo -e "${RED}Empty config.${NC}"; return 1; }

  if [[ ! "$raw" =~ ^(vless|vmess|ss|socks|socks5|trojan):// ]]; then
    local dec
    dec=$(printf '%s' "$raw" | base64 -d 2>/dev/null | tr -d '\r\n')
    if [[ "$dec" =~ ^(vless|vmess|ss|socks|socks5|trojan):// ]]; then
      raw="$dec"
    else
      echo -e "${RED}Unsupported config. Expected vless://, vmess://, ss:// or socks://${NC}"
      return 1
    fi
  fi

  local scheme="${raw%%://*}"
  local body="${raw#*://}"
  case "$scheme" in
    vless) xray_parse_vless "$body" ;;
    vmess) xray_parse_vmess "$body" ;;
    ss) xray_parse_ss "$body" ;;
    socks|socks5) xray_parse_socks "$body" ;;
    *) echo -e "${RED}Unsupported scheme: $scheme${NC}"; return 1 ;;
  esac
}

xray_build_config() {
  local outbound="$1"
  sudo mkdir -p "$(dirname "$XRAY_CONFIG")"
  sudo tee "$XRAY_CONFIG" > /dev/null <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "socks-in",
      "listen": "127.0.0.1",
      "port": $XRAY_SOCKS_PORT,
      "protocol": "socks",
      "settings": { "udp": true, "auth": "noauth" }
    },
    {
      "tag": "http-in",
      "listen": "127.0.0.1",
      "port": $XRAY_HTTP_PORT,
      "protocol": "http",
      "settings": {}
    }
  ],
  "outbounds": [
    $outbound,
    { "tag": "direct", "protocol": "freedom" },
    { "tag": "block", "protocol": "blackhole" }
  ]
}
EOF
}

xray_config_test() {
  xray run -test -c "$XRAY_CONFIG" > /tmp/xray-test.log 2>&1 && return 0
  xray -test -config "$XRAY_CONFIG" > /tmp/xray-test.log 2>&1 && return 0
  return 1
}

xray_install() {
  local was_installed=0
  if xray_installed; then
    was_installed=1
    echo -e "${GREEN}Xray-core already installed: $(xray version 2>/dev/null | head -n1)${NC}"
    read -p "Reinstall / update? [y/N]: " ans
    [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  fi
  if ! run_loading "Installing Xray-core" bash -c 'curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" "https://github.com/XTLS/Xray-install/raw/main/install-release.sh?ezrun_nocache=$(date +%s)-$RANDOM" -o /tmp/xray-install.sh && bash /tmp/xray-install.sh install'; then
    echo -e "${RED}Xray-core installation failed.${NC}"
    return 1
  fi
  xray version 2>/dev/null | head -n1

  # Fresh install: guide the user straight to pasting a config link.
  if [ "$was_installed" -eq 0 ] && [ ! -f "$XRAY_LINK_FILE" ]; then
    echo ""
    echo -e "${YELLOW}Next step: paste your config link so Xray can connect.${NC}"
    read -p "Set config link now? [Y/n]: " ans
    if [[ "$ans" != "n" && "$ans" != "N" ]]; then
      xray_set_link
    fi
  fi
}

xray_set_link() {
  echo -e "${YELLOW}Paste your config link (vless://, vmess://, ss://, socks:// or base64).${NC}"
  echo -e "${YELLOW}Then press Enter.${NC}"
  local link
  read -r link
  [ -z "$link" ] && { echo -e "${RED}Empty input.${NC}"; return 1; }
  if ! xray_parse_link "$link"; then return 1; fi

  xray_state_init
  printf '%s' "$link" | sudo tee "$XRAY_LINK_FILE" > /dev/null
  sudo chmod 600 "$XRAY_LINK_FILE" 2>/dev/null
  printf '%s|%s\n' "$XR_PROTO" "$XR_REMARK" | sudo tee "$XRAY_META_FILE" > /dev/null

  echo -e "${GREEN}Config saved: [$XR_PROTO] $XR_REMARK${NC}"
  read -p "Connect now? [Y/n]: " ans
  if [[ "$ans" != "n" && "$ans" != "N" ]]; then
    xray_connect
  fi
}

xray_connect() {
  if ! xray_installed; then
    echo -e "${RED}Xray-core is not installed. Use option [1] first.${NC}"
    return 1
  fi
  if [ ! -f "$XRAY_LINK_FILE" ]; then
    echo -e "${RED}No config saved. Use option [2] first.${NC}"
    return 1
  fi

  local link
  link=$(sudo cat "$XRAY_LINK_FILE" 2>/dev/null)
  if ! xray_parse_link "$link"; then return 1; fi

  xray_build_config "$XR_OUTBOUND"

  if ! xray_config_test; then
    echo -e "${RED}Config test failed:${NC}"
    tail -n 10 /tmp/xray-test.log
    return 1
  fi

  run_loading "Starting Xray" sudo systemctl restart xray
  sudo systemctl enable xray &> /dev/null
  sleep 1
  xray_ip_cache_clear

  if xray_is_running; then
    echo -e "${GREEN}Connected via $XR_REMARK${NC}"
    echo -e "${YELLOW}SOCKS 127.0.0.1:$XRAY_SOCKS_PORT | HTTP 127.0.0.1:$XRAY_HTTP_PORT${NC}"
  else
    echo -e "${RED}Xray failed to start.${NC}"
    sudo journalctl -u xray -n 15 --no-pager
    return 1
  fi
}

xray_disconnect() {
  run_loading "Stopping Xray" sudo systemctl stop xray
  xray_ip_cache_clear
  echo -e "${YELLOW}Disconnected. Server IP: $(server_public_ip)${NC}"
}

xray_test() {
  if ! xray_is_running; then
    echo -e "${RED}Xray is not running. Connect first.${NC}"
    return 1
  fi
  echo -e "${YELLOW}Direct IP :${NC} $(server_public_ip)"
  echo -e "${YELLOW}Testing SOCKS 127.0.0.1:$XRAY_SOCKS_PORT ...${NC}"
  local ip
  ip=$(curl -s --max-time 10 --socks5-hostname "127.0.0.1:$XRAY_SOCKS_PORT" https://api.ipify.org 2>/dev/null)
  if [ -n "$ip" ]; then
    echo -e "${GREEN}Proxy IP  : $ip${NC}"
    echo -e "${GREEN}Connection OK.${NC}"
  else
    echo -e "${RED}No response through the proxy.${NC}"
    echo -e "${YELLOW}Check: sudo journalctl -u xray -n 30 --no-pager${NC}"
    return 1
  fi
}

xray_show_env() {
  echo -e "${YELLOW}Use these for tools that support a proxy:${NC}"
  echo "export http_proxy=http://127.0.0.1:$XRAY_HTTP_PORT"
  echo "export https_proxy=http://127.0.0.1:$XRAY_HTTP_PORT"
  echo ""
  echo -e "${YELLOW}Or use SOCKS directly:${NC}"
  echo "curl --socks5-hostname 127.0.0.1:$XRAY_SOCKS_PORT https://api.ipify.org"
}

xray_uninstall() {
  read -p "Remove Xray-core completely? [y/N]: " ans
  [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  run_loading "Stopping Xray" sudo systemctl stop xray
  run_loading "Removing Xray-core" bash -c 'curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" "https://github.com/XTLS/Xray-install/raw/main/install-release.sh?ezrun_nocache=$(date +%s)-$RANDOM" -o /tmp/xray-install.sh && bash /tmp/xray-install.sh remove'
  sudo rm -f "$XRAY_LINK_FILE" "$XRAY_META_FILE"
  xray_ip_cache_clear
  echo -e "${GREEN}Xray-core removed.${NC}"
}

xray_menu() {
  while true; do
    clear
    title_box "🛰️  Xray Core"
    if xray_installed; then
      echo -e " Version  : ${GREEN}$(xray version 2>/dev/null | head -n1)${NC}"
    else
      echo -e " Version  : ${RED}not installed${NC}"
      echo -e " ${BLUE}ℹ  Optional: install Xray-core only if this server needs a proxy${NC}"
      echo -e " ${BLUE}   to reach the internet (e.g. blocked servers). SSH is never affected.${NC}"
    fi
    if xray_is_running; then
      echo -e " Status   : ${GREEN}CONNECTED${NC}"
      echo -e " Out IP   : ${GREEN}$(xray_proxy_ip_cached)${NC}"
    else
      echo -e " Status   : ${NC}disconnected${NC}"
      echo -e " Server IP: ${NC}$(server_public_ip_cached)${NC}"
    fi
    if [ -f "$XRAY_META_FILE" ]; then
      echo -e " Config   : ${YELLOW}$(sudo cat "$XRAY_META_FILE" 2>/dev/null)${NC}"
    fi
    echo -e " Local    : SOCKS 127.0.0.1:$XRAY_SOCKS_PORT | HTTP 127.0.0.1:$XRAY_HTTP_PORT"
    echo ""
    if xray_installed; then
      echo -e "${YELLOW} [1] → ${NC} Update / Reinstall Xray-core"
    else
      echo -e "${GREEN} [1] → ${NC} ${GREEN}Install Xray-core (optional)${NC}"
    fi
    echo -e "${YELLOW} [2] → ${NC} Set config link (paste)"
    echo -e "${YELLOW} [3] → ${NC} Connect (background)"
    echo -e "${YELLOW} [4] → ${NC} Disconnect"
    echo -e "${YELLOW} [5] → ${NC} Test connection"
    echo -e "${YELLOW} [6] → ${NC} Show proxy env (manual use)"
    echo -e "${YELLOW} [7] → ${NC} Uninstall Xray-core"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in
      1) xray_install; read -p "Press Enter to continue..." ;;
      2) xray_set_link; read -p "Press Enter to continue..." ;;
      3) xray_connect; read -p "Press Enter to continue..." ;;
      4) xray_disconnect; read -p "Press Enter to continue..." ;;
      5) xray_test; read -p "Press Enter to continue..." ;;
      6) xray_show_env; read -p "Press Enter to continue..." ;;
      7) xray_uninstall; read -p "Press Enter to continue..." ;;
      0) break ;;
      *) echo "Wrong Choice!"; read -p "Press Enter to continue..." ;;
    esac
  done
}

main_menu () {
  while true; do
    clear
    title_box "🚀 Main Menu"

    # ── Xray Core: optional, visually separated so it stands out ──
    local xr_div xr_w
    xr_w=$(tput cols 2>/dev/null)
    [[ "$xr_w" =~ ^[0-9]+$ ]] || xr_w=80
    [ "$xr_w" -lt 20 ] && xr_w=80
    xr_div=$(printf '═%.0s' $(seq 1 $((xr_w - 2))))
    if xray_is_running; then
      echo -e "${GREEN}${xr_div}${NC}"
      echo -e "${GREEN} 🛰️  [1] Xray Core  ● CONNECTED  →  $(xray_proxy_ip_cached)${NC}"
      echo -e "${GREEN}     Downloads are routed through your config.${NC}"
      echo -e "${GREEN}${xr_div}${NC}"
    elif xray_installed; then
      echo -e "${YELLOW}${xr_div}${NC}"
      echo -e "${YELLOW} 🛰️  [1] Xray Core  ○ installed, not connected${NC}"
      echo -e "${YELLOW}     Open it to set a config link and connect.${NC}"
      echo -e "${YELLOW}${xr_div}${NC}"
    else
      echo -e "${BLUE}${xr_div}${NC}"
      echo -e "${BLUE} 🛰️  [1] Xray Core  (optional) — install & route downloads${NC}"
      echo -e "${BLUE}     Useful on blocked servers. SSH is never affected.${NC}"
      echo -e "${BLUE}     Skip it if this server has direct internet access.${NC}"
      echo -e "${BLUE}${xr_div}${NC}"
    fi
    echo ""
    echo -e "${YELLOW} [2] → ${NC}  💻 System Settings${NC}"
    echo -e "${YELLOW} [3] → ${NC}  🪞 Mirrors${NC}"
    echo -e "${YELLOW} [4] → ${NC}  🚇 Tunnels${NC}"
    echo -e "${YELLOW} [5] → ${NC}  🚇 Reverse Tunnels${NC}"
    echo -e "${YELLOW} [6] → ${NC}  📅 Panels${NC}"
    echo -e "${YELLOW} [7] → ${NC}  🧱 Firewall & Security [Coming soon!]${NC}"
    footer_box
    echo -e "${RED} [0] →   Exit${NC}"
    read -p "Select an Item: " item
    case $item in
      1)
        clear
        xray_menu
        ;;
      2)
        clear
        system_settings
        ;;
      3)
        clear
        mirrors_menu
        ;;
      4)
      clear
        tunnels_menu
        ;;
      5)
      clear
        reverse_tunnels_menu
        ;;
      6)
        clear
        panels_menu
        ;;
      7)
        clear
        echo -e "Coming soon...!"
        read -p "Press Enter to continue..."
        ;;
      0)
        clear
        echo -e "${YELLOW}Goodbye!${NC}"
        break
        ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

install_3x_ui () {
  echo -e "${GREEN}Installing 3XUI by MHSanaei${NC}";
  bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh) &> /dev/null &
  show_progress $!
  x-ui settings
  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Installed Successfully!${NC}"
  echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 'x-ui settings' command later.${NC}"
  echo -e "${NC}==============================================${NC}"
}

uninstall_x_ui () {
  x-ui uninstall &> /dev/null
}

menu_x_ui_alireza () {
  while true; do
    clear
    title_box "📅 X-UI/Alireza Menu"
    echo -e "${YELLOW} [1] → ${NC} Install"
    echo -e "${YELLOW} [2] → ${NC} View Settings"
    echo -e "${YELLOW} [3] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
    1)
      clear
      install_xui_alireza
    ;;
    2)
    clear
    x-ui settings
    read -p "Press Enter to continue..."
    ;;
    3)
    clear
    x-ui uninstall
    read -p "Press Enter to continue..."
    ;;
    0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

menu_3x_ui () {
  while true; do
    clear
    title_box "📅 3X-UI/Sanaei Menu"
    echo -e "${YELLOW} [1] → ${NC} Install"
    echo -e "${YELLOW} [2] → ${NC} View Settings"
    echo -e "${YELLOW} [3] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
    1)
      clear
      install_3x_ui
    ;;
    2)
    clear
    x-ui settings
    read -p "Press Enter to continue..."
    ;;
    3)
    clear
    x-ui uninstall
    read -p "Press Enter to continue..."
    ;;
    0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

install_xui_alireza () {
  echo -e "${GREEN}Installing X-UI by Alireza0${NC}";
  bash <(curl -Ls https://raw.githubusercontent.com/alireza0/x-ui/master/install.sh) &> /dev/null &
  show_progress $!
  x-ui settings
  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Installed Successfully!${NC}"
  echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 'x-ui settings' command later.${NC}"
  echo -e "${NC}==============================================${NC}"
}

install_marzban_sqlite () {
  echo -e "${GREEN}Installing Marzban SQLite${NC}"
  sudo bash -c "$(curl -sL https://github.com/Gozargah/Marzban-scripts/raw/master/marzban.sh)" @ install
  read -p "Press Enter to continute..."
}

install_marzban_mysql () {
  echo -e "${GREEN}Installing Marzban MySQL${NC}"
  sudo bash -c "$(curl -sL https://github.com/Gozargah/Marzban-scripts/raw/master/marzban.sh)" @ install --database mysql
  read -p "Press Enter to continute..."
}

install_marzban_mariadb () {
  echo -e "${GREEN}Installing Marzban MariaDB${NC}"
  sudo bash -c "$(curl -sL https://github.com/Gozargah/Marzban-scripts/raw/master/marzban.sh)" @ install --database mariadb
  read -p "Press Enter to continute..."
}

install_marzban_node () {
  echo -e "${GREEN}Installing Marzban Node${NC}"
  read -p "Enter your node name: " nodename
  sudo bash -c "$(curl -sL https://github.com/Gozargah/Marzban-scripts/raw/master/marzban-node.sh)" @ install --name $nodename
  read -p "Press Enter to continute..."
}



menu_marzban () {
  while true; do
    clear
    title_box "📅 Marzban Menu"
    echo -e "${YELLOW} [1] → ${NC} Install [SQLite]"
    echo -e "${YELLOW} [2] → ${NC} Install [MySQL]"
    echo -e "${YELLOW} [3] → ${NC} Install [MariaDB]"
    echo -e "${YELLOW} [4] → ${NC} Nodes"
    echo -e "${YELLOW} [5] → ${NC} Create Admin"
    echo -e "${YELLOW} [6] → ${NC} Instant Backup"
    echo -e "${YELLOW} [7] → ${NC} Marzban Status"
    echo -e "${YELLOW} [8] → ${NC} Marzban Restart"
    echo -e "${YELLOW} [9] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
    1)
      clear
      install_marzban_sqlite
    ;;
    2)
      clear
      install_marzban_mysql
    ;;
    3)
      clear
      install_marzban_mariadb
    ;;
    4)
      clear
      install_marzban_node
    ;;
    5)
      clear
      marzban cli admin create
      read -p "Press Enter to continute..."
    ;;
    6)
      clear
      marzban backup
      read -p "Press Enter to continute..."
    ;;
    7)
      clear
      marzban status
      read -p "Press Enter to continute..."
    ;;
    8)
      clear
      marzban restart
      read -p "Press Enter to continute..."
    ;;
    9)
      clear
      marzban uninstall
      read -p "Press Enter to continute..."
    ;;
    0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

panels_menu () {
    while true; do
    clear
    title_box "📅 Panels Menu"
    echo -e "${YELLOW} [1] → ${NC} 3X-UI/Sanaei"
    echo -e "${YELLOW} [2] → ${NC} X-UI/Alireza"
    echo -e "${YELLOW} [3] → ${NC} Marzban"
    echo -e "${YELLOW} [4] → ${NC} Marzneshin [Coming Soon!]"
    echo -e "${YELLOW} [5] → ${NC} S-UI"
    echo -e "${YELLOW} [6] → ${NC} PasarGuard"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        menu_3x_ui
        ;;
      2)
        clear
        menu_x_ui_alireza
        ;;
      3)
        clear
        menu_marzban
        ;;
      4)
        clear
        echo "Marzneshin will be added soon"; # TODO 
        read -p "Press Enter to continue..."
        ;;
      5)
        clear
        echo -e "${GREEN}Installing S-UI by Alireza0${NC}";
        bash <(curl -Ls https://raw.githubusercontent.com/alireza0/s-ui/master/install.sh) &> /dev/null &
        show_progress $!
        s-ui settings
        echo -e "${NC}==============================================${NC}"
        echo -e "${YELLOW}Important note:${NC}"
        echo -e "${YELLOW}Installed Successfully!${NC}"
        echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 's-ui settings' command later.${NC}"
        echo -e "${NC}==============================================${NC}"
        read -p "Press Enter to continue..."
        ;;
      6)
        clear
        menu_pasarguard
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

PASARGUARD_SCRIPT_URL="https://github.com/PasarGuard/scripts/raw/main/pasarguard.sh"

install_pasarguard () {
  local db="$1"
  clear
  echo -e "${GREEN}Installing PasarGuard Panel${NC}"
  if [[ -n "$db" ]]; then
    echo -e "${BLUE}Database: ${YELLOW}$db${NC}"
  else
    echo -e "${BLUE}Database: ${YELLOW}SQLite${NC}"
  fi
  echo -e "${YELLOW}Downloading installer...${NC}"

  if ! curl -fsSL "$PASARGUARD_SCRIPT_URL" -o /tmp/pg.sh; then
    echo -e "${RED}Failed to download the PasarGuard installer.${NC}"
    echo -e "${YELLOW}Fix: set a working DNS (System Settings → DNS Settings) and retry.${NC}"
    return 1
  fi

  if [[ -n "$db" ]]; then
    sudo bash /tmp/pg.sh install --database "$db"
  else
    sudo bash /tmp/pg.sh install
  fi

  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Files: /opt/pasarguard | Config: /opt/pasarguard/.env | Data: /var/lib/pasarguard${NC}"
  echo -e "${YELLOW}Dashboard is not reachable by IP. Issue an SSL certificate and open https://YOUR_DOMAIN:8000/dashboard/${NC}"
  echo -e "${YELLOW}For local access use SSH port forwarding to http://localhost:8000/dashboard/${NC}"
  echo -e "${NC}==============================================${NC}"
}

uninstall_pasarguard () {
  clear
  read -p "Are you sure you want to uninstall PasarGuard? [y/N]: " confirm
  if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
    echo -e "${YELLOW}Cancelled.${NC}"
    return 0
  fi
  if ! curl -fsSL "$PASARGUARD_SCRIPT_URL" -o /tmp/pg.sh; then
    echo -e "${RED}Failed to download the PasarGuard installer.${NC}"
    return 1
  fi
  sudo bash /tmp/pg.sh uninstall
}

menu_pasarguard () {
  while true; do
    clear
    title_box "📅 PasarGuard Menu"
    echo -e "${YELLOW} [1] → ${NC} Install [TimescaleDB - Recommended]"
    echo -e "${YELLOW} [2] → ${NC} Install [PostgreSQL]"
    echo -e "${YELLOW} [3] → ${NC} Install [MySQL]"
    echo -e "${YELLOW} [4] → ${NC} Install [MariaDB]"
    echo -e "${YELLOW} [5] → ${NC} Install [SQLite]"
    echo -e "${YELLOW} [6] → ${NC} View Help"
    echo -e "${YELLOW} [7] → ${NC} Uninstall"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in
      1)
        install_pasarguard "timescaledb"
        read -p "Press Enter to continue..."
        ;;
      2)
        install_pasarguard "postgresql"
        read -p "Press Enter to continue..."
        ;;
      3)
        install_pasarguard "mysql"
        read -p "Press Enter to continue..."
        ;;
      4)
        install_pasarguard "mariadb"
        read -p "Press Enter to continue..."
        ;;
      5)
        install_pasarguard ""
        read -p "Press Enter to continue..."
        ;;
      6)
        clear
        if curl -fsSL "$PASARGUARD_SCRIPT_URL" -o /tmp/pg.sh; then
          sudo bash /tmp/pg.sh --help
        else
          echo -e "${RED}Failed to download the PasarGuard installer.${NC}"
        fi
        read -p "Press Enter to continue..."
        ;;
      7)
        uninstall_pasarguard
        read -p "Press Enter to continue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
    esac
  done
}

system_settings () {
  while true; do
    clear
    title_box "💻 System Settings"
    echo -e "${YELLOW} [1] → ${NC} Update"
    echo -e "${YELLOW} [2] → ${NC} Update & Upgrade"
    echo -e "${YELLOW} [3] → ${NC} DNS Settings"
    echo -e "${YELLOW} [4] → ${NC} Hostname Settings"
    echo -e "${YELLOW} [5] → ${NC} Timezone Settings"
    echo -e "${YELLOW} [6] → ${NC} Password Settings"
    echo -e "${YELLOW} [7] → ${NC} Certificate Management"
    echo -e "${YELLOW} [8] → ${NC} Network Information"
    echo -e "${YELLOW} [9] → ${NC} Install Softwares"
    echo -e "${YELLOW} [10] → ${NC} IPv6 Settings"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
      clear
        update_system
        read -p "Press Enter to continue..."
        ;;
      2)
      clear
        upgrade_system
        read -p "Press Enter to continue..."
        ;;
      3)
      clear
      dns_menu
        ;;
      4)
      clear
        setHostname
        read -p "Press Enter to continue..."
        ;;
      5)
      clear
        set_timezone
        read -p "Press Enter to continue..."
        ;;
      6)
      clear
        change_password
        read -p "Press Enter to continue..."
        ;;
      7)
      clear
        install_certbot
        getCert
        read -p "Press Enter to continue..."
        ;;
      8)
      clear
        network_information
        read -p "Press Enter to continue..."
        ;;
      9)
      clear
        install_software
        ;;
      10)
      clear
        ipv6_menu
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

ipv6_status() {
  local val
  val=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null)
  if [ "$val" = "1" ]; then
    echo -e "${RED}Disabled${NC}"
  elif [ "$val" = "0" ]; then
    echo -e "${GREEN}Enabled${NC}"
  else
    echo -e "${YELLOW}Unknown${NC}"
  fi
}

ipv6_ping_test() {
  local state
  state=$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null)
  if [ "$state" = "1" ]; then
    echo -e "\n${YELLOW}IPv6 is disabled, skipping connectivity test.${NC}"
    return 0
  fi

  echo -e "\n${YELLOW}Running IPv6 connectivity tests...${NC}"

  # Prefer 'ping -6'; fall back to 'ping6' if the old binary exists.
  local pingcmd=""
  if ping -6 -c 1 -W 1 127.0.0.1 > /dev/null 2>&1 || command -v ping > /dev/null 2>&1; then
    pingcmd="ping -6"
  elif command -v ping6 > /dev/null 2>&1; then
    pingcmd="ping6"
  else
    echo -e "${RED}ping is not available. Install iputils-ping.${NC}"
    return 1
  fi

  local targets=("2606:4700:4700::1111" "2001:4860:4860::8888")
  local ok=0
  for t in "${targets[@]}"; do
    printf " %-24s → " "$t"
    # 'timeout' guarantees we never hang, even if DNS/route stalls.
    if timeout 6 $pingcmd -c 2 -W 2 "$t" > /dev/null 2>&1; then
      echo -e "${GREEN}OK${NC}"
      ((ok++))
    else
      echo -e "${RED}FAILED${NC}"
    fi
  done

  # Hostname test is done last and with a hard timeout, since DNS may hang.
  printf " %-24s → " "ipv6.google.com"
  if timeout 8 $pingcmd -c 2 -W 2 "ipv6.google.com" > /dev/null 2>&1; then
    echo -e "${GREEN}OK${NC}"
    ((ok++))
  else
    echo -e "${RED}FAILED${NC}"
  fi

  echo ""
  if [ "$ok" -eq 0 ]; then
    echo -e "${RED}No IPv6 connectivity detected.${NC}"
  else
    echo -e "${GREEN}$ok/3 IPv6 targets reachable.${NC}"
  fi
}

ipv6_ssh_is_v6() {
  # $SSH_CONNECTION = "client_ip client_port server_ip server_port"
  local server_ip
  server_ip=$(echo "${SSH_CONNECTION:-}" | awk '{print $3}')
  [[ "$server_ip" == *:* ]]
}

ipv6_sshd_v6_only() {
  # True when sshd listens on IPv6 but NOT on IPv4. Disabling IPv6 in that
  # state locks you out of the server completely.
  local v4 v6
  v4=$(ss -tlnH 2>/dev/null | awk '{print $4}' | grep -cE '^(0\.0\.0\.0|\*|127\.0\.0\.1):22$')
  v6=$(ss -tlnH 2>/dev/null | awk '{print $4}' | grep -cE '^\[::\]:22$')
  [ "$v6" -gt 0 ] && [ "$v4" -eq 0 ]
}

ipv6_cancel_rollback() {
  sudo systemctl stop ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.timer &> /dev/null
  sudo systemctl reset-failed ezrun-ipv6-rollback.service &> /dev/null
}

ipv6_set() {
  local state="$1"   # disable | enable
  local value
  if [ "$state" = "disable" ]; then
    value=1
  else
    value=0
  fi

  # Disabling IPv6 while connected over IPv6 kills the SSH session instantly.
  if [ "$state" = "disable" ] && ipv6_ssh_is_v6; then
    echo -e "${RED}You are connected to this server over IPv6.${NC}"
    echo -e "${RED}Disabling IPv6 now would drop your SSH session.${NC}"
    echo -e "${YELLOW}Connect over IPv4 first, then run this again.${NC}"
    return 1
  fi

  # If sshd only listens on IPv6, disabling IPv6 makes the server unreachable.
  if [ "$state" = "disable" ] && ipv6_sshd_v6_only; then
    echo -e "${RED}sshd is listening on IPv6 only.${NC}"
    echo -e "${RED}Disabling IPv6 would lock you out of this server.${NC}"
    echo -e "${YELLOW}Fix /etc/ssh/sshd_config first: set 'ListenAddress 0.0.0.0' and 'AddressFamily any', then restart ssh.${NC}"
    return 1
  fi

  local conf="/etc/sysctl.conf"
  sudo cp "$conf" "${conf}.bak" &> /dev/null

  # Remove any previous lines we manage, then append the new value.
  # NOTE: loopback (lo) is intentionally left alone so local services
  # that bind to ::1 keep working.
  sudo sed -i '/^net\.ipv6\.conf\.all\.disable_ipv6/d; /^net\.ipv6\.conf\.default\.disable_ipv6/d; /^net\.ipv6\.conf\.lo\.disable_ipv6/d' "$conf"
  {
    echo "net.ipv6.conf.all.disable_ipv6 = $value"
    echo "net.ipv6.conf.default.disable_ipv6 = $value"
  } | sudo tee -a "$conf" > /dev/null

  # Apply immediately without reboot.
  run_loading "Applying IPv6 setting" sudo sysctl -w net.ipv6.conf.all.disable_ipv6=$value
  sudo sysctl -w net.ipv6.conf.default.disable_ipv6=$value > /dev/null

  if [ "$state" = "disable" ]; then
    echo -e "${GREEN}IPv6 disabled in $conf and applied.${NC}"
  else
    echo -e "${GREEN}IPv6 enabled in $conf and applied.${NC}"
  fi
  echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"

  # Safety net: make sure IPv4 still works, otherwise roll back.
  if ! timeout 5 ping -4 -c 1 -W 2 1.1.1.1 > /dev/null 2>&1; then
    echo -e "${RED}IPv4 connectivity check failed after the change. Rolling back...${NC}"
    sudo sysctl -w net.ipv6.conf.all.disable_ipv6=0 > /dev/null
    sudo sysctl -w net.ipv6.conf.default.disable_ipv6=0 > /dev/null
    sudo sed -i '/^net\.ipv6\.conf\.all\.disable_ipv6/d; /^net\.ipv6\.conf\.default\.disable_ipv6/d' "$conf"
    echo -e "${YELLOW}Rolled back. IPv6 is enabled again.${NC}"
    return 1
  fi
  echo -e "${GREEN}IPv4 connectivity OK.${NC}"

  if [ "$state" = "disable" ]; then
    # Dead-man switch: if this session dies (or you lose SSH), IPv6 is
    # restored automatically after 3 minutes.
    if command -v systemd-run > /dev/null 2>&1; then
      sudo systemd-run --on-active=180 --unit=ezrun-ipv6-rollback \
        /bin/sh -c 'sysctl -w net.ipv6.conf.all.disable_ipv6=0; sysctl -w net.ipv6.conf.default.disable_ipv6=0; sed -i "/disable_ipv6/d" /etc/sysctl.conf' &> /dev/null
      echo -e "${YELLOW}Safety: IPv6 will be re-enabled automatically in 3 minutes unless you confirm.${NC}"
      read -p "Press Enter to KEEP IPv6 disabled (cancels the auto-rollback)... " _
      ipv6_cancel_rollback
      echo -e "${GREEN}Auto-rollback cancelled. IPv6 stays disabled.${NC}"
    fi
  else
    ipv6_cancel_rollback
  fi
}

ipv6_menu () {
  while true; do
    clear
    title_box "🌐 IPv6 Settings"
    echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"
    echo ""
    echo -e "${YELLOW} [1] → ${NC} Disable IPv6"
    echo -e "${YELLOW} [2] → ${NC} Enable IPv6"
    echo -e "${YELLOW} [3] → ${NC} Test IPv6 Connectivity (ping)"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in
      1)
        clear
        if ipv6_set disable; then
          ipv6_ping_test
        fi
        read -p "Press Enter to continue..."
        ;;
      2)
        clear
        ipv6_set enable
        ipv6_ping_test
        read -p "Press Enter to continue..."
        ;;
      3)
        clear
        ipv6_ping_test
        read -p "Press Enter to continue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
    esac
  done
}

uninstall_software() {
    local pkg="$1"
    
    echo -e "${YELLOW}Removing $pkg completely...${NC}"
    
    sudo systemctl stop "$pkg" 2>/dev/null
    sudo systemctl disable "$pkg" 2>/dev/null
    
    run_loading "Purging $pkg" sudo apt-get purge --auto-remove "$pkg" -y
    run_loading "Cleaning up" sudo apt-get autoremove -y
    sudo apt-get clean
    
    hash -r
    
    sudo rm -rf \
        "/etc/$pkg" \
        "/var/lib/$pkg" \
        "/usr/share/$pkg" \
        "/usr/sbin/$pkg" \
        "/usr/bin/$pkg"
        
    sudo updatedb
    echo -e "${GREEN}$pkg successfully removed!${NC}"
}

check_installed() {
    local pkg="$1"
    
    hash -r 2>/dev/null
    
    if command -v "$pkg" >/dev/null 2>&1 || \
       dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
        return 0
    else
        return 1
    fi
}


show_progress() {
    local pid=$1
    local spinstr='|/-\'
    local idx=0
    while kill -0 "$pid" 2>/dev/null; do
        printf '[%s]\r' "${spinstr:idx%4:1}"
        sleep 0.1
        ((idx++))
    done
    printf ' \r'
}

# Run a command in the background while showing a spinner + elapsed time.
# Usage: run_loading "Message" command [args...]
# Output of the command is captured; on failure the last lines are shown.
# Download a URL bypassing every cache layer (CDN, proxy, local).
# Usage: fetch_fresh <url> <output>
fetch_fresh() {
    local url="$1" out="$2" sep="?"
    [[ "$url" == *"?"* ]] && sep="&"
    local bust="ezrun_nocache=$(date +%s)-$RANDOM"
    curl -fsSL \
        -H 'Cache-Control: no-cache, no-store, max-age=0' \
        -H 'Pragma: no-cache' \
        -H 'Expires: 0' \
        "${url}${sep}${bust}" -o "$out"
}

# Print a URL with a cache-busting query parameter.
# Usage: fresh_url <url>
fresh_url() {
    local url="$1" sep="?"
    [[ "$url" == *"?"* ]] && sep="&"
    printf '%s%s%s' "$url" "$sep" "ezrun_nocache=$(date +%s)-$RANDOM"
}

run_loading() {
    local msg="$1"; shift
    local logf
    logf=$(mktemp 2>/dev/null || echo "/tmp/ezrun-loading.$$")

    # If the Xray background proxy is up, route downloads through it.
    local proxy_env=()
    if xray_is_running; then
        proxy_env=(env "http_proxy=http://127.0.0.1:$XRAY_HTTP_PORT" "https_proxy=http://127.0.0.1:$XRAY_HTTP_PORT" "HTTP_PROXY=http://127.0.0.1:$XRAY_HTTP_PORT" "HTTPS_PROXY=http://127.0.0.1:$XRAY_HTTP_PORT")
    fi

    # Non-interactive so apt/debconf never blocks waiting for a TTY.
    DEBIAN_FRONTEND=noninteractive "${proxy_env[@]}" "$@" > "$logf" 2>&1 &
    local pid=$!
    local spinstr='|/-\'
    local idx=0 start now
    start=$(date +%s)

    while kill -0 "$pid" 2>/dev/null; do
        now=$(date +%s)
        printf "\r${BLUE}[%s]${NC} %s ... %ss " "${spinstr:idx%4:1}" "$msg" "$((now - start))"
        sleep 0.1
        ((idx++))
    done

    wait "$pid"
    local rc=$?
    now=$(date +%s)
    printf "\r\033[K"

    if [ "$rc" -eq 0 ]; then
        echo -e "${GREEN}[✔]${NC} $msg ${GREEN}done${NC} ($((now - start))s)"
    else
        echo -e "${RED}[✖]${NC} $msg ${RED}failed${NC} ($((now - start))s)"
        if [ -s "$logf" ]; then
            echo -e "${YELLOW}--- last output ---${NC}"
            tail -n 15 "$logf"
            echo -e "${YELLOW}-------------------${NC}"
        fi
    fi

    rm -f "$logf" 2>/dev/null
    return "$rc"
}

install_software () {
    while true; do
    clear
    title_box "🔴 Install software"
    echo -e "${YELLOW} [1] → ${NC} Docker"
    echo -e "${YELLOW} [2] → ${NC} Internal Registries (Mirrors)"
    echo -e "${YELLOW} [3] → ${NC} Haproxy"
    echo -e "${YELLOW} [4] → ${NC} Nginx"
    echo -e "${YELLOW} [5] → ${NC} Apache"
    echo -e "${YELLOW} [6] → ${NC} UFW"
    echo -e "${YELLOW} [7] → ${NC} jq"
    echo -e "${YELLOW} [8] → ${NC} netplan"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        if check_installed "docker"; then
            echo "Docker is already installed!"
            read -p "Do you want to remove this software? [y/n]: " ask
              if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
                uninstall_software "docker"
              else
                continue
              fi
        else
            echo -e "${YELLOW}Note: If your server is inside Iran, set DNS first (System Settings → DNS Settings) to avoid download failures.${NC}"
            echo "Installing Docker..."
            if check_installed "curl"; then
              echo -e "${GREEN}Curl already installed!${NC}"
            else
              run_loading "Installing curl" apt install curl -y
            fi
            if ! getent hosts get.docker.com > /dev/null 2>&1; then
              echo -e "${RED}Warning: get.docker.com could not be resolved. Set DNS first (System Settings → DNS Settings).${NC}"
            fi
            if run_loading "Downloading Docker install script" fetch_fresh https://get.docker.com /tmp/get-docker.sh; then
              if run_loading "Installing Docker" sh /tmp/get-docker.sh; then
                docker -v
              else
                echo -e "${RED}Docker installation failed. See the output above.${NC}"
              fi
              rm -f /tmp/get-docker.sh
            else
              rm -f /tmp/get-docker.sh
              echo -e "${RED}Failed to download the Docker install script (HTTP 403 / blocked).${NC}"
              echo -e "${YELLOW}Fix: go to System Settings → DNS Settings, pick a working DNS, then retry.${NC}"
            fi
        fi
        read -p "Press Enter to conitnue..."
        ;;
      2)
        clear
        set_docker_mirror
        read -p "Press Enter to conitnue..."
        ;;
      3)
      clear
      if check_installed "haproxy"; then
          echo -e "${GREEN}Haproxy is already installed!${NC}"
          read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "haproxy"
          else
            continue
          fi
      else
        run_loading "Installing Haproxy" apt install haproxy -y
        haproxy -v
        read -p "Press Enter to continue..."
      fi
      ;;
      4)
      clear
      if check_installed "nginx"; then
          echo -e "${GREEN}nginx already installed!${NC}"
          read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "nginx"
          else
            continue
          fi
      else
        run_loading "Installing nginx" apt install nginx -y
        nginx -v
      fi
      read -p "Press Enter to continue..."
      ;;
      5)
      clear
      if check_installed "apache2"; then
        apache2 -v
        echo -e "${GREEN}apache2 already installed!${NC}"
        read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "apache2"
          else
            continue
          fi
      else
        run_loading "Installing apache2" apt install apache2 -y
        apache2 -v
      fi
      read -p "Press Enter to continue..."
      ;;
      6)
      clear
      if check_installed "ufw"; then
        ufw --version
        echo -e "${GREEN}ufw already installed!${NC}"
        read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "ufw"
          else
            continue
          fi
      else
        run_loading "Installing ufw" apt install ufw -y
        ufw --version
      fi
      read -p "Press Enter to continue..."
      ;;
      7)
      clear
      if check_installed "jq"; then
        jq --version
        echo -e "${GREEN}jq already installed!${NC}"
        read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "jq"
          else
            continue
          fi
      else
        run_loading "Installing jq" apt install jq -y
        jq --version
      fi
      read -p "Press Enter to continue..."
      ;;
      8)
      clear
      if check_installed "netplan.io"; then
        netplan --version > /dev/null
        echo -e "${GREEN}netplan already installed!${NC}"
        read -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "netplan.io"
          else
            continue
          fi
      else
        run_loading "Installing netplan" apt install netplan.io -y
        netplan --version > /dev/null
      fi
      read -p "Press Enter to continue..."
      ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

set_docker_mirror () {
  # Delegates to the shared Mirrors framework (auto-select + manual list).
  mirror_menu "🐳 Docker Registry Mirrors" "/v2/" apply_docker_mirror docker "${DOCKER_MIRRORS[@]}"
}

# ============================================================
#  MIRRORS
#  Each mirror type has a list of "Name|URL" candidates.
#  Add new providers (Liara, Kargadan, Arvan, ...) to the arrays.
# ============================================================

# --- Ubuntu / Debian APT ---
APT_MIRRORS=(
  "Official|http://archive.ubuntu.com/ubuntu"
  "ArvanCloud|https://mirror.arvancloud.ir/ubuntu"
  "Liara|https://mirror.liara.ir/ubuntu"
  "Kargadan|https://mirror.kargadan.com/ubuntu"
)

# --- npm ---
NPM_MIRRORS=(
  "Official|https://registry.npmjs.org"
  "ArvanCloud|https://npm.arvancloud.ir"
  "Liara|https://npm.liara.ir"
  "Kargadan|https://npm.kargadan.com"
)

# --- pip / PyPI ---
PIP_MIRRORS=(
  "Official|https://pypi.org/simple"
  "ArvanCloud|https://pypi.arvancloud.ir/simple"
  "Liara|https://pypi.liara.ir/simple"
  "Kargadan|https://pypi.kargadan.com/simple"
)

# --- Yarn ---
YARN_MIRRORS=(
  "Official|https://registry.yarnpkg.com"
  "ArvanCloud|https://npm.arvancloud.ir"
  "Liara|https://npm.liara.ir"
  "Kargadan|https://npm.kargadan.com"
)

# --- Docker registry ---
DOCKER_MIRRORS=(
  "ArvanCloud|https://docker.arvancloud.ir"
  "Liara|https://docker.liara.ir"
  "Kargadan|https://docker.kargadan.com"
)

# Test a mirror URL. Returns latency in seconds on success, empty on failure.
# Usage: mirror_test <url> [probe_path]
mirror_test() {
  local url="$1"
  local probe="${2:-/}"
  local result code t
  result=$(curl -o /dev/null -s -w '%{http_code} %{time_total}' \
    --connect-timeout 5 --max-time 10 "${url}${probe}" 2>/dev/null)
  code="${result%% *}"
  t="${result##* }"
  if [[ "$code" =~ ^(200|301|302|401|403)$ && -n "$t" ]]; then
    echo "$t"
  fi
}

# Pick the fastest reachable mirror from a list.
# Usage: mirror_pick <probe_path> "Name|URL" ...
# Sets globals: MIRROR_BEST_NAME, MIRROR_BEST_URL, MIRROR_BEST_TIME
mirror_pick() {
  local probe="$1"; shift
  MIRROR_BEST_NAME=""
  MIRROR_BEST_URL=""
  MIRROR_BEST_TIME=""

  local entry name url t
  for entry in "$@"; do
    name="${entry%%|*}"
    url="${entry##*|}"
    printf " %-14s → " "$name"
    t=$(mirror_test "$url" "$probe")
    if [ -n "$t" ]; then
      echo -e "${GREEN}OK${NC} (${t}s)"
      if [[ -z "$MIRROR_BEST_TIME" ]] || awk "BEGIN{exit !($t < $MIRROR_BEST_TIME)}"; then
        MIRROR_BEST_TIME="$t"
        MIRROR_BEST_NAME="$name"
        MIRROR_BEST_URL="$url"
      fi
    else
      echo -e "${RED}FAILED${NC}"
    fi
  done

  [ -n "$MIRROR_BEST_URL" ]
}

# --- APT ---
apply_apt_mirror() {
  local url="$1"
  local codename distro_id
  codename=$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-stable}")
  distro_id=$(. /etc/os-release 2>/dev/null; echo "${ID:-ubuntu}")

  # Back up whatever exists before touching it.
  [ -f /etc/apt/sources.list ] && sudo cp -a /etc/apt/sources.list "/etc/apt/sources.list.ezrun.bak" 2>/dev/null
  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    sudo cp -a /etc/apt/sources.list.d/ubuntu.sources "/etc/apt/sources.list.d/ubuntu.sources.ezrun.bak" 2>/dev/null
  fi
  if [ -f /etc/apt/sources.list.d/debian.sources ]; then
    sudo cp -a /etc/apt/sources.list.d/debian.sources "/etc/apt/sources.list.d/debian.sources.ezrun.bak" 2>/dev/null
  fi

  if [ "$distro_id" = "ubuntu" ] && [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    # Ubuntu 24.04+ deb822 format
    sudo tee /etc/apt/sources.list.d/ubuntu.sources > /dev/null <<EOF
Types: deb
URIs: $url
Suites: $codename $codename-updates $codename-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: $url
Suites: $codename-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
  elif [ "$distro_id" = "debian" ]; then
    sudo tee /etc/apt/sources.list > /dev/null <<EOF
deb $url $codename main contrib non-free non-free-firmware
deb $url $codename-updates main contrib non-free non-free-firmware
deb $url $codename-backports main contrib non-free non-free-firmware
deb $url ${codename}-security main contrib non-free non-free-firmware
EOF
  else
    sudo tee /etc/apt/sources.list > /dev/null <<EOF
deb $url $codename main restricted universe multiverse
deb $url $codename-updates main restricted universe multiverse
deb $url $codename-backports main restricted universe multiverse
deb $url $codename-security main restricted universe multiverse
EOF
  fi

  echo -e "${YELLOW}[INFO]: APT mirror set to $url ($distro_id/$codename).${NC}"
  run_loading "Refreshing APT index" sudo apt update
}

# --- npm ---
apply_npm_mirror() {
  local url="$1"
  if ! command -v npm > /dev/null 2>&1; then
    echo -e "${RED}npm is not installed. Install Node.js/npm first.${NC}"
    return 1
  fi
  npm config set registry "$url"
  echo -e "${GREEN}npm registry set to $url${NC}"
  echo -e "${YELLOW}Current: $(npm config get registry)${NC}"
}

# --- pip ---
apply_pip_mirror() {
  local url="$1"
  sudo mkdir -p /etc/pip
  sudo tee /etc/pip.conf > /dev/null <<EOF
[global]
index-url = $url
trusted-host = $(echo "$url" | awk -F/ '{print $3}')
EOF
  echo -e "${GREEN}pip index set to $url (/etc/pip.conf)${NC}"
}

# --- yarn ---
apply_yarn_mirror() {
  local url="$1"
  if ! command -v yarn > /dev/null 2>&1; then
    echo -e "${RED}yarn is not installed. Install yarn first.${NC}"
    return 1
  fi
  yarn config set registry "$url"
  echo -e "${GREEN}yarn registry set to $url${NC}"
}

# --- docker ---
apply_docker_mirror() {
  local url="$1"
  if ! check_installed "docker"; then
    echo -e "${RED}Docker is not installed. Install Docker first.${NC}"
    return 1
  fi
  sudo mkdir -p /etc/docker
  if [[ -f /etc/docker/daemon.json ]]; then
    sudo cp /etc/docker/daemon.json /etc/docker/daemon.json.bak
    echo -e "${YELLOW}[BACKUP]: /etc/docker/daemon.json${NC}"
  fi
  if check_installed "jq" && [[ -f /etc/docker/daemon.json ]]; then
    sudo jq --arg m "$url" '.["registry-mirrors"] = [$m]' /etc/docker/daemon.json | sudo tee /etc/docker/daemon.json.tmp > /dev/null \
      && sudo mv /etc/docker/daemon.json.tmp /etc/docker/daemon.json
  else
    printf '{\n  "registry-mirrors": ["%s"]\n}\n' "$url" | sudo tee /etc/docker/daemon.json > /dev/null
  fi
  run_loading "Restarting Docker" sudo systemctl restart docker
  echo -e "${GREEN}Docker registry mirror set to $url${NC}"
}

# Generic mirror menu for one type.
# Print the currently configured URL for a mirror type.
# Usage: mirror_current <apt|npm|pip|yarn|docker>
mirror_current() {
  local kind="$1" url=""
  case "$kind" in
    apt)
      if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
        url=$(grep -m1 '^URIs:' /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null | awk '{print $2}')
      fi
      if [ -z "$url" ] && [ -f /etc/apt/sources.list ]; then
        url=$(grep -m1 '^deb ' /etc/apt/sources.list 2>/dev/null | awk '{print $2}')
      fi
      ;;
    npm)
      command -v npm > /dev/null 2>&1 && url=$(npm config get registry 2>/dev/null)
      ;;
    pip)
      [ -f /etc/pip.conf ] && url=$(grep -m1 '^index-url' /etc/pip.conf 2>/dev/null | awk -F'= *' '{print $2}')
      ;;
    yarn)
      command -v yarn > /dev/null 2>&1 && url=$(yarn config get registry 2>/dev/null)
      ;;
    docker)
      if [ -f /etc/docker/daemon.json ]; then
        url=$(grep -o '"registry-mirrors"[^]]*' /etc/docker/daemon.json 2>/dev/null | grep -o 'https\?://[^"]*' | head -n1)
      fi
      ;;
  esac
  echo "$url"
}

# Map a URL back to a friendly name from a candidate list.
# Usage: mirror_name_for <url> "Name|URL" ...
mirror_name_for() {
  local url="$1"; shift
  local entry
  for entry in "$@"; do
    if [ "${entry##*|}" = "$url" ]; then
      echo "${entry%%|*}"
      return
    fi
  done
  echo "Custom"
}

# Usage: mirror_menu <title> <probe_path> <apply_function> <kind> "Name|URL" ...
mirror_menu() {
  local mtitle="$1"; shift
  local probe="$1"; shift
  local apply_fn="$1"; shift
  local kind="$1"; shift
  local -a list=("$@")

  while true; do
    clear
    title_box "$mtitle"
    local cur_url cur_name
    cur_url=$(mirror_current "$kind")
    if [ -n "$cur_url" ]; then
      cur_name=$(mirror_name_for "$cur_url" "${list[@]}")
      if [ "$cur_name" = "Custom" ]; then
        echo -e " Current  : ${YELLOW}Custom${NC} ($cur_url)"
      else
        echo -e " Current  : ${GREEN}$cur_name${NC} ($cur_url)"
      fi
    else
      echo -e " Current  : ${NC}not configured${NC}"
    fi
    echo ""
    echo -e "${GREEN} [1] → ${NC} Auto Select (test all, pick fastest)"
    local i=2
    local entry
    for entry in "${list[@]}"; do
      echo -e "${YELLOW} [$i] → ${NC} ${entry%%|*}"
      ((i++))
    done
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " choice

    case "$choice" in
      1)
        echo ""
        echo -e "${YELLOW}Testing mirrors...${NC}"
        if mirror_pick "$probe" "${list[@]}"; then
          echo ""
          echo -e "${GREEN}Fastest: $MIRROR_BEST_NAME ($MIRROR_BEST_URL) - ${MIRROR_BEST_TIME}s${NC}"
          read -p "Apply $MIRROR_BEST_NAME? [Y/n]: " ans
          if [[ "$ans" != "n" && "$ans" != "N" ]]; then
            "$apply_fn" "$MIRROR_BEST_URL"
          else
            echo -e "${YELLOW}Cancelled.${NC}"
          fi
        else
          echo -e "${RED}No reachable mirror found. Nothing changed.${NC}"
        fi
        read -p "Press Enter to continue..."
        ;;
      0)
        break
        ;;
      *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 2 ] && [ "$choice" -le "${#list[@]}" ]; then
          local idx=$((choice - 2))
          local sel="${list[$idx]}"
          local sname="${sel%%|*}"
          local surl="${sel##*|}"
          echo ""
          echo -e "${YELLOW}Selected: $sname ($surl)${NC}"
          "$apply_fn" "$surl"
          read -p "Press Enter to continue..."
        else
          echo "Wrong Choice!"
          read -p "Press Enter to continue..."
        fi
        ;;
    esac
  done
}

mirrors_menu() {
  while true; do
    clear
    title_box "🪞 Mirrors"
    echo -e "${YELLOW} [1] → ${NC} Ubuntu / Debian APT"
    echo -e "${YELLOW} [2] → ${NC} npm"
    echo -e "${YELLOW} [3] → ${NC} pip / PyPI"
    echo -e "${YELLOW} [4] → ${NC} Yarn"
    echo -e "${YELLOW} [5] → ${NC} Docker Registry"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in
      1) mirror_menu "🪞 APT Mirrors" "/" apply_apt_mirror apt "${APT_MIRRORS[@]}" ;;
      2) mirror_menu "🪞 npm Mirrors" "/" apply_npm_mirror npm "${NPM_MIRRORS[@]}" ;;
      3) mirror_menu "🪞 pip Mirrors" "/simple/" apply_pip_mirror pip "${PIP_MIRRORS[@]}" ;;
      4) mirror_menu "🪞 Yarn Mirrors" "/" apply_yarn_mirror yarn "${YARN_MIRRORS[@]}" ;;
      5) mirror_menu "🪞 Docker Mirrors" "/v2/" apply_docker_mirror docker "${DOCKER_MIRRORS[@]}" ;;
      0) break ;;
      *) echo "Wrong Choice!"; read -p "Press Enter to continue..." ;;
    esac
  done
}

tunnels_menu () {
    while true; do
    clear
    title_box "🚇 Tunnels"
    echo -e "${YELLOW} [1] → ${NC} 6TO4 using rc.local [Coming Soon!]"
    echo -e "${YELLOW} [2] → ${NC} Chisel SIT + Netplan [Coming Soon!]"
    echo -e "${YELLOW} [3] → ${NC} ipvsadm [Coming Soon!]"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        echo "Tunnel 6to4 Coming Soon!"
        read -p "Press Enter to conitnue..."
        ;;
      2)
        clear
        echo "Chisel [SIT - Netplan] Coming Soon!"
        read -p "Press Enter to conitnue..."
        ;;
      3)
        clear
        echo "Tunnel ipvsadm Coming Soon!"
        read -p "Press Enter to conitnue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

reverse_tunnels_menu () {
    while true; do
    clear
    title_box "🚇 Reverse Tunnels"
    echo -e "${YELLOW} [1] → ${NC} Backhaul Freemium"
    echo -e "${YELLOW} [2] → ${NC} RTT Radkesvat [Armanibash] [Coming Soon!]"
    echo -e "${YELLOW} [3] → ${NC} Rathole [Coming Soon!]"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        backhaul_menu
        ;;
      2)
        clear
        echo "RTT Radkesvat [Armanibash] Coming Soon!"
        read -p "Press Enter to conitnue..."
        ;;
      3)
        clear
        echo "Rathole Coming Soon!"
        read -p "Press Enter to conitnue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

backhaul_menu () {
  while true; do
    clear
    title_box "🔴 Backhaul Menu"
    echo -e "${YELLOW} [1] → ${NC} Install/Update Backhaul Free Script"
    echo -e "${YELLOW} [2] → ${NC} Available Configs & Services"
    echo -e "${YELLOW} [3] → ${NC} Create New Config/Service"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        backhaul_install
        read -p "Press Enter to continue..."
        ;;
      2)
        get_backhaul_services
        ;;
      3)
        create_backhaul_service
      ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
    esac
    done
}

update_system() {
  clear
  run_loading "Running apt update" apt update
  echo -e "${GREEN}Completed successfully.${NC}"
}

upgrade_system() {
  run_loading "Running apt update" apt update || return 1
  run_loading "Running apt upgrade" apt upgrade -y
  echo -e "${GREEN}Completed successfully.${NC}"
}

set_timezone() {
  echo -e "${YELLOW}Writing Asia/Tehran as default timezone...${NC}"
  timedatectl set-timezone Asia/Tehran
  echo "Asia/Tehran" > /etc/timezone
  echo -e "${YELLOW}Server Time:" ${GREEN}$(date)${NC}
  echo -e "${GREEN}Completed successfully.${NC}"
}

change_password() {
  read -s -p "Enter new password for $USER: " password
  echo
  read -s -p "Confirm password: " confirm_password
  echo
  if [ "$password" != "$confirm_password" ]; then
    echo -e "${RED}Entered passwords does not match!${NC}"
    return 1
  fi
  echo "$USER:$password" | sudo chpasswd
  echo -e "${GREEN}$USER password updated successfully.${NC}"
}

network_information() {
  getIP=$(curl api.ipify.org)
  ip_6=$(curl -6 icanhazip.com);
  interface_name=$(ip -o link show | awk -F': ' '{print $2}' | grep -Ev 'lo|docker|br-|veth');
  whois_ip=$(curl -s "http://ipwho.is/")
  country=$(echo "$whois_ip" | grep -oP '"country"\s*:\s*"\K[^"]+')
  isp=$(echo "$whois_ip" | grep -oP '"isp"\s*:\s*"\K[^"]+')
  domain=$(echo "$whois_ip" | grep -oP '"domain"\s*:\s*"\K[^"]+')
  clear
  echo -e "########################"
  echo -e "# Interface IP: ${GREEN}$(hostname -I)${NC}"
  echo -e "# Public IP: ${GREEN}$getIP${NC}"
  echo -e "# Public IPv6: ${GREEN}$ip_6${NC}"
  echo -e "# Default Interface: ${GREEN}$interface_name${NC}"
  echo -e "# Your Server Location is: ${GREEN}$country${NC}"
  echo -e "# ISP: ${GREEN}$isp${NC}"
  echo -e "# Provider Domain: ${GREEN}$domain${NC}"
  echo -e "########################"
}

fix_hosts_entry() {
  current_hostname=$(hostname)
  hosts_file="/etc/hosts"

  sudo cp "$hosts_file" "${hosts_file}.bak"

  if grep -q "^127\.0\.1\.1" "$hosts_file"; then
    echo "Hosts file is already fixed."
    sudo sed -i "s/^127\.0\.1\.1.*/127.0.1.1   $current_hostname/" "$hosts_file"
  else
    echo "Host file is fixed now!"
    echo "127.0.1.1   $current_hostname" | sudo tee -a "$hosts_file" > /dev/null
  fi

  echo -e "Host file OK!"
}

DNS_DROPIN="/etc/systemd/resolved.conf.d/99-ezrun-dns.conf"
DNS_BACKUP="/etc/resolv.conf.ezrun.bak"

dns_works() {
  # 1) Can we reach the first configured DNS server on port 53?
  local first="${1:-8.8.8.8}"
  if timeout 5 bash -c "cat < /dev/null > /dev/tcp/$first/53" 2>/dev/null; then
    return 0
  fi
  # 2) Fallback: does a well-known name resolve at all?
  timeout 8 getent hosts one.one.one.one > /dev/null 2>&1
}

apply_nameservers() {
  local servers=("$@")

  # Keep a copy of the current state so we can roll back if DNS breaks.
  if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
    sudo cp -a /etc/resolv.conf "$DNS_BACKUP" &> /dev/null
  fi

  if [ -L /etc/resolv.conf ] && systemctl list-unit-files 2>/dev/null | grep -q '^systemd-resolved\.service'; then
    # systemd-resolved owns /etc/resolv.conf. Configure it the supported way
    # and NEVER delete the symlink or lock the file with chattr: doing that
    # breaks the resolver permanently and makes sshd hang on name lookups.
    sudo mkdir -p /etc/systemd/resolved.conf.d
    {
      echo "[Resolve]"
      echo "DNS=${servers[*]}"
      echo "FallbackDNS=1.1.1.1 8.8.8.8"
      echo "DNSStubListener=yes"
    } | sudo tee "$DNS_DROPIN" > /dev/null
    sudo systemctl restart systemd-resolved &> /dev/null
    command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
    echo -e "${YELLOW}[INFO]: DNS set via systemd-resolved drop-in (resolv.conf untouched).${NC}"
  else
    # Plain file: write it, but never chattr +i. Locking the file is what
    # prevented recovery last time.
    sudo chattr -i /etc/resolv.conf &> /dev/null
    {
      for s in "${servers[@]}"; do
        echo "nameserver $s"
      done
      echo "options timeout:2 attempts:2"
    } | sudo tee /etc/resolv.conf > /dev/null
    echo -e "${YELLOW}[INFO]: /etc/resolv.conf written (not locked).${NC}"
  fi

  if systemctl list-unit-files 2>/dev/null | grep -q '^dnsmasq\.service'; then
    sudo systemctl restart dnsmasq &> /dev/null
  fi
  if systemctl list-unit-files 2>/dev/null | grep -q '^nscd\.service'; then
    sudo systemctl restart nscd &> /dev/null
  fi

  # Verify, and roll back automatically if DNS is broken.
  if ! dns_works "${servers[0]}"; then
    echo -e "${RED}DNS verification failed. Rolling back...${NC}"
    sudo rm -f "$DNS_DROPIN"
    if [ -f "$DNS_BACKUP" ]; then
      sudo chattr -i /etc/resolv.conf &> /dev/null
      sudo cp -a "$DNS_BACKUP" /etc/resolv.conf
    fi
    sudo systemctl restart systemd-resolved &> /dev/null
    echo -e "${YELLOW}Rolled back to the previous DNS configuration.${NC}"
    return 1
  fi
  echo -e "${GREEN}DNS verified.${NC}"
}

verify_dns() {
  echo -e "\n${YELLOW}Verifying DNS resolution...${NC}"
  if timeout 8 getent hosts one.one.one.one > /dev/null 2>&1; then
    echo -e "${GREEN}DNS OK: names resolve correctly.${NC}"
  else
    echo -e "${RED}DNS check failed: names did not resolve.${NC}"
  fi
}

# "Name|ip1 ip2" — used by the auto-selector.
DNS_CANDIDATES=(
  "Google + Cloudflare|8.8.8.8 1.1.1.1"
  "Google|8.8.8.8 8.8.4.4"
  "Cloudflare|1.1.1.1 1.0.0.1"
  "Shecan|185.51.200.2 178.22.122.100"
  "Online 403|194.5.205.205 23.239.26.16"
  "Radar Game|10.202.10.10 10.202.10.11"
  "Begzar|185.55.226.26 185.55.226.25"
  "Pishgaman|5.202.100.100 5.202.100.101"
  "Kargadan|194.59.215.59 91.186.193.186"
)

# Write the DNS config only. No verification, no rollback, no output.
dns_write_config() {
  local servers=("$@")
  if [ -L /etc/resolv.conf ] && systemctl list-unit-files 2>/dev/null | grep -q '^systemd-resolved\.service'; then
    sudo mkdir -p /etc/systemd/resolved.conf.d
    {
      echo "[Resolve]"
      echo "DNS=${servers[*]}"
      echo "FallbackDNS=1.1.1.1 8.8.8.8"
      echo "DNSStubListener=yes"
    } | sudo tee "$DNS_DROPIN" > /dev/null
    sudo systemctl restart systemd-resolved &> /dev/null
    command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
  else
    sudo chattr -i /etc/resolv.conf &> /dev/null
    {
      for s in "${servers[@]}"; do
        echo "nameserver $s"
      done
      echo "options timeout:2 attempts:2"
    } | sudo tee /etc/resolv.conf > /dev/null
  fi
}

# Returns a score in milliseconds (lower is better) or 999999 on failure.
dns_measure() {
  local total=0
  local host start end elapsed

  for host in registry-1.docker.io docker.arvancloud.ir; do
    start=$(date +%s%N)
    if ! timeout 6 getent hosts "$host" > /dev/null 2>&1; then
      echo 999999
      return
    fi
    end=$(date +%s%N)
    elapsed=$(( (end - start) / 1000000 ))
    total=$(( total + elapsed ))
  done

  # Real-world check: can we actually open a TLS connection to the registry?
  start=$(date +%s%N)
  if ! timeout 6 bash -c 'cat < /dev/null > /dev/tcp/registry-1.docker.io/443' 2>/dev/null; then
    echo 999999
    return
  fi
  end=$(date +%s%N)
  total=$(( total + (end - start) / 1000000 ))

  echo "$total"
}

# Restore the DNS state saved by dns_auto_select. Safe to call more than once.
dns_auto_restore() {
  sudo rm -f "$DNS_DROPIN"
  if [ -f "${DNS_DROPIN}.test.bak" ]; then
    sudo mv "${DNS_DROPIN}.test.bak" "$DNS_DROPIN" &> /dev/null
  fi
  if [ -f "${DNS_BACKUP}.test" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    if [ -L /etc/resolv.conf ]; then
      sudo tee /etc/resolv.conf < "${DNS_BACKUP}.test" > /dev/null 2>&1
    else
      sudo cp -a "${DNS_BACKUP}.test" /etc/resolv.conf &> /dev/null
    fi
    sudo rm -f "${DNS_BACKUP}.test" &> /dev/null
  fi
  sudo systemctl restart systemd-resolved &> /dev/null
  command -v resolvectl > /dev/null && sudo resolvectl flush-caches &> /dev/null
}

dns_auto_select() {
  clear
  title_box "🎯 Auto Select Best DNS"

  echo -e "${YELLOW}Each DNS will be applied, tested against Docker registries, then removed.${NC}"
  echo -e "${YELLOW}This takes about a minute. Your current DNS is restored at the end.${NC}"
  echo ""

  # Remember the current state so we can restore it after testing.
  if [ -f "$DNS_DROPIN" ]; then
    sudo cp -a "$DNS_DROPIN" "${DNS_DROPIN}.test.bak" &> /dev/null
  fi
  # Always snapshot the effective resolv.conf content (follows symlinks),
  # so we can restore it even when it is a symlink to a non-systemd target.
  if [ -r /etc/resolv.conf ]; then
    sudo cp -L /etc/resolv.conf "${DNS_BACKUP}.test" &> /dev/null
  fi

  # If the user interrupts the test, put the previous DNS back immediately.
  trap 'echo ""; echo -e "${YELLOW}Interrupted. Restoring previous DNS...${NC}"; dns_auto_restore; trap - INT TERM; return 130' INT TERM

  local best_name="" best_ips="" best_score=999999
  local name ips score

  for entry in "${DNS_CANDIDATES[@]}"; do
    name="${entry%%|*}"
    ips="${entry##*|}"
    printf " %-20s → " "$name"

    dns_write_config $ips
    score=$(dns_measure)
    score=${score:-999999}

    if [ "$score" -ge 999999 ]; then
      echo -e "${RED}FAILED${NC}"
    else
      echo -e "${GREEN}${score} ms${NC}"
      if [ "$score" -lt "$best_score" ]; then
        best_score="$score"
        best_name="$name"
        best_ips="$ips"
      fi
    fi
  done

  # Restore whatever the user had before the test.
  dns_auto_restore
  trap - INT TERM

  echo ""
  if [ -z "$best_name" ]; then
    echo -e "${RED}No working DNS found. Your previous configuration was restored.${NC}"
    return 1
  fi

  echo -e "${GREEN}Best result: $best_name ($best_ips) — ${best_score} ms${NC}"
  echo -e "${YELLOW}Previous DNS configuration has been restored for now.${NC}"
  echo ""
  read -p "Apply $best_name now? [Y/n]: " ans
  if [[ "$ans" == "n" || "$ans" == "N" ]]; then
    echo -e "${YELLOW}Cancelled. Nothing changed.${NC}"
    return 0
  fi

  apply_nameservers $best_ips
  echo -e "${GREEN}$best_name applied.${NC}"
}

changeDNS() {
  rec="$1"
  fix_hosts_entry
  if [ "$rec" = "googlecf" ]; then
    apply_nameservers 8.8.8.8 1.1.1.1
    echo -e "${GREEN}Google + Cloudflare Chosen.${NC}"
  fi
  if [ "$rec" = "shecan" ]; then
    apply_nameservers 185.51.200.2 178.22.122.100
    echo -e "${GREEN}Shecan Chosen.${NC}"
  fi
  if [ "$rec" = "googleonly" ]; then
    apply_nameservers 8.8.8.8 8.8.4.4
    echo -e "${GREEN}Google Chosen.${NC}"
  fi
  if [ "$rec" = "cfonly" ]; then
    apply_nameservers 1.1.1.1 1.0.0.1
    echo -e "${GREEN}Cloudflare Chosen.${NC}"
  fi
  if [ "$rec" = "online403" ]; then
    apply_nameservers 194.5.205.205 23.239.26.16
    echo -e "${GREEN}Online 403 Chosen.${NC}"
  fi
  if [ "$rec" = "radargame" ]; then
    apply_nameservers 10.202.10.10 10.202.10.11
    echo -e "${GREEN}Radar Game Chosen.${NC}"
  fi
  if [ "$rec" = "begzar" ]; then
    apply_nameservers 185.55.226.26 185.55.226.25
    echo -e "${GREEN}Begzar Chosen.${NC}"
  fi
  if [ "$rec" = "pishgaman" ]; then
    apply_nameservers 5.202.100.100 5.202.100.101
    echo -e "${GREEN}Pishgaman Chosen.${NC}"
  fi
  if [ "$rec" = "kargadan" ]; then
    apply_nameservers 194.59.215.59 91.186.193.186
    echo -e "${GREEN}Kargadan Chosen.${NC}"
  fi
  echo -e "\nCurrent nameservers:" && grep nameserver /etc/resolv.conf
  verify_dns
}

unlock_resolv() {
  sudo chattr -i /etc/resolv.conf &> /dev/null
  echo -e "${GREEN}resolv.conf is now unlocked. You can edit it manually.${NC}"
  echo -e "${YELLOW}Note: run 'sudo chattr +i /etc/resolv.conf' to lock it again.${NC}"
}

setHostname() {
  read -p "Enter your prefered hostname:" hostname
  sudo hostnamectl set-hostname $hostname &> /dev/null
  echo -e "Hostname updated to $hostname. Reboot your server to apply settings."
}

install_certbot() {
  run_loading "Installing/Updating Certbot" sudo apt install certbot -y
  echo -e "${GREEN}Certbot installed successfully!${NC}"
}
getCert () {
  clear
  read -p "Enter your domain name (no wildcards):" domain
  run_loading "Requesting certificate for $domain" sudo certbot certonly --agree-tos --no-eff-email --email no-reply@$domain --standalone -d $domain
}

backhaul_install () {
  clear
  ARCH=$(dpkg --print-architecture);
  echo -e "${BLUE}CPU Arch: ${YELLOW}$ARCH${NC}"
  VERSION=$(curl -s https://api.github.com/repos/Musixal/Backhaul/releases/latest | grep -oP '"tag_name": "\K(.*)(?=")')
  echo -e "${BLUE}Backhaul Latest Version: ${YELLOW}$VERSION${NC}"
  LINK=https://github.com/Musixal/Backhaul/releases/download/$VERSION/backhaul_linux_$ARCH.tar.gz
  run_loading "Downloading Backhaul $VERSION" wget "$LINK" -O "backhaul.tar.gz"
  run_loading "Extracting Backhaul" tar -zxf backhaul.tar.gz
  chmod +x backhaul && mv backhaul /usr/local/bin/backhaul &> /dev/null
  echo -e "${BLUE}Binary Created!${NC}"
  mkdir -p /etc/backhaul
  echo -e "${BLUE}Config directory created in /etc/backhaul/${NC}"
  rm backhaul_linux_$ARCH.tar.gz &> /dev/null
  rm backhaul.tar.gz &> /dev/null
  rm README.md &> /dev/null
  rm LICENSE &> /dev/null
  echo -e "${BLUE}Unnecessary files have been deleted!${NC}"
  echo -e "${GREEN}Backhaul $(backhaul -v) is installed successfully!${NC}"
}

get_backhaul_services() {
CONFIG_DIR="/etc/backhaul"
SERVICE_DIR="/etc/systemd/system"

while true; do
  clear
  title_box "🔧 Available Backhaul Configs"
  i=1
  options=()

  shopt -s nullglob
files=("$CONFIG_DIR"/*.toml)
shopt -u nullglob

if [[ ${#files[@]} -eq 0 ]]; then
  echo -e "${RED}❌ No Backhaul configs found. Create a new Config/Service first.${NC}"
  footer_box
  read -p $'\nPress Enter to go back...' dummy
  return
fi

  for file in "${files[@]}"; do
    config_name=$(basename "$file" .toml)
    service_name="backhaul-$config_name.service"
    config_type=$(head -n 1 "$file" | sed 's/\[\(.*\)\]/\1/')

    if [[ -f "$SERVICE_DIR/$service_name" ]]; then
      status=$(systemctl is-active "$service_name")
      case "$status" in
        active) indicator="${GREEN}✅${NC}" ;;
        inactive) indicator="${RED}❌${NC}" ;;
        *) indicator="❓ $status" ;;
      esac
      case "$config_type" in
        server) display_type="${YELLOW}Server${NC}" ;;
        client) display_type="${YELLOW}Client${NC}" ;;
        *) display_type="❓ Unknown" ;;
      esac
    else
      indicator="❌ no service"
    fi

    echo -e "${YELLOW}[$i] → ${NC}$config_name [${BLUE}$display_type${NC}] ($indicator)"
    options+=("$config_name")
    ((i++))
    footer_box
  done
  echo -e "${RED}\n[0] →  Go Back${NC}"
  read -p $'\n📦 Choose a config by number: ' choice

  if [[ "$choice" == "0" ]]; then
    echo "👋 Exiting..."
    break
  fi

  selected="${options[$((choice-1))]}"
  if [[ -z "$selected" ]]; then
    echo "❌ Invalid choice."
    continue
  fi

  service_name="backhaul-$selected.service"
  config_path="$CONFIG_DIR/$selected.toml"
  service_path="$SERVICE_DIR/$service_name"
  clear
  title_box "📦 Managing: $selected Service"

  PS3=$'\nChoose an action: '
  select action in "View Config File" "View service File" "Status" "Start" "Restart" "Stop" "Delete (Config + Service)" "Back To Configs"; do
    case "$REPLY" in
      1) cat $config_path ;;
      2) cat $SERVICE_DIR/$service_name ;;
      3) echo; systemctl status "$service_name" | tail -n 10 ;;
      4) sudo systemctl start "$service_name" && echo "✅ Started." ;;
      5) sudo systemctl restart "$service_name" && echo "🔁 Restarted."
      break ;;
      6) sudo systemctl stop "$service_name" && echo "🛑 Stopped."
      break ;;
      7)
        read -p "⚠️ Are you sure you want to delete config & service? (y/N): " confirm
        if [[ "$confirm" =~ ^[Yy]$ ]]; then
          sudo systemctl stop "$service_name"
          sudo systemctl disable "$service_name"
          sudo rm -f "$config_path"
          sudo rm -f "$service_path"
          sudo systemctl daemon-reexec
          echo "🧹 Removed config and service for $selected."
        else
          echo "❌ Cancelled."
        fi
        break
        ;;
      8) break ;;
      0) break ;;
      *) echo "❌ Invalid option." ;;
    esac
  done
done
}

status_viewer () {
  service_name=$1

if [[ -z "$service_name" ]]; then
  echo "⚠️  Please provide a systemd service name."
  exit 1
fi


status=$(systemctl is-active "$service_name")
enabled=$(systemctl is-enabled "$service_name")


unit_file=$(systemctl status "$service_name" | grep 'Loaded:' | sed -n 's/.*(\(.*\));.*/\1/p')


logs=$(journalctl -u "$service_name" -n 3 --no-pager)


echo -e "${YELLOW}🛠️  Service:${NC} $service_name"
echo -e "${YELLOW}🔌 Enabled:${NC} $enabled"
echo -e "${YELLOW}📊 Status:${NC} $status"
echo -e "${YELLOW}📝 Logs:${NC}"
echo -e "${BLUE}$logs${NC}"
}

create_backhaul_service () {
  while true; do
    clear
    title_box "➕ Create new Backhaul Service"
    echo -e "${YELLOW} [1] → ${NC} Server (Usually Iran)"
    echo -e "${YELLOW} [2] → ${NC} Client"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        clear
        server_transport_menu
        ;;
      2)
      clear
        client_transport_menu
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}


server_transport_menu () {
  while true; do
    clear
    title_box "➕ Create new Backhaul Server Service"
    echo -e "${YELLOW} [1] → ${NC} TCP"
    echo -e "${YELLOW} [2] → ${NC} TCP Multiplexing (TCPMUX)"
    echo -e "${YELLOW} [3] → ${NC} Websocket (WS)"
    echo -e "${YELLOW} [4] → ${NC} Secure Websocket (WSS)"
    echo -e "${YELLOW} [5] → ${NC} Websocket Multiplexing (WSMUX)"
    echo -e "${YELLOW} [6] → ${NC} Secure Websocket Multiplexing (WSSMUX)"
    echo -e "${YELLOW} [7] → ${NC} UDP"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        clear
        create_backhaul_server "tcp"
        read -p "Press Enter to continue..."
        ;;
      2)
        clear
        create_backhaul_server "tcpmux"
        read -p "Press Enter to conitnue..."
        ;;
      3)
        clear
        create_backhaul_server "ws"
        read -p "Press Enter to conitnue..."
        ;;
      4)
        clear
        create_backhaul_server "wss"
        read -p "Press Enter to conitnue..."
        ;;
      5)
        clear
        create_backhaul_server "wsmux"
        read -p "Press Enter to conitnue..."
        ;;
      6)
        clear
        create_backhaul_server "wssmux"
        read -p "Press Enter to conitnue..."
        ;;
      7)
        clear
        create_backhaul_server "udp"
        read -p "Press Enter to conitnue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}


read_ports() {
  echo ""
  echo -e "${YELLOW}Port Mapping Instructions:${NC}"
  echo -e "${YELLOW}[#] Listen on all ports in the range 443 to 600${GREEN} Example: 443-600"
  echo -e "${YELLOW}[#] Listen on all ports in the range 443 to 600 and forward traffic to 5201${GREEN} Example: 443-600:5201"
  echo -e "${YELLOW}[#] Listen on all ports in the range 443 to 600 and forward traffic to 1.1.1.1:5201${GREEN} Example: 443-600=1.1.1.1:5201"
  echo -e "${YELLOW}[#] Listen on local port 443 and forward to remote port 443 (default forwarding).${GREEN} Example: 443"
  echo -e "${YELLOW}[#] Listen on local port 4000 (bind to all local IPs) and forward to remote port 5000.${GREEN} Example: 4000=5000"
  echo -e "${YELLOW}[#] Bind to specific local IP (127.0.0.2), listen on port 443, and forward to remote port 5201.${GREEN} Example: 127.0.0.2:443=5201"
  echo -e "${YELLOW}[#] Listen on local port 443 and forward to a specific remote IP (1.1.1.1) on port 5201.${GREEN} Example: 443=1.1.1.1:5201"
  echo -e "${YELLOW}[#] Bind to specific local IP (127.0.0.2), listen on port 443, and forward to remote IP (1.1.1.1) on port 5201.${GREEN} Example: 127.0.0.2:443=1.1.1.1:5201${NC}"
  echo ""
  echo -e "${YELLOW}[#] You can combine multiple options like below:"
  echo -e "${GREEN}443, 443-600:5201, 127.0.0.2:443=1.1.1.1:5201${NC}"
  echo ""

  read -p "Enter ports in comma-separated format: : " input
  IFS=',' read -ra ports <<< "$input"

  valid_ports=()
  for port in "${ports[@]}"; do
    trimmed=$(echo "$port" | xargs)
    if [[ $trimmed =~ ^([0-9]{1,5}(-[0-9]{1,5})?(:[0-9]{1,5})?(=[0-9.]+:[0-9]{1,5})?)?$ ]] || \
       [[ $trimmed =~ ^([0-9]{1,5}=[0-9]{1,5})$ ]] || \
       [[ $trimmed =~ ^([0-9.]+:[0-9]{1,5}=[0-9.]+:[0-9]{1,5})$ ]] || \
       [[ $trimmed =~ ^([0-9.]+:[0-9]{1,5}=[0-9]{1,5})$ ]] || \
       [[ $trimmed =~ ^([0-9]{1,5}=[0-9.]+:[0-9]{1,5})$ ]]; then
      valid_ports+=("$trimmed")
    else
      echo "❌ Invalid Format: $trimmed"
    fi
  done

  if [ ${#valid_ports[@]} -eq 0 ]; then
    echo "⛔ No valid format ports are entered."
    exit 1
  fi

  echo -e "\n✅ Valid Ports"
  for p in "${valid_ports[@]}"; do
    echo " - $p"
  done

}



create_backhaul_server () {

  transport=$1

  random_str=$(tr -dc A-Za-z </dev/urandom | head -c 6)
  read -p "Choose a config name [default: ${random_str}]: " config
  config=${config:-$random_str}

  read -p "Bind IP [default: 0.0.0.0]: " bindip
  bindip=${bindip:-"0.0.0.0"}

  random_listen_port=$(shuf -i 1000-9999 -n 1)
  read -p "Bind PORT [default: $random_listen_port]: " bindport
  bindport=${bindport:-$random_listen_port}

  random_num=$(tr -dc 0-9 </dev/urandom | head -c 12)
  read -p "Token [default: ${random_num}]: " token
  token=${token:-$random_num}



  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      read -p "Mux Version [1/2, default: 1]: " mux_version
      mux_version=${mux_version:-1}
      if [[ "$mux_version" != 1 && "$mux_version" != 2 ]]; then
        echo "❌ Invalid input. Please enter 'true' or 'false'."
        break
      fi

      read -p "Mux Connections [default: 8]: " mux_con
      mux_con=${mux_con:-8}

      read -p "Mux Frame Size [default: 32768]: " mux_framesize
      mux_framesize=${mux_framesize:-32768}

      read -p "Mux Receive Buffer [default: 4194304]: " mux_recievebuffer
      mux_recievebuffer=${mux_recievebuffer:-4194304}

      read -p "Mux Stream Buffer [default: 65536]: " mux_streambuffer
      mux_streambuffer=${mux_streambuffer:-65536}

  fi


  read -p "Channel Size [default: 2048]: " channel_size
  channel_size=${channel_size:-2048}

  if [[ "$transport" != "udp" ]]; then

    read -p "Keepalive period [default: 75]: " keepalive_period
    keepalive_period=${keepalive_period:-75}
  
    read -p "No Delay [true/false, default: true]: " nodelay
    nodelay=${nodelay:-true}
    if [[ "$nodelay" != "true" && "$nodelay" != "false" ]]; then
      echo "❌ Invalid input. Please enter 'true' or 'false'."
      break
    fi

  fi

  read -p "Heartbeat [default: 40]: " heartbeat
  heartbeat=${heartbeat:-40}

  read -p "Sniffer [true/false, default: false]: " sniffer
  sniffer=${sniffer:-false}
  if [[ "$sniffer" != "true" && "$sniffer" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    break
  fi

  random_port=$(shuf -i 1000-9999 -n 1)
  read -p "Web port [default: ${random_port}]: " web_port
  web_port=${web_port:-$random_port}

  read -p "Sniffer log [default: "/root/${random_str}.json"]: " sniffer_log
  sniffer_log=${sniffer_log:-"/root/${random_str}.json"}

  valid_levels=("panic" "fatal" "error" "warn" "info" "debug" "trace")

  read -p "Choose log level [panic/fatal/error/warn/info/debug/trace] (default: info): " log_level
  log_level=${log_level:-"info"}
  if [[ ! " ${valid_levels[@]} " =~ " ${log_level} " ]]; then
    echo "❌ Invalid input. Please enter a valid log level."
    break
  fi

  if [[ "$transport" == "wss" || "$transport" == "wssmux" ]]; then
    echo -e "${YELLOW}The Certificates which are certified by "CERTBOT" are available for now.\nJust Enter your domain or subdomain even you have ussued once before.${NC}"
    read -p "TLS domain/subdomain (for certificate): " domain

    tls_cert="/etc/letsencrypt/live/$domain/fullchain.pem"
    tls_key="/etc/letsencrypt/live/$domain/privkey.pem"

    if [[ -f "$tls_cert" && -f "$tls_key" ]]; then
      echo "✅ Certificate already exists for $domain"
    else
      echo "🔄 Certificate not found. Attempting to issue via Certbot..."
      sudo certbot certonly --agree-tos --no-eff-email --email no-reply@$domain --standalone -d $domain > /dev/null

      if [[ -f "$tls_cert" && -f "$tls_key" ]]; then
        echo "✅ Certificate successfully issued for $domain"
      else
        echo "❌ Failed to issue certificate. Exiting."
        exit 1
      fi
    fi
  fi

  read_ports

  ports_display=$(printf '%s, ' "${valid_ports[@]}" | sed 's/, $//')
  clear

  echo ""
  echo "═══════════════════════════════════════"
  echo "           🔍 Configuration Summary"
  echo "═══════════════════════════════════════"
  echo "🔧 Config name:         $config (Server - $transport)"
  echo "🌐 Bind IP:             $bindip"
  echo "📡 Bind PORT:           $bindport"
  echo "🔑 Token:               $token"
  if [[ "$transport" == "wss" || "$transport" == "wssmux" ]]; then
  echo "🔓 TLS Cert:            $tls_cert"
  echo "🔐 TLS Key:             $tls_key"
  fi
  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    echo "〽️ Mux connections:     $mux_con"
    echo "〽️ Mux Version:         $mux_version"
    echo "〽️ Mux Frame Size:      $mux_framesize"
    echo "〽️ Mux Receive Buffer:  $mux_recievebuffer"
    echo "〽️ Mux Stream Buffer:   $mux_streambuffer"
  fi
  echo "🔁 Channel Size:        $channel_size"
  if [[ "$transport" != "udp" ]]; then
    echo "💓 Keepalive period:    $keepalive_period"
    echo "🚀 No Delay:            $nodelay"
  fi
  echo "💓 Heartbeat:           $heartbeat"
  echo "🔎 Sniffer:             $sniffer"
  echo "🌍 Web port:            $web_port"
  echo "📝 Sniffer log:         $sniffer_log"
  echo "📋 Log level:           $log_level"
  echo "🧩 Ports Mapping:        $ports_display"
  echo "═══════════════════════════════════════"
  echo ""

  trap 'echo "❌ Operation canceled."; exit 1' SIGINT

  read -p "✅ Confirm and continue? (Press Enter to confirm, Ctrl+C to cancel): " confirm

  if [[ -z "$confirm" ]]; then
    clear
    config_path="/etc/backhaul/$config.toml"
    service_path="/etc/systemd/system/backhaul-$config.service"
    # Write Config File
    echo "[server]" > "$config_path"
    echo "bind_addr = \"$bindip:$bindport\"" >> "$config_path"
    if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "mux_con = $mux_con" >> "$config_path"
      echo "mux_version = $mux_version" >> "$config_path"
      echo "mux_framesize = $mux_framesize" >> "$config_path"
      echo "mux_recievebuffer = $mux_recievebuffer" >> "$config_path"
      echo "mux_streambuffer = $mux_streambuffer" >> "$config_path"
    fi
    echo "transport = \"$transport\"" >> "$config_path"
    echo "token = \"$token\"" >> "$config_path"
    echo "channel_size = $channel_size" >> "$config_path"
    if [[ "$transport" != "udp" ]]; then
      echo "keepalive_period = $keepalive_period" >> "$config_path"
      echo "nodelay = $nodelay" >> "$config_path"
    fi
    if [[ "$transport" == "wss" || "$transport" == "wssmux" ]]; then
    echo "tls_cert = \"$tls_cert\"" >> "$config_path"
    echo "tls_key = \"$tls_key\"" >> "$config_path"
    fi
    echo "heartbeat = $heartbeat" >> "$config_path"
    echo "sniffer = $sniffer" >> "$config_path"
    echo "web_port = $web_port" >> "$config_path"
    echo "sniffer_log = \"$sniffer_log\"" >> "$config_path"
    echo "log_level = \"$log_level\"" >> "$config_path"
    echo "ports = [" >> "$config_path"
    for port in "${valid_ports[@]}"; do
      echo "  \"$port\"," >> "$config_path"
    done
    echo "]" >> "$config_path"
    # Write Service file
    echo "[Unit]" > "$service_path"
    echo "Description=Backhaul [$config]" >> "$service_path"
    echo "After=network.target" >> "$service_path"

    echo "[Service]" >> "$service_path"
    echo "Type=simple" >> "$service_path"
    echo "ExecStart=/usr/local/bin/backhaul -c /etc/backhaul/$config.toml"  >> "$service_path"
    echo "Restart=always" >> "$service_path"
    echo "RestartSec=3" >> "$service_path"
    echo "LimitNOFILE=1048576" >> "$service_path"

    echo "[Install]" >> "$service_path"
    echo "WantedBy=multi-user.target" >> "$service_path"

    systemctl daemon-reload
    systemctl enable backhaul-$config.service
    systemctl start backhaul-$config.service
    clear
    echo -e "${GREEN}Config and Service file created for: $config${NC}"
    status_viewer backhaul-$config.service
  else
    echo "❌ Invalid input. Operation canceled."
    exit 1
  fi
}

create_backhaul_client () {

  transport=$1

  random_str=$(tr -dc A-Za-z </dev/urandom | head -c 6)
  read -p "Choose a config name [default: ${random_str}]: " config
  config=${config:-$random_str}

  read -p "Server IP/Address [default: 0.0.0.0]: " bindip
  bindip=${bindip:-"0.0.0.0"}

  random_listen_port=$(shuf -i 1000-9999 -n 1)
  read -p "Listen PORT [default: $random_listen_port]: " bindport
  bindport=${bindport:-$random_listen_port}

  random_num=$(tr -dc 0-9 </dev/urandom | head -c 12)
  read -p "Token [default: ${random_num}]: " token
  token=${token:-$random_num}

  if [[ "$transport" == "wss" || "$transport" == "ws" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    read -p "Edge IP [default: null]: " edge_ip
    edge_ip=${edge_ip:-""}
  fi

  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      read -p "Mux Version [1/2, default: 1]: " mux_version
      mux_version=${mux_version:-1}
      if [[ "$mux_version" != 1 && "$mux_version" != 2 ]]; then
        echo "❌ Invalid input. Please enter 'true' or 'false'."
        break
      fi

      read -p "Mux Frame Size [default: 32768]: " mux_framesize
      mux_framesize=${mux_framesize:-32768}

      read -p "Mux Receive Buffer [default: 4194304]: " mux_recievebuffer
      mux_recievebuffer=${mux_recievebuffer:-4194304}

      read -p "Mux Stream Buffer [default: 65536]: " mux_streambuffer
      mux_streambuffer=${mux_streambuffer:-65536}

      read -p "Connection pool [default: 8]: " connection_pool
      connection_pool=${connection_pool:-8}
  fi


  read -p "Connection pool [default: 8]: " connection_pool
  connection_pool=${connection_pool:-8}

  read -p "Aggressive pool [true/false, default: false]: " aggressive_pool
  aggressive_pool=${aggressive_pool:-false}
  if [[ "$aggressive_pool" != "true" && "$aggressive_pool" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    break
  fi

  if [[ "$transport" != "udp" ]]; then

    read -p "Keepalive period [default: 75]: " keepalive_period
    keepalive_period=${keepalive_period:-75}
  
    read -p "Dial timeout [default: 10]: " dial_timeout
    dial_timeout=${dial_timeout:-10}
  
    read -p "No Delay [true/false, default: true]: " nodelay
    nodelay=${nodelay:-true}
    if [[ "$nodelay" != "true" && "$nodelay" != "false" ]]; then
      echo "❌ Invalid input. Please enter 'true' or 'false'."
      break
    fi

  fi



  read -p "Retry interval [default: 3]: " retry_interval
  retry_interval=${retry_interval:-3}

  read -p "Sniffer [true/false, default: false]: " sniffer
  sniffer=${sniffer:-false}
  if [[ "$sniffer" != "true" && "$sniffer" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    break
  fi

  random_port=$(shuf -i 1000-9999 -n 1)
  read -p "Web port [default: ${random_port}]: " web_port
  web_port=${web_port:-$random_port}

  read -p "Sniffer log [default: "/root/${random_str}.json"]: " sniffer_log
  sniffer_log=${sniffer_log:-"/root/${random_str}.json"}

  valid_levels=("panic" "fatal" "error" "warn" "info" "debug" "trace")

  read -p "Choose log level [panic/fatal/error/warn/info/debug/trace] (default: info): " log_level
  log_level=${log_level:-"info"}
  if [[ ! " ${valid_levels[@]} " =~ " ${log_level} " ]]; then
    echo "❌ Invalid input. Please enter a valid log level."
    break
  fi

  clear

  echo ""
  echo "═══════════════════════════════════════"
  echo "           🔍 Configuration Summary"
  echo "═══════════════════════════════════════"
  echo "🔧 Config name:         $config (CLIENT - $transport)"
  echo "🌐 Server IP/Address:   $bindip"
  echo "📡 Listen PORT:         $bindport"
  echo "🔑 Token:               $token"
  if [[ "$transport" == "wss" || "$transport" == "ws" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
  echo "🌍 Edge IP:               $edge_ip"
  fi
  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    echo "〽️ Mux Version:         $mux_version"
    echo "〽️ Mux Frame Size:      $mux_framesize"
    echo "〽️ Mux Receive Buffer:  $mux_recievebuffer"
    echo "〽️ Mux Stream Buffer:   $mux_streambuffer"
  fi
  echo "🔁 Connection pool:     $connection_pool"
  echo "🔥 Aggressive pool:     $aggressive_pool"
  if [[ "$transport" != "udp" ]]; then
    echo "💓 Keepalive period:    $keepalive_period"
    echo "⏱️ Dial timeout:        $dial_timeout"
    echo "🚀 No Delay:            $nodelay"
  fi
  echo "🔄 Retry interval:      $retry_interval"
  echo "🔎 Sniffer:             $sniffer"
  echo "🌍 Web port:            $web_port"
  echo "📝 Sniffer log:         $sniffer_log"
  echo "📋 Log level:           $log_level"
  echo "═══════════════════════════════════════"
  echo ""

  trap 'echo "❌ Operation canceled."; exit 1' SIGINT

  read -p "✅ Confirm and continue? (Press Enter to confirm, Ctrl+C to cancel): " confirm

  if [[ -z "$confirm" ]]; then
    clear
    config_path="/etc/backhaul/$config.toml"
    service_path="/etc/systemd/system/backhaul-$config.service"
    # Write Config File
    echo "[client]" > "$config_path"
    echo "remote_addr = \"$bindip:$bindport\"" >> "$config_path"
    if [[ "$transport" == "wss" || "$transport" == "ws" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "edge_ip = \"$edge_ip\"" >> "$config_path"
    fi
    if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "mux_version = $mux_version" >> "$config_path"
      echo "mux_framesize = $mux_framesize" >> "$config_path"
      echo "mux_recievebuffer = $mux_recievebuffer" >> "$config_path"
      echo "mux_streambuffer = $mux_streambuffer" >> "$config_path"
    fi
    echo "transport = \"$transport\"" >> "$config_path"
    echo "token = \"$token\"" >> "$config_path"
    echo "connection_pool = $connection_pool" >> "$config_path"
    echo "aggressive_pool = $aggressive_pool" >> "$config_path"
    if [[ "$transport" != "udp" ]]; then
      echo "keepalive_period = $keepalive_period" >> "$config_path"
      echo "dial_timeout = $dial_timeout" >> "$config_path"
      echo "nodelay = $nodelay" >> "$config_path"
    fi
    echo "retry_interval = $retry_interval" >> "$config_path"
    echo "sniffer = $sniffer" >> "$config_path"
    echo "web_port = $web_port" >> "$config_path"
    echo "sniffer_log = \"$sniffer_log\"" >> "$config_path"
    echo "log_level = \"$log_level\"" >> "$config_path"
    # Write Service file
    echo "[Unit]" > "$service_path"
    echo "Description=Backhaul [$config]" >> "$service_path"
    echo "After=network.target" >> "$service_path"

    echo "[Service]" >> "$service_path"
    echo "Type=simple" >> "$service_path"
    echo "ExecStart=/usr/local/bin/backhaul -c /etc/backhaul/$config.toml"  >> "$service_path"
    echo "Restart=always" >> "$service_path"
    echo "RestartSec=3" >> "$service_path"
    echo "LimitNOFILE=1048576" >> "$service_path"

    echo "[Install]" >> "$service_path"
    echo "WantedBy=multi-user.target" >> "$service_path"

    systemctl daemon-reload
    systemctl enable backhaul-$config.service
    systemctl start backhaul-$config.service
    clear
    echo -e "${GREEN}Config and Service file created for: $config${NC}"
    status_viewer backhaul-$config.service
  else
    echo "❌ Invalid input. Operation canceled."
    exit 1
  fi
}

client_transport_menu () {
  while true; do
    clear
    title_box "➕ Create new Backhaul Client Service"
    echo -e "${YELLOW} [1] → ${NC} TCP"
    echo -e "${YELLOW} [2] → ${NC} TCP Multiplexing (TCPMUX)"
    echo -e "${YELLOW} [3] → ${NC} Websocket (WS)"
    echo -e "${YELLOW} [4] → ${NC} Secure Websocket (WSS)"
    echo -e "${YELLOW} [5] → ${NC} Websocket Multiplexing (WSMUX)"
    echo -e "${YELLOW} [6] → ${NC} Secure Websocket Multiplexing (WSSMUX)"
    echo -e "${YELLOW} [7] → ${NC} UDP"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        clear
        create_backhaul_client "tcp"
        read -p "Press Enter to continue..."
        ;;
      2)
        clear
        create_backhaul_client "tcpmux"
        read -p "Press Enter to conitnue..."
        ;;
      3)
        clear
        create_backhaul_client "ws"
        read -p "Press Enter to conitnue..."
        ;;
      4)
        clear
        create_backhaul_client "wss"
        read -p "Press Enter to conitnue..."
        ;;
      5)
        clear
        create_backhaul_client "wsmux"
        read -p "Press Enter to conitnue..."
        ;;
      6)
        clear
        create_backhaul_client "wssmux"
        read -p "Press Enter to conitnue..."
        ;;
      7)
        clear
        create_backhaul_client "udp"
        read -p "Press Enter to conitnue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
  esac
  done
}

# Detect which known DNS profile is currently active.
# Prints "Name|ip1 ip2" or "Custom|ip1 ip2" or "Unknown|".
dns_current_profile() {
  local line=""

  # Prefer the systemd-resolved drop-in we manage, then the live resolv.conf.
  if [ -f "$DNS_DROPIN" ]; then
    line=$(grep -m1 '^DNS=' "$DNS_DROPIN" 2>/dev/null | cut -d= -f2-)
  fi
  if [ -z "$line" ] && [ -r /etc/resolv.conf ]; then
    line=$(awk '/^nameserver/{printf "%s ", $2}' /etc/resolv.conf 2>/dev/null)
  fi
  if [ -z "$line" ] && command -v resolvectl > /dev/null 2>&1; then
    line=$(resolvectl dns 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | tr '\n' ' ')
  fi

  line=$(echo "$line" | tr -s ' ' | sed 's/^ //; s/ $//')
  [ -z "$line" ] && { echo "Unknown|"; return; }

  local entry name entry_ips
  for entry in "${DNS_CANDIDATES[@]}"; do
    name="${entry%%|*}"
    entry_ips="${entry##*|}"
    if [ "$line" = "$entry_ips" ]; then
      echo "$name|$line"
      return
    fi
  done

  echo "Custom|$line"
}

dns_menu () {
while true; do
    clear
    title_box "🌐 DNS Settings"
    local cur cur_name cur_ips
    cur=$(dns_current_profile)
    cur_name="${cur%%|*}"
    cur_ips="${cur##*|}"
    if [ "$cur_name" = "Unknown" ]; then
      echo -e " Current  : ${RED}not detected${NC}"
    elif [ "$cur_name" = "Custom" ]; then
      echo -e " Current  : ${YELLOW}Custom${NC} (${cur_ips})"
    else
      echo -e " Current  : ${GREEN}$cur_name${NC} (${cur_ips})"
    fi
    echo ""
    echo -e "${GREEN} [1] → ${NC} Auto Select Best DNS (Recommended)"
    echo -e "${YELLOW} [2] → ${NC} Google + Cloudflare"
    echo -e "${YELLOW} [3] → ${NC} Google"
    echo -e "${YELLOW} [4] → ${NC} Cloudflare"
    echo -e "${YELLOW} [5] → ${NC} Shecan"
    echo -e "${YELLOW} [6] → ${NC} Online 403"
    echo -e "${YELLOW} [7] → ${NC} Radar Game"
    echo -e "${YELLOW} [8] → ${NC} Begzar"
    echo -e "${YELLOW} [9] → ${NC} Pishgaman"
    echo -e "${YELLOW} [10] → ${NC} Kargadan"
    echo -e "${YELLOW} [11] → ${NC} Unlock resolv.conf (Manual Edit)"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in
      1)
        dns_auto_select
        read -p "Press Enter to continue..."
        ;;
      2)
        changeDNS googlecf
        read -p "Press Enter to continue..."
        ;;
      3)
        changeDNS googleonly
        read -p "Press Enter to continue..."
        ;;
      4)
        changeDNS cfonly
        read -p "Press Enter to continue..."
        ;;
      5)
        changeDNS shecan
        read -p "Press Enter to continue..."
        ;;
      6)
        changeDNS online403
        read -p "Press Enter to continue..."
        ;;
      7)
        changeDNS radargame
        read -p "Press Enter to continue..."
        ;;
      8)
        changeDNS begzar
        read -p "Press Enter to continue..."
        ;;
      9)
        changeDNS pishgaman
        read -p "Press Enter to continue..."
        ;;
      10)
        changeDNS kargadan
        read -p "Press Enter to continue..."
        ;;
      11)
        unlock_resolv
        read -p "Press Enter to continue..."
        ;;
      0)
        break
      ;;
      *)
        echo "Wrong Choice!"
        read -p "Press Enter to continue..."
        ;;
    esac
    done
}


clear
main_menu
