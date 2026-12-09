#!/usr/bin/env bash
# =============================================================================
#  lib/panels.sh — panel installers: 3X-UI, X-UI, Marzban, S-UI, PasarGuard
#
#  All installers download their upstream script with -f and refuse HTML
#  error pages, so a blocked network produces a clear message instead of
#  executing a 403 page.
# =============================================================================

PASARGUARD_SCRIPT_URL="https://github.com/PasarGuard/scripts/raw/main/pasarguard.sh"

# ---------------------------------------------------------------------------
#  Shared helper: download an upstream installer safely
#  Usage: _panel_fetch <url> <output>
# ---------------------------------------------------------------------------
_panel_fetch() {
  local url="$1" out="$2"
  if ! net_download "$url" "$out"; then
    echo -e "${RED}Failed to download the installer.${NC}"
    echo -e "${YELLOW}Fix: set a working DNS (System Settings → DNS Settings) or connect Xray, then retry.${NC}"
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------------------
#  3X-UI (MHSanaei)
# ---------------------------------------------------------------------------
install_3x_ui() {
  echo -e "${GREEN}Installing 3X-UI by MHSanaei${NC}"
  if ! _panel_fetch "https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh" /tmp/3xui-install.sh; then
    return 1
  fi
  run_loading "Installing 3X-UI" bash /tmp/3xui-install.sh
  rm -f /tmp/3xui-install.sh
  x-ui settings
  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Installed Successfully!${NC}"
  echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 'x-ui settings' command later.${NC}"
  echo -e "${NC}==============================================${NC}"
}

# ---------------------------------------------------------------------------
#  X-UI (Alireza0)
# ---------------------------------------------------------------------------
install_xui_alireza() {
  echo -e "${GREEN}Installing X-UI by Alireza0${NC}"
  if ! _panel_fetch "https://raw.githubusercontent.com/alireza0/x-ui/master/install.sh" /tmp/xui-install.sh; then
    return 1
  fi
  run_loading "Installing X-UI" bash /tmp/xui-install.sh
  rm -f /tmp/xui-install.sh
  x-ui settings
  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Installed Successfully!${NC}"
  echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 'x-ui settings' command later.${NC}"
  echo -e "${NC}==============================================${NC}"
}

# ---------------------------------------------------------------------------
#  S-UI (Alireza0)
# ---------------------------------------------------------------------------
install_s_ui() {
  echo -e "${GREEN}Installing S-UI by Alireza0${NC}"
  if ! _panel_fetch "https://raw.githubusercontent.com/alireza0/s-ui/master/install.sh" /tmp/sui-install.sh; then
    return 1
  fi
  run_loading "Installing S-UI" bash /tmp/sui-install.sh
  rm -f /tmp/sui-install.sh
  s-ui settings
  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Installed Successfully!${NC}"
  echo -e "${YELLOW}Backup your login details before returning back to main menu. You can also use 's-ui settings' command later.${NC}"
  echo -e "${NC}==============================================${NC}"
}

# ---------------------------------------------------------------------------
#  Marzban
# ---------------------------------------------------------------------------
MARZBAN_SCRIPT_URL="https://github.com/Gozargah/Marzban-scripts/raw/master/marzban.sh"
MARZBAN_NODE_SCRIPT_URL="https://github.com/Gozargah/Marzban-scripts/raw/master/marzban-node.sh"

_marzban_run() {
  local script_url="$1"; shift
  if ! _panel_fetch "$script_url" /tmp/marzban.sh; then
    return 1
  fi
  sudo bash /tmp/marzban.sh "$@"
  local rc=$?
  rm -f /tmp/marzban.sh
  return $rc
}

install_marzban_sqlite() {
  echo -e "${GREEN}Installing Marzban SQLite${NC}"
  _marzban_run "$MARZBAN_SCRIPT_URL" install
}

install_marzban_mysql() {
  echo -e "${GREEN}Installing Marzban MySQL${NC}"
  _marzban_run "$MARZBAN_SCRIPT_URL" install --database mysql
}

install_marzban_mariadb() {
  echo -e "${GREEN}Installing Marzban MariaDB${NC}"
  _marzban_run "$MARZBAN_SCRIPT_URL" install --database mariadb
}

install_marzban_node() {
  local nodename
  echo -e "${GREEN}Installing Marzban Node${NC}"
  read -r -p "Enter your node name: " nodename
  [ -z "$nodename" ] && { echo -e "${RED}Empty node name.${NC}"; return 1; }
  _marzban_run "$MARZBAN_NODE_SCRIPT_URL" install --name "$nodename"
}

# ---------------------------------------------------------------------------
#  PasarGuard
# ---------------------------------------------------------------------------
install_pasarguard() {
  local db="$1"
  clear
  echo -e "${GREEN}Installing PasarGuard Panel${NC}"
  if [[ -n "$db" ]]; then
    echo -e "${BLUE}Database: ${YELLOW}$db${NC}"
  else
    echo -e "${BLUE}Database: ${YELLOW}SQLite${NC}"
  fi
  echo -e "${YELLOW}Downloading installer...${NC}"

  if ! _panel_fetch "$PASARGUARD_SCRIPT_URL" /tmp/pg.sh; then
    return 1
  fi

  if [[ -n "$db" ]]; then
    sudo bash /tmp/pg.sh install --database "$db"
  else
    sudo bash /tmp/pg.sh install
  fi
  rm -f /tmp/pg.sh

  echo -e "${NC}==============================================${NC}"
  echo -e "${YELLOW}Important note:${NC}"
  echo -e "${YELLOW}Files: /opt/pasarguard | Config: /opt/pasarguard/.env | Data: /var/lib/pasarguard${NC}"
  echo -e "${YELLOW}Dashboard is not reachable by IP. Issue an SSL certificate and open https://YOUR_DOMAIN:8000/dashboard/${NC}"
  echo -e "${YELLOW}For local access use SSH port forwarding to http://localhost:8000/dashboard/${NC}"
  echo -e "${NC}==============================================${NC}"
}

uninstall_pasarguard() {
  local confirm
  clear
  read -r -p "Are you sure you want to uninstall PasarGuard? [y/N]: " confirm
  if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
    echo -e "${YELLOW}Cancelled.${NC}"
    return 0
  fi
  if ! _panel_fetch "$PASARGUARD_SCRIPT_URL" /tmp/pg.sh; then
    return 1
  fi
  sudo bash /tmp/pg.sh uninstall
  rm -f /tmp/pg.sh
}

pasarguard_help() {
  if ! _panel_fetch "$PASARGUARD_SCRIPT_URL" /tmp/pg.sh; then
    return 1
  fi
  sudo bash /tmp/pg.sh --help
  rm -f /tmp/pg.sh
}
