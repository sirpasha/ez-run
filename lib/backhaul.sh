#!/usr/bin/env bash
# =============================================================================
#  lib/backhaul.sh — Backhaul binary install + server/client config builders
#
#  Generates /etc/backhaul/<name>.toml and /etc/systemd/system/backhaul-<name>.service
# =============================================================================

BACKHAUL_CONFIG_DIR="/etc/backhaul"
BACKHAUL_SERVICE_DIR="/etc/systemd/system"

# ---------------------------------------------------------------------------
#  Install / update the binary
# ---------------------------------------------------------------------------
backhaul_install() {
  clear
  local arch version link
  arch=$(dpkg --print-architecture)
  echo -e "${BLUE}CPU Arch: ${YELLOW}$arch${NC}"

  version=$(curl -fsSL --connect-timeout 8 --max-time 20 \
    https://api.github.com/repos/Musixal/Backhaul/releases/latest 2>/dev/null \
    | grep -oP '"tag_name":\s*"\K(.*)(?=")')
  if [ -z "$version" ]; then
    echo -e "${RED}Could not determine the latest Backhaul version.${NC}"
    echo -e "${YELLOW}Fix: set a working DNS or connect Xray, then retry.${NC}"
    return 1
  fi
  echo -e "${BLUE}Backhaul Latest Version: ${YELLOW}$version${NC}"

  link="https://github.com/Musixal/Backhaul/releases/download/$version/backhaul_linux_$arch.tar.gz"
  if ! run_loading "Downloading Backhaul $version" curl -fsSL --connect-timeout 8 --max-time 120 "$link" -o /tmp/backhaul.tar.gz; then
    echo -e "${RED}Download failed.${NC}"
    return 1
  fi

  run_loading "Extracting Backhaul" tar -zxf /tmp/backhaul.tar.gz -C /tmp
  sudo chmod +x /tmp/backhaul
  sudo mv /tmp/backhaul /usr/local/bin/backhaul
  echo -e "${BLUE}Binary Created!${NC}"

  sudo mkdir -p "$BACKHAUL_CONFIG_DIR"
  echo -e "${BLUE}Config directory created in $BACKHAUL_CONFIG_DIR${NC}"

  rm -f /tmp/backhaul.tar.gz /tmp/README.md /tmp/LICENSE 2>/dev/null
  echo -e "${BLUE}Unnecessary files have been deleted!${NC}"
  echo -e "${GREEN}Backhaul $(backhaul -v 2>/dev/null) is installed successfully!${NC}"
}

# ---------------------------------------------------------------------------
#  Service status viewer
# ---------------------------------------------------------------------------
status_viewer() {
  local service_name="$1"
  if [[ -z "$service_name" ]]; then
    echo "⚠️  Please provide a systemd service name."
    return 1
  fi

  local status enabled logs
  status=$(systemctl is-active "$service_name" 2>/dev/null)
  enabled=$(systemctl is-enabled "$service_name" 2>/dev/null)
  logs=$(journalctl -u "$service_name" -n 3 --no-pager 2>/dev/null)

  echo -e "${YELLOW}🛠️  Service:${NC} $service_name"
  echo -e "${YELLOW}🔌 Enabled:${NC} $enabled"
  echo -e "${YELLOW}📊 Status:${NC} $status"
  echo -e "${YELLOW}📝 Logs:${NC}"
  echo -e "${BLUE}$logs${NC}"
}

