#!/usr/bin/env bash
# =============================================================================
#  lib/system.sh — apt update/upgrade, hostname, timezone, password, certs,
#                  network information
# =============================================================================

update_system() {
  clear
  run_loading "Running apt update" apt update
  echo -e "${GREEN}Completed successfully.${NC}"
}

upgrade_system() {
  run_loading "Running apt update" apt update || return 1
  run_loading "Running apt upgrade" apt upgrade -y
  # An openssh-server upgrade restarts ssh; make sure it is enabled and up.
  ensure_ssh_enabled
  echo -e "${GREEN}Completed successfully.${NC}"
}

set_timezone() {
  echo -e "${YELLOW}Writing Asia/Tehran as default timezone...${NC}"
  sudo timedatectl set-timezone Asia/Tehran
  echo "Asia/Tehran" | sudo tee /etc/timezone > /dev/null
  echo -e "${YELLOW}Server Time: ${GREEN}$(date)${NC}"
  echo -e "${GREEN}Completed successfully.${NC}"
}

change_password() {
  local password confirm_password
  read -r -s -p "Enter new password for $USER: " password
  echo
  read -r -s -p "Confirm password: " confirm_password
  echo
  if [ "$password" != "$confirm_password" ]; then
    echo -e "${RED}Entered passwords does not match!${NC}"
    return 1
  fi
  if [ -z "$password" ]; then
    echo -e "${RED}Password cannot be empty.${NC}"
    return 1
  fi
  echo "$USER:$password" | sudo chpasswd
  echo -e "${GREEN}$USER password updated successfully.${NC}"
}

# ---------------------------------------------------------------------------
#  Network information
# ---------------------------------------------------------------------------
network_information() {
  local getIP ip_6 interface_name whois_ip country isp domain
  getIP=$(curl -fsS --noproxy '*' --connect-timeout 4 --max-time 8 https://api.ipify.org 2>/dev/null | tr -d '[:space:]')
  _is_ip "$getIP" || getIP="unknown"

  ip_6=$(curl -fsS --noproxy '*' --connect-timeout 4 --max-time 8 https://icanhazip.com 2>/dev/null | tr -d '[:space:]')
  _is_ip "$ip_6" || ip_6="not available"

  interface_name=$(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | grep -Ev 'lo|docker|br-|veth' | head -n1)

  whois_ip=$(curl -fsS --noproxy '*' --connect-timeout 4 --max-time 8 "http://ipwho.is/" 2>/dev/null)
  country=$(printf '%s' "$whois_ip" | grep -oP '"country"\s*:\s*"\K[^"]+' | head -n1)
  isp=$(printf '%s' "$whois_ip" | grep -oP '"isp"\s*:\s*"\K[^"]+' | head -n1)
  domain=$(printf '%s' "$whois_ip" | grep -oP '"connection"\s*:\s*\{[^}]*"domain"\s*:\s*"\K[^"]+' | head -n1)
  [ -z "$domain" ] && domain=$(printf '%s' "$whois_ip" | grep -oP '"domain"\s*:\s*"\K[^"]+' | head -n1)

  clear
  echo -e "########################"
  echo -e "# Interface IP: ${GREEN}$(hostname -I 2>/dev/null)${NC}"
  echo -e "# Public IP: ${GREEN}$getIP${NC}"
  echo -e "# Public IPv6: ${GREEN}$ip_6${NC}"
  echo -e "# Default Interface: ${GREEN}${interface_name:-unknown}${NC}"
  echo -e "# Your Server Location is: ${GREEN}${country:-unknown}${NC}"
  echo -e "# ISP: ${GREEN}${isp:-unknown}${NC}"
  echo -e "# Provider Domain: ${GREEN}${domain:-unknown}${NC}"
  echo -e "########################"
}

# ---------------------------------------------------------------------------
#  Hostname
# ---------------------------------------------------------------------------
fix_hosts_entry() {
  local current_hostname hosts_file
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

setHostname() {
  local hostname
  read -r -p "Enter your prefered hostname: " hostname
  [ -z "$hostname" ] && { echo -e "${RED}Empty hostname.${NC}"; return 1; }
  sudo hostnamectl set-hostname "$hostname" &> /dev/null
  fix_hosts_entry
  echo -e "Hostname updated to $hostname. Reboot your server to apply settings."
}

# ---------------------------------------------------------------------------
#  Certificates
# ---------------------------------------------------------------------------
install_certbot() {
  run_loading "Installing/Updating Certbot" sudo apt install certbot -y
  echo -e "${GREEN}Certbot installed successfully!${NC}"
}

getCert() {
  local domain
  clear
  read -r -p "Enter your domain name (no wildcards): " domain
  [ -z "$domain" ] && { echo -e "${RED}Empty domain.${NC}"; return 1; }
  run_loading "Requesting certificate for $domain" \
    sudo certbot certonly --agree-tos --no-eff-email --email "no-reply@$domain" --standalone -d "$domain"
}
