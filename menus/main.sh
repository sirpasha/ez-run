#!/usr/bin/env bash
# =============================================================================
#  menus/main.sh — main menu
# =============================================================================

main_menu() {
  while true; do
    clear
    title_box "🚀 Main Menu"

    # ── Xray Core: optional, visually separated so it stands out ──
    local xr_div xr_w
    xr_w=$(_ezrun_term_width)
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
    echo -e "${YELLOW} [2] → ${NC}  💻 System Settings"
    echo -e "${YELLOW} [3] → ${NC}  🪞 Mirrors"
    echo -e "${YELLOW} [4] → ${NC}  🚇 Tunnels"
    echo -e "${YELLOW} [5] → ${NC}  🚇 Reverse Tunnels"
    echo -e "${YELLOW} [6] → ${NC}  📅 Panels"
    echo -e "${YELLOW} [7] → ${NC}  🧱 Firewall & Security [Coming soon!]"
    footer_box
    echo -e "${RED} [0] →   Exit${NC}"
    read -r -p "Select an Item: " item

    case "$item" in
      1) clear; ezrun_load menus/xray.sh && xray_menu ;;
      2) clear; ezrun_load menus/system.sh && system_settings ;;
      3) clear; ezrun_load menus/mirrors.sh && mirrors_menu ;;
      4) clear; ezrun_load menus/tunnels.sh && tunnels_menu ;;
      5) clear; ezrun_load menus/reverse_tunnels.sh && reverse_tunnels_menu ;;
      6) clear; ezrun_load menus/panels.sh && panels_menu ;;
      7) clear; echo -e "Coming soon...!"; ezrun_pause ;;
      0) clear; echo -e "${YELLOW}Goodbye!${NC}"; break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
