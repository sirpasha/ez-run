#!/usr/bin/env bash
# =============================================================================
#  menus/xray.sh — Xray Core menu
# =============================================================================

xray_menu() {
  ezrun_load lib/xray.sh || { echo "cannot load xray module"; return 1; }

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
    read -r -p "Select an Item: " item
    case "$item" in
      1) xray_install; ezrun_pause ;;
      2) xray_set_link; ezrun_pause ;;
      3) xray_connect; ezrun_pause ;;
      4) xray_disconnect; ezrun_pause ;;
      5) xray_test; ezrun_pause ;;
      6) xray_show_env; ezrun_pause ;;
      7) xray_uninstall; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
