#!/usr/bin/env bash
# =============================================================================
#  menus/ipv6.sh — IPv6 Settings menu
# =============================================================================

ipv6_menu() {
  ezrun_load lib/ipv6.sh || { echo "cannot load ipv6 module"; return 1; }

  while true; do
    clear
    title_box "🌐 IPv6 Settings"
    echo -e "${YELLOW}Current status:${NC} $(ipv6_status)"
    echo ""
    echo -e "${YELLOW} [1] → ${NC} Disable IPv6"
    echo -e "${YELLOW} [2] → ${NC} Enable IPv6"
    echo -e "${YELLOW} [3] → ${NC} Test IPv6 Connectivity (ping)"
    footer_box
    echo -e "${RED} [0] →   Previous Menu${NC}"
    read -r -p "Select an Item: " item
    case "$item" in
      1) clear; if ipv6_set disable; then ipv6_ping_test; fi; ezrun_pause ;;
      2) clear; ipv6_set enable; ipv6_ping_test; ezrun_pause ;;
      3) clear; ipv6_ping_test; ezrun_pause ;;
      0) break ;;
      *) echo "Wrong Choice!"; ezrun_pause ;;
    esac
  done
}
