#!/usr/bin/env bash
# =============================================================================
#  menus/software.sh — Install software menu
# =============================================================================

# Install-or-remove helper for simple apt packages.
# Usage: _software_toggle <pkg> <binary> <version-cmd...>
_software_toggle() {
  local pkg="$1" bin="$2"; shift 2
  local ask
  if check_installed "$bin"; then
    echo -e "${GREEN}$pkg is already installed!${NC}"
    "$@" 2>/dev/null
    read -r -p "Do you want to remove this software? [y/n]: " ask
    if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
      uninstall_software "$pkg"
    fi
  else
    run_loading "Installing $pkg" sudo apt install "$pkg" -y
    "$@" 2>/dev/null
  fi
}

install_software() {
  ezrun_load lib/mirrors.sh || { echo "cannot load mirrors module"; return 1; }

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
    read -r -p "Choose One: " cntype
    case "$cntype" in
      1)
        clear
        if check_installed "docker"; then
          echo "Docker is already installed!"
          read -r -p "Do you want to remove this software? [y/n]: " ask
          if [[ "$ask" == "y" || "$ask" == "Y" ]]; then
            uninstall_software "docker"
          fi
        else
          echo -e "${YELLOW}Note: If your server is inside Iran, set DNS first (System Settings → DNS Settings) to avoid download failures.${NC}"
          echo "Installing Docker..."
          if check_installed "curl"; then
            echo -e "${GREEN}Curl already installed!${NC}"
          else
            run_loading "Installing curl" sudo apt install curl -y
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
        ezrun_pause
        ;;
      2) clear; set_docker_mirror; ezrun_pause ;;
      3) clear; _software_toggle haproxy haproxy haproxy -v; ezrun_pause ;;
      4) clear; _software_toggle nginx nginx nginx -v; ezrun_pause ;;
      5) clear; _software_toggle apache2 apache2 apache2 -v; ezrun_pause ;;
      6) clear; _software_toggle ufw ufw ufw --version; ezrun_pause ;;
      7) clear; _software_toggle jq jq jq --version; ezrun_pause ;;
      8) clear; _software_toggle netplan.io netplan netplan --version; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