# ---------------------------------------------------------------------------
#  List / manage existing configs
# ---------------------------------------------------------------------------
get_backhaul_services() {
  local CONFIG_DIR="$BACKHAUL_CONFIG_DIR"
  local SERVICE_DIR="$BACKHAUL_SERVICE_DIR"

  while true; do
    clear
    title_box "🔧 Available Backhaul Configs"
    local i=1
    local -a options=()
    local -a files=()

    shopt -s nullglob
    files=("$CONFIG_DIR"/*.toml)
    shopt -u nullglob

    if [[ ${#files[@]} -eq 0 ]]; then
      echo -e "${RED}❌ No Backhaul configs found. Create a new Config/Service first.${NC}"
      footer_box
      ezrun_pause $'\nPress Enter to go back...'
      return
    fi

    local file config_name service_name config_type status indicator display_type
    for file in "${files[@]}"; do
      config_name=$(basename "$file" .toml)
      service_name="backhaul-$config_name.service"
      config_type=$(head -n 1 "$file" | sed 's/\[\(.*\)\]/\1/')

      if [[ -f "$SERVICE_DIR/$service_name" ]]; then
        status=$(systemctl is-active "$service_name" 2>/dev/null)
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
        display_type="❓ Unknown"
      fi

      echo -e "${YELLOW}[$i] → ${NC}$config_name [${BLUE}$display_type${NC}] ($indicator)"
      options+=("$config_name")
      ((i++))
    done
    footer_box
    echo -e "${RED}\n[0] →  Go Back${NC}"
    read -r -p $'\n📦 Choose a config by number: ' choice

    if [[ "$choice" == "0" ]]; then
      break
    fi

    local selected="${options[$((choice-1))]}"
    if [[ -z "$selected" ]]; then
      echo "❌ Invalid choice."
      ezrun_pause
      continue
    fi

    service_name="backhaul-$selected.service"
    local config_path="$CONFIG_DIR/$selected.toml"
    local service_path="$SERVICE_DIR/$service_name"
    clear
    title_box "📦 Managing: $selected Service"

    PS3=$'\nChoose an action: '
    select action in "View Config File" "View service File" "Status" "Start" "Restart" "Stop" "Delete (Config + Service)" "Back To Configs"; do
      case "$REPLY" in
        1) cat "$config_path" ;;
        2) cat "$service_path" ;;
        3) echo; systemctl status "$service_name" 2>/dev/null | tail -n 10 ;;
        4) sudo systemctl start "$service_name" && echo "✅ Started." ;;
        5) sudo systemctl restart "$service_name" && echo "🔁 Restarted."; break ;;
        6) sudo systemctl stop "$service_name" && echo "🛑 Stopped."; break ;;
        7)
          read -r -p "⚠️ Are you sure you want to delete config & service? (y/N): " confirm
          if [[ "$confirm" =~ ^[Yy]$ ]]; then
            sudo systemctl stop "$service_name" 2>/dev/null
            sudo systemctl disable "$service_name" 2>/dev/null
            sudo rm -f "$config_path" "$service_path"
            sudo systemctl daemon-reexec
            echo "🧹 Removed config and service for $selected."
          else
            echo "❌ Cancelled."
          fi
          break
          ;;
        8|0) break ;;
        *) echo "❌ Invalid option." ;;
      esac
    done
  done
}

# ---------------------------------------------------------------------------
#  Port mapping input
# ---------------------------------------------------------------------------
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

  local input
  read -r -p "Enter ports in comma-separated format: " input
  local -a ports
  IFS=',' read -ra ports <<< "$input"

  valid_ports=()
  local port trimmed
  for port in "${ports[@]}"; do
    trimmed=$(echo "$port" | xargs)
    [ -z "$trimmed" ] && continue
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
    return 1
  fi

  echo -e "\n✅ Valid Ports"
  local p
  for p in "${valid_ports[@]}"; do
    echo " - $p"
  done
  return 0
}

# ---------------------------------------------------------------------------
#  Shared systemd unit writer
#  Usage: _backhaul_write_unit <config-name>
# ---------------------------------------------------------------------------
_backhaul_write_unit() {
  local config="$1"
  local service_path="$BACKHAUL_SERVICE_DIR/backhaul-$config.service"
  {
    echo "[Unit]"
    echo "Description=Backhaul [$config]"
    echo "After=network.target"
    echo ""
    echo "[Service]"
    echo "Type=simple"
    echo "ExecStart=/usr/local/bin/backhaul -c $BACKHAUL_CONFIG_DIR/$config.toml"
    echo "Restart=always"
    echo "RestartSec=3"
    echo "LimitNOFILE=1048576"
    echo ""
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } | sudo tee "$service_path" > /dev/null

  sudo systemctl daemon-reload
  sudo systemctl enable "backhaul-$config.service" &> /dev/null
  sudo systemctl start "backhaul-$config.service"
}

# ---------------------------------------------------------------------------
#  Server config builder
# ---------------------------------------------------------------------------
create_backhaul_server() {
  local transport="$1"
  local random_str random_listen_port random_num random_port
  local config bindip bindport token
  local mux_version mux_con mux_framesize mux_recievebuffer mux_streambuffer
  local channel_size keepalive_period nodelay heartbeat sniffer web_port sniffer_log log_level
  local domain tls_cert tls_key

  random_str=$(tr -dc A-Za-z </dev/urandom | head -c 6)
  read -r -p "Choose a config name [default: ${random_str}]: " config
  config=${config:-$random_str}

  read -r -p "Bind IP [default: 0.0.0.0]: " bindip
  bindip=${bindip:-"0.0.0.0"}

  random_listen_port=$(shuf -i 1000-9999 -n 1)
  read -r -p "Bind PORT [default: $random_listen_port]: " bindport
  bindport=${bindport:-$random_listen_port}

  random_num=$(tr -dc 0-9 </dev/urandom | head -c 12)
  read -r -p "Token [default: ${random_num}]: " token
  token=${token:-$random_num}

  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    read -r -p "Mux Version [1/2, default: 1]: " mux_version
    mux_version=${mux_version:-1}
    if [[ "$mux_version" != 1 && "$mux_version" != 2 ]]; then
      echo "❌ Invalid input. Please enter 1 or 2."
      return 1
    fi
    read -r -p "Mux Connections [default: 8]: " mux_con
    mux_con=${mux_con:-8}
    read -r -p "Mux Frame Size [default: 32768]: " mux_framesize
    mux_framesize=${mux_framesize:-32768}
    read -r -p "Mux Receive Buffer [default: 4194304]: " mux_recievebuffer
    mux_recievebuffer=${mux_recievebuffer:-4194304}
    read -r -p "Mux Stream Buffer [default: 65536]: " mux_streambuffer
    mux_streambuffer=${mux_streambuffer:-65536}
  fi

  read -r -p "Channel Size [default: 2048]: " channel_size
  channel_size=${channel_size:-2048}

  if [[ "$transport" != "udp" ]]; then
    read -r -p "Keepalive period [default: 75]: " keepalive_period
    keepalive_period=${keepalive_period:-75}
    read -r -p "No Delay [true/false, default: true]: " nodelay
    nodelay=${nodelay:-true}
    if [[ "$nodelay" != "true" && "$nodelay" != "false" ]]; then
      echo "❌ Invalid input. Please enter 'true' or 'false'."
      return 1
    fi
  fi

  read -r -p "Heartbeat [default: 40]: " heartbeat
  heartbeat=${heartbeat:-40}

  read -r -p "Sniffer [true/false, default: false]: " sniffer
  sniffer=${sniffer:-false}
  if [[ "$sniffer" != "true" && "$sniffer" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    return 1
  fi

  random_port=$(shuf -i 1000-9999 -n 1)
  read -r -p "Web port [default: ${random_port}]: " web_port
  web_port=${web_port:-$random_port}

  read -r -p "Sniffer log [default: /root/${random_str}.json]: " sniffer_log
  sniffer_log=${sniffer_log:-"/root/${random_str}.json"}

  local valid_levels=("panic" "fatal" "error" "warn" "info" "debug" "trace")
  read -r -p "Choose log level [panic/fatal/error/warn/info/debug/trace] (default: info): " log_level
  log_level=${log_level:-"info"}
  if [[ ! " ${valid_levels[*]} " =~ " ${log_level} " ]]; then
    echo "❌ Invalid input. Please enter a valid log level."
    return 1
  fi

  if [[ "$transport" == "wss" || "$transport" == "wssmux" ]]; then
    echo -e "${YELLOW}The Certificates which are certified by \"CERTBOT\" are available for now.\nJust Enter your domain or subdomain even you have ussued once before.${NC}"
    read -r -p "TLS domain/subdomain (for certificate): " domain
    tls_cert="/etc/letsencrypt/live/$domain/fullchain.pem"
    tls_key="/etc/letsencrypt/live/$domain/privkey.pem"

    if [[ -f "$tls_cert" && -f "$tls_key" ]]; then
      echo "✅ Certificate already exists for $domain"
    else
      echo "🔄 Certificate not found. Attempting to issue via Certbot..."
      sudo certbot certonly --agree-tos --no-eff-email --email "no-reply@$domain" --standalone -d "$domain" > /dev/null
      if [[ -f "$tls_cert" && -f "$tls_key" ]]; then
        echo "✅ Certificate successfully issued for $domain"
      else
        echo "❌ Failed to issue certificate. Aborting."
        return 1
      fi
    fi
  fi

  read_ports || return 1

  local ports_display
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

  local confirm
  read -r -p "✅ Confirm and continue? (Press Enter to confirm, Ctrl+C to cancel): " confirm
  if [[ -n "$confirm" ]]; then
    echo "❌ Invalid input. Operation canceled."
    return 1
  fi

  clear
  local config_path="$BACKHAUL_CONFIG_DIR/$config.toml"
  sudo mkdir -p "$BACKHAUL_CONFIG_DIR"
  {
    echo "[server]"
    echo "bind_addr = \"$bindip:$bindport\""
    if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "mux_con = $mux_con"
      echo "mux_version = $mux_version"
      echo "mux_framesize = $mux_framesize"
      echo "mux_recievebuffer = $mux_recievebuffer"
      echo "mux_streambuffer = $mux_streambuffer"
    fi
    echo "transport = \"$transport\""
    echo "token = \"$token\""
    echo "channel_size = $channel_size"
    if [[ "$transport" != "udp" ]]; then
      echo "keepalive_period = $keepalive_period"
      echo "nodelay = $nodelay"
    fi
    if [[ "$transport" == "wss" || "$transport" == "wssmux" ]]; then
      echo "tls_cert = \"$tls_cert\""
      echo "tls_key = \"$tls_key\""
    fi
    echo "heartbeat = $heartbeat"
    echo "sniffer = $sniffer"
    echo "web_port = $web_port"
    echo "sniffer_log = \"$sniffer_log\""
    echo "log_level = \"$log_level\""
    echo "ports = ["
    local port
    for port in "${valid_ports[@]}"; do
      echo "  \"$port\","
    done
    echo "]"
  } | sudo tee "$config_path" > /dev/null

  _backhaul_write_unit "$config"
  clear
  echo -e "${GREEN}Config and Service file created for: $config${NC}"
  status_viewer "backhaul-$config.service"
}

# ---------------------------------------------------------------------------
#  Client config builder
# ---------------------------------------------------------------------------
create_backhaul_client() {
  local transport="$1"
  local random_str random_listen_port random_num random_port
  local config bindip bindport token edge_ip
  local mux_version mux_framesize mux_recievebuffer mux_streambuffer connection_pool
  local aggressive_pool keepalive_period dial_timeout nodelay retry_interval
  local sniffer web_port sniffer_log log_level

  random_str=$(tr -dc A-Za-z </dev/urandom | head -c 6)
  read -r -p "Choose a config name [default: ${random_str}]: " config
  config=${config:-$random_str}

  read -r -p "Server IP/Address [default: 0.0.0.0]: " bindip
  bindip=${bindip:-"0.0.0.0"}

  random_listen_port=$(shuf -i 1000-9999 -n 1)
  read -r -p "Listen PORT [default: $random_listen_port]: " bindport
  bindport=${bindport:-$random_listen_port}

  random_num=$(tr -dc 0-9 </dev/urandom | head -c 12)
  read -r -p "Token [default: ${random_num}]: " token
  token=${token:-$random_num}

  if [[ "$transport" == "wss" || "$transport" == "ws" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    read -r -p "Edge IP [default: null]: " edge_ip
    edge_ip=${edge_ip:-""}
  fi

  if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
    read -r -p "Mux Version [1/2, default: 1]: " mux_version
    mux_version=${mux_version:-1}
    if [[ "$mux_version" != 1 && "$mux_version" != 2 ]]; then
      echo "❌ Invalid input. Please enter 1 or 2."
      return 1
    fi
    read -r -p "Mux Frame Size [default: 32768]: " mux_framesize
    mux_framesize=${mux_framesize:-32768}
    read -r -p "Mux Receive Buffer [default: 4194304]: " mux_recievebuffer
    mux_recievebuffer=${mux_recievebuffer:-4194304}
    read -r -p "Mux Stream Buffer [default: 65536]: " mux_streambuffer
    mux_streambuffer=${mux_streambuffer:-65536}
  fi

  read -r -p "Connection pool [default: 8]: " connection_pool
  connection_pool=${connection_pool:-8}

  read -r -p "Aggressive pool [true/false, default: false]: " aggressive_pool
  aggressive_pool=${aggressive_pool:-false}
  if [[ "$aggressive_pool" != "true" && "$aggressive_pool" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    return 1
  fi

  if [[ "$transport" != "udp" ]]; then
    read -r -p "Keepalive period [default: 75]: " keepalive_period
    keepalive_period=${keepalive_period:-75}
    read -r -p "Dial timeout [default: 10]: " dial_timeout
    dial_timeout=${dial_timeout:-10}
    read -r -p "No Delay [true/false, default: true]: " nodelay
    nodelay=${nodelay:-true}
    if [[ "$nodelay" != "true" && "$nodelay" != "false" ]]; then
      echo "❌ Invalid input. Please enter 'true' or 'false'."
      return 1
    fi
  fi

  read -r -p "Retry interval [default: 3]: " retry_interval
  retry_interval=${retry_interval:-3}

  read -r -p "Sniffer [true/false, default: false]: " sniffer
  sniffer=${sniffer:-false}
  if [[ "$sniffer" != "true" && "$sniffer" != "false" ]]; then
    echo "❌ Invalid input. Please enter 'true' or 'false'."
    return 1
  fi

  random_port=$(shuf -i 1000-9999 -n 1)
  read -r -p "Web port [default: ${random_port}]: " web_port
  web_port=${web_port:-$random_port}

  read -r -p "Sniffer log [default: /root/${random_str}.json]: " sniffer_log
  sniffer_log=${sniffer_log:-"/root/${random_str}.json"}

  local valid_levels=("panic" "fatal" "error" "warn" "info" "debug" "trace")
  read -r -p "Choose log level [panic/fatal/error/warn/info/debug/trace] (default: info): " log_level
  log_level=${log_level:-"info"}
  if [[ ! " ${valid_levels[*]} " =~ " ${log_level} " ]]; then
    echo "❌ Invalid input. Please enter a valid log level."
    return 1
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
    echo "🌍 Edge IP:             $edge_ip"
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

  local confirm
  read -r -p "✅ Confirm and continue? (Press Enter to confirm, Ctrl+C to cancel): " confirm
  if [[ -n "$confirm" ]]; then
    echo "❌ Invalid input. Operation canceled."
    return 1
  fi

  clear
  local config_path="$BACKHAUL_CONFIG_DIR/$config.toml"
  sudo mkdir -p "$BACKHAUL_CONFIG_DIR"
  {
    echo "[client]"
    echo "remote_addr = \"$bindip:$bindport\""
    if [[ "$transport" == "wss" || "$transport" == "ws" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "edge_ip = \"$edge_ip\""
    fi
    if [[ "$transport" == "tcpmux" || "$transport" == "wsmux" || "$transport" == "wssmux" ]]; then
      echo "mux_version = $mux_version"
      echo "mux_framesize = $mux_framesize"
      echo "mux_recievebuffer = $mux_recievebuffer"
      echo "mux_streambuffer = $mux_streambuffer"
    fi
    echo "transport = \"$transport\""
    echo "token = \"$token\""
    echo "connection_pool = $connection_pool"
    echo "aggressive_pool = $aggressive_pool"
    if [[ "$transport" != "udp" ]]; then
      echo "keepalive_period = $keepalive_period"
      echo "dial_timeout = $dial_timeout"
      echo "nodelay = $nodelay"
    fi
    echo "retry_interval = $retry_interval"
    echo "sniffer = $sniffer"
    echo "web_port = $web_port"
    echo "sniffer_log = \"$sniffer_log\""
    echo "log_level = \"$log_level\""
  } | sudo tee "$config_path" > /dev/null

  _backhaul_write_unit "$config"
  clear
  echo -e "${GREEN}Config and Service file created for: $config${NC}"
  status_viewer "backhaul-$config.service"
}
