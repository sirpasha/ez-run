#!/usr/bin/env bash
# =============================================================================
#  menus/reverse_tunnels.sh — Reverse Tunnels menu
# =============================================================================

reverse_tunnels_menu() {
  while true; do
    clear
    title_box "🚇 Reverse Tunnels Menu"
    echo -e "${YELLOW} [1] → ${NC} Backhaul"
    echo -e "${YELLOW} [2] → ${NC} RTT (Radkesvat) [Coming Soon!]"
    echo -e "${YELLOW} [3] → ${NC} Rathole [Coming Soon!]"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; ezrun_load menus/backhaul.sh && backhaul_menu ;;
      2) clear; echo -e "${YELLOW}RTT (Radkesvat) will be added soon!${NC}"; ezrun_pause ;;
      3) clear; echo -e "${YELLOW}Rathole will be added soon!${NC}"; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
