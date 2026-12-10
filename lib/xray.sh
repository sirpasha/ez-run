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

XRAY_BIN="${XRAY_BIN:-/usr/local/bin/xray}"
XRAY_SERVICE_FILE="${XRAY_SERVICE_FILE:-/etc/systemd/system/xray.service}"
XRAY_SHARE_DIR="${XRAY_SHARE_DIR:-/usr/local/share/xray}"
XRAY_MIRROR_FILE="${XRAY_MIRROR_FILE:-$XRAY_STATE_DIR/xray.mirror}"

XR_PROTO=""
XR_REMARK=""
XR_OUTBOUND=""

# Release assets are fetched directly (no install script). github.com is tried
# first, then the mirrors that are actually alive. Dead proxies (ghfast.top,
# github.moeyy.xyz, hub.gitmirror.com, gh.llkk.cc, ghproxy.cc, gh-proxy.net)
# were removed on purpose — they return 403/000 and only slow the fallback down.
XRAY_RELEASE_DEFAULT="https://github.com/XTLS/Xray-core/releases/latest/download"
XRAY_RELEASE_MIRRORS=(
  "https://ghproxy.net/https://github.com/XTLS/Xray-core/releases/latest/download"
  "https://gh-proxy.com/https://github.com/XTLS/Xray-core/releases/latest/download"
)

# raw.githubusercontent.com serves repository files (not release assets), so it
# is used for the geo data files and as a base for user-supplied raw links.
XRAY_RAW_BASE="${XRAY_RAW_BASE:-https://raw.githubusercontent.com}"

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

  local security="" sni="" net="tcp" path="" hosthdr="" flow="" fp="" pbk="" sid="" spx="" alpn="" serviceName="" mode="" enc=""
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
        encryption) enc="$v" ;;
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

  # Honor the link's own VLESS encryption. Newer Xray refuses a plain VLESS
  # outbound (security=none) to a public IP unless VLESS encryption is set, so
  # hardcoding "none" here is what broke links that carry encryption=… .
  local encjson="\"encryption\":\"$(json_escape "${enc:-none}")\""

  XR_PROTO="vless"
  XR_REMARK="${remark:-$addr:$port}"
  XR_OUTBOUND="{\"protocol\":\"vless\",\"settings\":{\"vnext\":[{\"address\":\"$(json_escape "$addr")\",\"port\":$port,\"users\":[{\"id\":\"$(json_escape "$uuid")\",$encjson$flowjson}]}]},\"streamSettings\":{$stream}}"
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
#  Release download (no install script — works on blocked servers)
# ---------------------------------------------------------------------------
# Map the machine architecture to the Xray-core release asset suffix.
xray_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  echo "64" ;;
    aarch64|arm64) echo "arm64-v8a" ;;
    armv7l|armv7)  echo "arm32-v7a" ;;
    armv6l|armv6)  echo "arm32-v6" ;;
    i386|i686|x86) echo "32" ;;
    s390x)         echo "s390x" ;;
    riscv64)       echo "riscv64" ;;
    mips64)        echo "mips64" ;;
    mips64el)      echo "mips64le" ;;
    mips)          echo "mips32" ;;
    mipsel)        echo "mips32le" ;;
    *)             echo "" ;;
  esac
}

# Print the release bases in the order they should be tried: the saved mirror
# (if the user picked one), then GitHub, then the public mirrors.
xray_release_bases() {
  local saved="" m
  [ -f "$XRAY_MIRROR_FILE" ] && saved=$(cat "$XRAY_MIRROR_FILE" 2>/dev/null | tr -d '[:space:]')
  [ -n "$saved" ] && printf '%s\n' "$saved"
  printf '%s\n' "$XRAY_RELEASE_DEFAULT"
  for m in "${XRAY_RELEASE_MIRRORS[@]}"; do
    [ "$m" = "$saved" ] && continue
    printf '%s\n' "$m"
  done
}

# Download one URL to <out> with a live spinner, so a slow or blocked source
# never looks like a frozen screen. Returns 0 only when the file exists and
# starts with "PK" (a real zip, not an HTML error page).
_xray_dl_one() {
  local url="$1" out="$2" pid rc start now idx=0 spin='|/-\'
  rm -f "$out" 2>/dev/null
  # -f: a 403/404 body is never written.
  curl -fL --connect-timeout 8 --max-time 120 \
    "${EZRUN_CURL_PROXY[@]}" "$url" -o "$out" > /dev/null 2>&1 &
  pid=$!
  start=$(date +%s)
  while kill -0 "$pid" 2>/dev/null; do
    now=$(date +%s)
    printf "\r    ${BLUE}[%s]${NC} downloading ... %ss " "${spin:idx%4:1}" "$((now - start))"
    sleep 0.1
    idx=$((idx + 1))
  done
  wait "$pid"; rc=$?
  printf "\r\033[K"
  [ "$rc" -eq 0 ] && [ -s "$out" ] && [ "$(head -c 2 "$out" 2>/dev/null)" = "PK" ]
}

