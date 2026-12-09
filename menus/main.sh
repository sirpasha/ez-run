#!/usr/bin/env bash
# =============================================================================
#  menus/main.sh — main menu
# =============================================================================

main_menu() {
  while true; do
    clear
    title_box "🚀 Main Menu"

    # ── Xray Core: same style as the other items, just set apart ──
    local xr_state
    if xray_is_running; then
      xr_state="${GREEN}● connected${NC}"
    elif xray_installed; then
      xr_state="${YELLOW}○ not connected${NC}"
    else
      xr_state="${NC}○ not installed${NC}"
    fi
    echo -e "${YELLOW} [1] → ${NC}  🛰️  Xray Core  ${xr_state}"
    echo ""
    echo -e "${YELLOW} [2] → ${NC}  💻 System Settings"
    echo -e "${YELLOW} [3] → ${NC}  🪞 Mirrors"
    echo -e "${YELLOW} [4] → ${NC}  🚇 Tunnels"
    echo -e "${YELLOW} [5] → ${NC}  🚇 Reverse Tunnels"
    echo -e "${YELLOW} [6] → ${NC}  📅 Panels"
    echo -e "${YELLOW} [7] → ${NC}  🩺 Health Check"
    echo -e "${YELLOW} [8] → ${NC}  🧱 Firewall & Security [Coming soon!]"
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
      7) clear; ezrun_load menus/health.sh && health_menu ;;
      8) clear; echo -e "Coming soon...!"; ezrun_pause ;;
      0) clear; echo -e "${YELLOW}Goodbye!${NC}"; break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
