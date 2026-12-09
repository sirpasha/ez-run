#!/usr/bin/env bash
# =============================================================================
#  lib/xray.sh — Xray-core install, link parsing, connect/disconnect
#
#  Inbounds listen ONLY on 127.0.0.1, so the SSH session and the server's own
#  routing are never touched. Requires lib/common.sh and lib/net.sh.
# =============================================================================

XRAY_CONFIG="${XRAY_CONFIG:-/usr/local/etc/xray/config.json}"
XRAY_STATE_DIR="${XRAY_STATE_DIR:-/var/lib/ezrun}"
XRAY_LINK_FILE="${XRAY_LINK_FILE:-$XRAY_STATE_DIR/xray.link}"
XRAY_META_FILE="${XRAY_META_FILE:-$XRAY_STATE_DIR/xray.meta}"

XR_PROTO=""
XR_REMARK=""
XR_OUTBOUND=""

XRAY_INSTALL_URL="https://github.com/XTLS/Xray-install/raw/main/install-release.sh"

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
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

xray_state_init() {
  sudo -n mkdir -p "$XRAY_STATE_DIR" 2>/dev/null || mkdir -p "$XRAY_STATE_DIR" 2>/dev/null
  sudo -n chmod 700 "$XRAY_STATE_DIR" 2>/dev/null
}

# --- tiny JSON helpers (no jq dependency) ---
_xray_json_raw() {
  printf '%s' "$1" | grep -o "\"$2\"[[:space:]]*:[[:space:]]*\(\"[^\"]*\"\|[0-9]*\)" \
    | head -n1 | sed 's/^[^:]*:[[:space:]]*//; s/^"//; s/"$//'
}

# ---------------------------------------------------------------------------
#  Link parsers — each sets XR_PROTO / XR_REMARK / XR_OUTBOUND
# ---------------------------------------------------------------------------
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

# ---------------------------------------------------------------------------
#  Config generation
# ---------------------------------------------------------------------------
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

# ---------------------------------------------------------------------------
#  Actions
# ---------------------------------------------------------------------------
xray_install() {
  local was_installed=0 ans
  if xray_installed; then
    was_installed=1
    echo -e "${GREEN}Xray-core already installed: $(xray version 2>/dev/null | head -n1)${NC}"
    read -r -p "Reinstall / update? [y/N]: " ans
    [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  fi

  if ! run_loading "Installing Xray-core" bash -c \
      "curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' \"$(fresh_url "$XRAY_INSTALL_URL")\" -o /tmp/xray-install.sh && bash /tmp/xray-install.sh install"; then
    echo -e "${RED}Xray-core installation failed.${NC}"
    return 1
  fi
  xray version 2>/dev/null | head -n1

  # Fresh install: guide the user straight to pasting a config link.
  if [ "$was_installed" -eq 0 ] && [ ! -f "$XRAY_LINK_FILE" ]; then
    echo ""
    echo -e "${YELLOW}Next step: paste your config link so Xray can connect.${NC}"
    read -r -p "Set config link now? [Y/n]: " ans
    if [[ "$ans" != "n" && "$ans" != "N" ]]; then
      xray_set_link
    fi
  fi
}

xray_set_link() {
  echo -e "${YELLOW}Paste your config link (vless://, vmess://, ss://, socks:// or base64).${NC}"
  echo -e "${YELLOW}Then press Enter.${NC}"
  local link ans
  read -r link
  [ -z "$link" ] && { echo -e "${RED}Empty input.${NC}"; return 1; }
  if ! xray_parse_link "$link"; then return 1; fi

  xray_state_init
  printf '%s' "$link" | sudo tee "$XRAY_LINK_FILE" > /dev/null
  sudo chmod 600 "$XRAY_LINK_FILE" 2>/dev/null
  printf '%s|%s\n' "$XR_PROTO" "$XR_REMARK" | sudo tee "$XRAY_META_FILE" > /dev/null

  echo -e "${GREEN}Config saved: [$XR_PROTO] $XR_REMARK${NC}"
  read -r -p "Connect now? [Y/n]: " ans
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
  ip=$(curl -fsS --connect-timeout 5 --max-time 12 \
        --socks5-hostname "127.0.0.1:$XRAY_SOCKS_PORT" \
        https://api.ipify.org 2>/dev/null | tr -d '[:space:]')
  if _is_ip "$ip"; then
    echo -e "${GREEN}Proxy IP  : $ip${NC}"
    echo -e "${GREEN}Connection OK.${NC}"
  else
    echo -e "${RED}No valid response through the proxy.${NC}"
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
  local ans
  read -r -p "Remove Xray-core completely? [y/N]: " ans
  [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  run_loading "Stopping Xray" sudo systemctl stop xray
  run_loading "Removing Xray-core" bash -c \
    "curl -fsSL -H 'Cache-Control: no-cache' -H 'Pragma: no-cache' \"$(fresh_url "$XRAY_INSTALL_URL")\" -o /tmp/xray-install.sh && bash /tmp/xray-install.sh remove"
  sudo rm -f "$XRAY_LINK_FILE" "$XRAY_META_FILE"
  xray_ip_cache_clear
  echo -e "${GREEN}Xray-core removed.${NC}"
}