# Download the release zip for this architecture. Sets XRAY_ZIP on success.
#
# A saved source may be either a base directory (…/latest/download) or a full
# URL to a .zip file (e.g. a raw.githubusercontent.com link the user pasted).
#
# Every source is tried with a visible spinner and a bounded timeout. If all
# fail, the user is offered a mirror picker and a single retry instead of being
# dropped back to a silent failure (which used to force a Ctrl+C / script exit).
xray_download_release() {
  local attempt="${1:-1}"
  local arch asset out base url short
  arch=$(xray_arch)
  if [ -z "$arch" ]; then
    echo -e "${RED}Unsupported CPU architecture: $(uname -m)${NC}"
    return 1
  fi
  asset="Xray-linux-${arch}.zip"
  out="/tmp/ezrun-xray.zip"
  _ezrun_proxy_flags

  while IFS= read -r base; do
    [ -z "$base" ] && continue
    case "$base" in
      *.zip) url="$base" ;;
      *)     url="$base/$asset" ;;
    esac
    short=$(printf '%s' "$base" | sed 's#^https\?://##')
    echo -e "${YELLOW}  → $short${NC}"
    if _xray_dl_one "$url" "$out"; then
      XRAY_ZIP="$out"
      echo -e "${GREEN}  ✔ downloaded $asset${NC}"
      return 0
    fi
    echo -e "${RED}  ✖ failed${NC}"
  done < <(xray_release_bases)

  rm -f "$out" 2>/dev/null
  echo ""
  echo -e "${RED}Could not download $asset from any source.${NC}"
  echo -e "${YELLOW}github.com is often blocked on these servers.${NC}"

  if [ "$attempt" -lt 2 ]; then
    local ans
    read -r -p "Choose a download source and retry now? [Y/n]: " ans || ans="n"
    if [[ "$ans" != "n" && "$ans" != "N" ]]; then
      xray_set_mirror
      xray_download_release 2
      return $?
    fi
  fi

  echo -e "${YELLOW}Tip: menu option [7] lets you pick a mirror or paste a full .zip URL.${NC}"
  return 1
}

# Best-effort geoip/geosite download. Never fatal: our configs do not use geo
# rules, so a blocked server can still run Xray without these files.
#
# raw.githubusercontent.com is the primary source because it is reachable from
# networks where github.com/releases is blocked. Loyalsoldier publishes the
# compiled .dat files on the "release" branch (verified: HTTP 200).
xray_fetch_geo_files() {
  local -a geoip_src=(
    "$XRAY_RAW_BASE/Loyalsoldier/v2ray-rules-dat/release/geoip.dat"
    "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat"
    "https://ghproxy.net/https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat"
  )
  local -a geosite_src=(
    "$XRAY_RAW_BASE/Loyalsoldier/v2ray-rules-dat/release/geosite.dat"
    "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat"
    "https://ghproxy.net/https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat"
  )
  local s
  _ezrun_proxy_flags

  # Bounded and visible: this is optional, so it must never look like a hang.
  echo -e "${YELLOW}Fetching geo data (optional, best-effort)...${NC}"
  for s in "${geoip_src[@]}"; do
    if curl -fsSL --connect-timeout 5 --max-time 25 "${EZRUN_CURL_PROXY[@]}" \
         "$s" -o /tmp/ezrun-geoip.dat 2>/dev/null \
       && [ -s /tmp/ezrun-geoip.dat ]; then
      sudo install -m 644 /tmp/ezrun-geoip.dat "$XRAY_SHARE_DIR/geoip.dat" 2>/dev/null
      break
    fi
  done
  for s in "${geosite_src[@]}"; do
    if curl -fsSL --connect-timeout 5 --max-time 25 "${EZRUN_CURL_PROXY[@]}" \
         "$s" -o /tmp/ezrun-geosite.dat 2>/dev/null \
       && [ -s /tmp/ezrun-geosite.dat ]; then
      sudo install -m 644 /tmp/ezrun-geosite.dat "$XRAY_SHARE_DIR/geosite.dat" 2>/dev/null
      break
    fi
  done
  rm -f /tmp/ezrun-geoip.dat /tmp/ezrun-geosite.dat 2>/dev/null
}

# Write the systemd unit (same layout as the official installer).
xray_write_service() {
  sudo tee "$XRAY_SERVICE_FILE" > /dev/null <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network.target nss-lookup.target

[Service]
User=nobody
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=$XRAY_BIN run -config $XRAY_CONFIG
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000
RuntimeDirectory=xray

[Install]
WantedBy=multi-user.target
EOF
}

