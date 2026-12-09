#!/usr/bin/env bash
# =============================================================================
#  menus/tunnels.sh — Tunnels menu
# =============================================================================

tunnels_menu() {
  while true; do
    clear
    title_box "🚇 Tunnels Menu"
    echo -e "${YELLOW} [1] → ${NC} 6TO4 Tunnel (rc.local)"
    echo -e "${YELLOW} [2] → ${NC} Chisel SIT + Netplan"
    echo -e "${YELLOW} [3] → ${NC} ipvsadm"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; echo -e "${YELLOW}6TO4 Tunnel will be added soon!${NC}"; ezrun_pause ;;
      2) clear; echo -e "${YELLOW}Chisel SIT + Netplan will be added soon!${NC}"; ezrun_pause ;;
      3) clear; echo -e "${YELLOW}ipvsadm will be added soon!${NC}"; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
