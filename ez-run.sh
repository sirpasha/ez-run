#!/bin/bash

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

title_box() {
  title="$1"
  width=$(tput cols)
  inner_width=$((width - 2))  # چون دو تا │ داریم
  # طول واقعی عنوان (با در نظر گرفتن نویسه‌های چندبایتی)
  title_len=$(echo -n "$title" | wc -m)

  # اگر ایموجی یا فارسی باشه ممکنه دوبار عرض بخوان، پس بهتره تخمینی کم کنیم:
  title_width_guess=$((title_len + 2))  # فرضاً دو کاراکتر اضافی برای امنیت

  left_pad=$(((inner_width - title_width_guess) / 2))
  right_pad=$((inner_width - title_width_guess - left_pad + 1))

  top_line=$(printf '─%.0s' $(seq 1 $inner_width))

  echo -e "${YELLOW}┌$top_line┐"
  printf '│%*s%s%*s│\n' "$left_pad" '' "$title" "$right_pad" ''
  echo -e "└$top_line┘${NC}"
}


main_menu () {
  while true; do
    clear
    title_box "🚀 Main Menu"
    echo -e "${YELLOW} [1] → ${NC}  💻 System Settings${NC}"
    echo -e "${YELLOW} [2] → ${NC}  🚇 Tunnels${NC}"
    echo -e "${YELLOW} [3] → ${NC}  🚇 Reverse Tunnels${NC}"
    echo -e "${YELLOW} [4] → ${NC}  📅 Panels${NC}"
    echo -e "${YELLOW} [5] → ${NC}  🧱 Firewall & Security${NC}"
    echo -e ""
    echo -e "${RED} [0] →   Exit${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        clear
        system_settings
        ;;
      2)
      clear
        tunnels_menu
        ;;
      3)
      clear
        reverse_tunnels_menu
        ;;
      0)
        clear
        echo "Goodbye!"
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
    echo -e ""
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

tunnels_menu () {
    while true; do
    clear
    title_box "🚇 Tunnels"
    echo -e "${YELLOW} [1] → ${NC} 6TO4"
    echo -e ""
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        echo "Tunnel 6 to 4 Chosen...!"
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
    echo -e ""
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Choose One: " cntype
    case $cntype in 
      1)
        clear
        backhaul_menu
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
    echo -e ""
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
  echo -e "${YELLOW}Running apt update...${NC}"
  echo -e "${YELLOW}Please wait...${NC}"
  apt update &> /dev/null
  echo -e "${GREEN}Completed successfully.${NC}"
}

upgrade_system() {
  echo -e "${YELLOW}Running apt update && apt upgrade ...${NC}"
  echo -e "${YELLOW}Please wait...${NC}"
  apt update && apt upgrade -y &> /dev/null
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

  # بکاپ از فایل اصلی
  sudo cp "$hosts_file" "${hosts_file}.bak"

  # چک وجود 127.0.1.1
  if grep -q "^127\.0\.1\.1" "$hosts_file"; then
    echo "Hosts file is already fixed."
    sudo sed -i "s/^127\.0\.1\.1.*/127.0.1.1   $current_hostname/" "$hosts_file"
  else
    echo "Host file is fixed now!"
    echo "127.0.1.1   $current_hostname" | sudo tee -a "$hosts_file" > /dev/null
  fi

  echo -e "Host file OK!"
}