# Let the user pin a download source (useful when github.com is blocked).
xray_set_mirror() {
  local -a opts=("$XRAY_RELEASE_DEFAULT" "${XRAY_RELEASE_MIRRORS[@]}")
  local i cur ans mark custom
  cur=""
  [ -f "$XRAY_MIRROR_FILE" ] && cur=$(cat "$XRAY_MIRROR_FILE" 2>/dev/null | tr -d '[:space:]')

  echo -e "${YELLOW}Choose the Xray-core download source:${NC}"
  echo -e " ${NC}[0]${NC} Auto (GitHub first, then mirrors)"
  for i in "${!opts[@]}"; do
    mark=""
    [ "${opts[$i]}" = "$cur" ] && mark=" ${GREEN}(current)${NC}"
    echo -e " ${YELLOW}[$((i + 1))]${NC} ${opts[$i]}$mark"
  done
  echo -e " ${YELLOW}[c]${NC} Paste a custom link (raw.githubusercontent.com or any .zip URL)"
  echo ""
  echo -e " ${BLUE}ℹ  raw.githubusercontent.com cannot serve release zips (404).${NC}"
  echo -e " ${BLUE}   Use it for geo data, or paste a full .zip URL from a mirror.${NC}"
  read -r -p "Select: " ans || ans=""

  if [ "$ans" = "0" ]; then
    sudo rm -f "$XRAY_MIRROR_FILE" 2>/dev/null
    echo -e "${GREEN}Download source: auto${NC}"
    return 0
  fi
  if [ "$ans" = "c" ] || [ "$ans" = "C" ]; then
    echo -e "${YELLOW}Paste the full URL to Xray-linux-<arch>.zip:${NC}"
    read -r custom || custom=""
    custom=$(printf '%s' "$custom" | tr -d '[:space:]')
    case "$custom" in
      http://*|https://*) ;;
      *) echo -e "${RED}Not a valid http(s) URL.${NC}"; return 1 ;;
    esac
    xray_state_init
    printf '%s' "$custom" | sudo tee "$XRAY_MIRROR_FILE" > /dev/null
    echo -e "${GREEN}Custom download source saved.${NC}"
    return 0
  fi
  if [[ "$ans" =~ ^[0-9]+$ ]] && [ "$ans" -ge 1 ] && [ "$ans" -le "${#opts[@]}" ]; then
    xray_state_init
    printf '%s' "${opts[$((ans - 1))]}" | sudo tee "$XRAY_MIRROR_FILE" > /dev/null
    echo -e "${GREEN}Download source saved.${NC}"
  else
    echo -e "${RED}Invalid choice.${NC}"
  fi
}

