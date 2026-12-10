#!/usr/bin/env bash
# =============================================================================
#  menus/main.sh — main menu
#
#  Keep this screen clean: only the item list. Any explanation belongs inside
#  the submenu, below its header and items. The Xray entry is deliberately
#  placed last and separated by a blank line, but uses the exact same style,
#  colour and size as every other item.
# =============================================================================

main_menu() {
  while true; do
    clear
    title_box "🚀 Main Menu"

    echo -e "${YELLOW} [1] → ${NC}  💻 System Settings"
    echo -e "${YELLOW} [2] → ${NC}  🪞 Mirrors"
    echo -e "${YELLOW} [3] → ${NC}  🚇 Tunnels"
    echo -e "${YELLOW} [4] → ${NC}  🚇 Reverse Tunnels"
    echo -e "${YELLOW} [5] → ${NC}  📅 Panels"
    echo -e "${YELLOW} [6] → ${NC}  🩺 Health Check"
    echo -e "${YELLOW} [7] → ${NC}  🧱 Firewall & Security [Coming soon!]"
    echo ""
    echo -e "${YELLOW} [8] → ${NC}  🔌 Connect to Proxy/VPN"
    footer_box
    echo -e "${RED} [0] →   Exit${NC}"
    read -r -p "Select an Item: " item

    case "$item" in
      1) clear; ezrun_load menus/system.sh && system_settings ;;
      2) clear; ezrun_load menus/mirrors.sh && mirrors_menu ;;
      3) clear; ezrun_load menus/tunnels.sh && tunnels_menu ;;
      4) clear; ezrun_load menus/reverse_tunnels.sh && reverse_tunnels_menu ;;
      5) clear; ezrun_load menus/panels.sh && panels_menu ;;
      6) clear; ezrun_load menus/health.sh && health_menu ;;
      7) clear; echo -e "Coming soon...!"; ezrun_pause ;;
      8) clear; ezrun_load menus/proxy.sh && proxy_menu ;;
      0) clear; echo -e "${YELLOW}Goodbye!${NC}"; break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