changeDNS() {
  rec="$1"
  fix_hosts_entry
  if [ "$rec" = "googlecf" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" | sudo tee /etc/resolv.conf > /dev/null
    sudo chattr +i /etc/resolv.conf &> /dev/null
    echo -e "${GREEN}Google + Cloudflare Chosen.${NC}"
    echo -e "\nCurrent nameservers:" && grep nameserver /etc/resolv.conf
  fi
  if [ "$rec" = "shecan" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    printf "nameserver 185.51.200.2\nnameserver 178.22.122.100\n" | sudo tee /etc/resolv.conf > /dev/null
    sudo chattr +i /etc/resolv.conf &> /dev/null
    echo -e "${GREEN}Shecan Chosen.${NC}"
    echo -e "\nCurrent nameservers:" && grep nameserver /etc/resolv.conf
  fi
  if [ "$rec" = "googleonly" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    printf "nameserver 8.8.8.8\nnameserver 8.8.4.4\n" | sudo tee /etc/resolv.conf > /dev/null
    sudo chattr +i /etc/resolv.conf &> /dev/null
    echo -e "${GREEN}Google Chosen.${NC}"
    echo -e "\nCurrent nameservers:" && grep nameserver /etc/resolv.conf
  fi
  if [ "$rec" = "cfonly" ]; then
    sudo chattr -i /etc/resolv.conf &> /dev/null
    printf "nameserver 1.1.1.1\nnameserver 1.0.0.1\n" | sudo tee /etc/resolv.conf > /dev/null
    sudo chattr +i /etc/resolv.conf &> /dev/null
    echo -e "${GREEN}Cloudflare Chosen.${NC}"
    echo -e "\nCurrent nameservers:" && grep nameserver /etc/resolv.conf
  fi
}

setHostname() {
  read -p "Enter your prefered hostname:" hostname
  sudo hostnamectl set-hostname $hostname &> /dev/null
  echo -e "Hostname updated to $hostname. Reboot your server to apply settings."
}

install_certbot() {
  echo -e "Installing/Updating Certbot..."
  sudo apt install certbot -y &> /dev/null
  echo -e "${GREEN}Certbot installed successfully!${NC}"
}
getCert () {
  clear
  read -p "Enter your domain name (no wildcards):" domain
  echo -e "${YELLOW}Getting Certificate...${NC}"
  sudo certbot certonly --agree-tos --no-eff-email --email no-reply@$domain --standalone -d $domain > /dev/null
}

backhaul_install () {
  clear
  ARCH=$(dpkg --print-architecture);
  echo -e "${BLUE}CPU Arch: ${YELLOW}$ARCH${NC}"
  VERSION=$(curl -s https://api.github.com/repos/Musixal/Backhaul/releases/latest | grep -oP '"tag_name": "\K(.*)(?=")')
  echo -e "${BLUE}Backhaul Latest Version: ${YELLOW}$VERSION${NC}"
  LINK=https://github.com/Musixal/Backhaul/releases/download/$VERSION/backhaul_linux_$ARCH.tar.gz
  echo -e "${BLUE}Downloading Backhaul...${NC}"
  wget "$LINK" -O "backhaul.tar.gz" &> /dev/null
  echo -e "${BLUE}Backhaul Downloaded!${NC}"
  tar -zxvf backhaul.tar.gz &> /dev/null
  echo -e "${BLUE}Backhaul Extracted!${NC}"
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

# وضعیت سرویس
status=$(systemctl is-active "$service_name")
enabled=$(systemctl is-enabled "$service_name")

# عنوان سرویس از فایل systemd
unit_file=$(systemctl status "$service_name" | grep 'Loaded:' | sed -n 's/.*(\(.*\));.*/\1/p')

# لاگ‌ها
logs=$(journalctl -u "$service_name" -n 3 --no-pager)

# خروجی نهایی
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
    echo -e ""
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
    echo -e ""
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

  # اگر ورودی خالی باشد، تایید شده است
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

  # اگر ورودی خالی باشد، تایید شده است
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
    echo -e ""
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

dns_menu () {
while true; do
    clear
    title_box "🌐 DNS Settings"
    echo -e "${YELLOW} [1] → ${NC} Google + Cloudflare"
    echo -e "${YELLOW} [2] → ${NC} Google"
    echo -e "${YELLOW} [3] → ${NC} Cloudflare"
    echo -e "${YELLOW} [4] → ${NC} Shecan"
    echo -e ""
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -p "Select an Item: " item
    case $item in 
      1)
        changeDNS googlecf
        read -p "Press Enter to continue..."
        ;;
      2)
        changeDNS googleonly
        read -p "Press Enter to continue..."
        ;;
      3)
        changeDNS cfonly
        read -p "Press Enter to continue..."
        ;;
      4)
        changeDNS shecan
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