# ---------------------------------------------------------------------------
#  Actions
# ---------------------------------------------------------------------------
xray_install() {
  local was_installed=0 was_running=0 ans tmpd
  xray_is_running && was_running=1
  if xray_installed; then
    was_installed=1
    echo -e "${GREEN}Xray-core already installed: $(xray version 2>/dev/null | head -n1)${NC}"
    read -r -p "Reinstall / update? [y/N]: " ans || ans=""
    [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  fi

  # unzip is needed to extract the release archive.
  if ! command -v unzip > /dev/null 2>&1; then
    if ! run_loading "Installing unzip" sudo apt-get install -y unzip; then
      echo -e "${RED}unzip is required but could not be installed.${NC}"
      return 1
    fi
  fi

  echo -e "${YELLOW}Downloading Xray-core release for $(uname -m) ...${NC}"
  if ! xray_download_release; then
    return 1
  fi

  tmpd=$(mktemp -d 2>/dev/null || echo "/tmp/ezrun-xray.$$")
  mkdir -p "$tmpd" 2>/dev/null
  if ! unzip -o -q "$XRAY_ZIP" -d "$tmpd" 2>/dev/null || [ ! -f "$tmpd/xray" ]; then
    echo -e "${RED}Failed to extract the release archive.${NC}"
    rm -rf "$tmpd" "$XRAY_ZIP" 2>/dev/null
    return 1
  fi

  # A running binary cannot be overwritten ("Text file busy").
  if xray_is_running; then
    run_loading "Stopping Xray" sudo systemctl stop xray
  fi

  sudo mkdir -p "$(dirname "$XRAY_BIN")" 2>/dev/null
  run_loading "Installing Xray binary" sudo install -m 755 "$tmpd/xray" "$XRAY_BIN"
  sudo mkdir -p "$(dirname "$XRAY_CONFIG")" "$XRAY_SHARE_DIR" /var/log/xray 2>/dev/null
  sudo chmod 755 /var/log/xray 2>/dev/null

  xray_fetch_geo_files
  xray_write_service
  run_loading "Reloading systemd" sudo systemctl daemon-reload
  sudo systemctl enable xray &> /dev/null

  rm -rf "$tmpd" "$XRAY_ZIP" 2>/dev/null
  hash -r 2>/dev/null

  if ! xray_installed; then
    echo -e "${RED}Xray binary was not installed correctly.${NC}"
    return 1
  fi
  echo -e "${GREEN}Installed: $(xray version 2>/dev/null | head -n1)${NC}"

  # Bring the service back up if it was connected before the update.
  if [ "$was_running" -eq 1 ]; then
    run_loading "Restarting Xray" sudo systemctl restart xray
    xray_ip_cache_clear
  fi

  # Fresh install: guide the user straight to pasting a config link.
  if [ "$was_installed" -eq 0 ] && [ ! -f "$XRAY_LINK_FILE" ]; then
    echo ""
    echo -e "${YELLOW}Next step: paste your config link so Xray can connect.${NC}"
    read -r -p "Set config link now? [Y/n]: " ans || ans=""
    if [[ "$ans" != "n" && "$ans" != "N" ]]; then
      xray_set_link
    fi
  fi
}

# Direct SOCKS5 client mode: the server routes its traffic OUT through an
# upstream SOCKS5 proxy. One-step shortcut that reuses the Xray engine (local
# SOCKS/HTTP inbounds -> upstream socks5 outbound), so no separate daemon.
xray_direct_socks() {
  echo -e "${YELLOW}Paste the upstream SOCKS5 proxy (socks5://[user:pass@]host:port).${NC}"
  local link
  read -r link || link=""
  [ -z "$link" ] && { echo -e "${RED}Empty input.${NC}"; return 1; }
  # Accept a bare host:port too.
  [[ "$link" == *"://"* ]] || link="socks5://$link"
  if [[ "$link" != socks5://* && "$link" != socks://* ]]; then
    echo -e "${RED}This option only accepts a socks5:// link.${NC}"
    return 1
  fi
  if ! xray_parse_link "$link"; then return 1; fi

  if ! xray_installed; then
    echo -e "${YELLOW}Xray-core is required as the proxy engine. Installing it now...${NC}"
    xray_install || return 1
  fi

  xray_state_init
  printf '%s' "$link" | sudo tee "$XRAY_LINK_FILE" > /dev/null
  sudo chmod 600 "$XRAY_LINK_FILE" 2>/dev/null
  printf '%s|%s\n' "$XR_PROTO" "$XR_REMARK" | sudo tee "$XRAY_META_FILE" > /dev/null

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
    echo -e "${GREEN}Connected via SOCKS5 $XR_REMARK${NC}"
    echo -e "${YELLOW}Local SOCKS 127.0.0.1:$XRAY_SOCKS_PORT | HTTP 127.0.0.1:$XRAY_HTTP_PORT${NC}"
  else
    echo -e "${RED}Xray failed to start.${NC}"
    sudo journalctl -u xray -n 15 --no-pager
    return 1
  fi
}

xray_set_link() {
  echo -e "${YELLOW}Paste your config link (vless://, vmess://, ss://, socks:// or base64).${NC}"
  echo -e "${YELLOW}Then press Enter.${NC}"
  local link ans
  read -r link || link=""
  [ -z "$link" ] && { echo -e "${RED}Empty input.${NC}"; return 1; }
  if ! xray_parse_link "$link"; then return 1; fi

  xray_state_init
  printf '%s' "$link" | sudo tee "$XRAY_LINK_FILE" > /dev/null
  sudo chmod 600 "$XRAY_LINK_FILE" 2>/dev/null
  printf '%s|%s\n' "$XR_PROTO" "$XR_REMARK" | sudo tee "$XRAY_META_FILE" > /dev/null

  echo -e "${GREEN}Config saved: [$XR_PROTO] $XR_REMARK${NC}"
  read -r -p "Connect now? [Y/n]: " ans || ans=""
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
  read -r -p "Remove Xray-core completely? [y/N]: " ans || ans=""
  [[ "$ans" != "y" && "$ans" != "Y" ]] && return 0
  run_loading "Stopping Xray" sudo systemctl stop xray
  sudo systemctl disable xray &> /dev/null
  sudo rm -f "$XRAY_SERVICE_FILE" "$XRAY_BIN" 2>/dev/null
  sudo rm -rf "$XRAY_SHARE_DIR" /var/log/xray 2>/dev/null
  run_loading "Reloading systemd" sudo systemctl daemon-reload
  sudo rm -f "$XRAY_LINK_FILE" "$XRAY_META_FILE" "$XRAY_MIRROR_FILE" 2>/dev/null
  xray_ip_cache_clear
  hash -r 2>/dev/null
  echo -e "${GREEN}Xray-core removed.${NC}"
}
